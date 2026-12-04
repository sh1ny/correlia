import 'dart:typed_data';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/secret_fixture.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;
import 'ingest_config_test.dart' as fixture;
import 'pipeline_test.dart' as support;

void main() {
  withServerpod(
    'Final retained bytes per raw row',
    (builder, _) {
      test(
        'full destination fanout fits and over-limit effects roll back',
        () async {
          final session = builder.build();
          await initializeIngestSchema(session);
          final outputs = [
            for (var i = 0; i < 64; i++)
              '33333333-3333-4333-8333-${i.toString().padLeft(12, '0')}',
          ];
          await IngestConfigRepository(
            session,
            secretStore: testSecretStore,
          ).publishConfig(
            {
              'format_version': 2,
              'revision': 1,
              'expected_active_snapshot': null,
              'sources': [
                {
                  'id': fixture.sourceId,
                  'kind': 'alertmanager',
                  'enabled': true,
                  'credentials': [
                    {'type': 'bearer', 'ref': 'token'},
                  ],
                  'output_ids': outputs.take(8).toList(),
                },
              ],
              'outputs': [
                for (final id in outputs)
                  {
                    'id': id,
                    'kind': 'webhook',
                    'url': 'http://127.0.0.1:9099/events',
                    'signing_key_ref': 'key',
                  },
              ],
              'matcher': {
                'language': 'matcher',
                'version': 1,
                'rules': [
                  {
                    'id': 'enrich',
                    'when': {'field': 'summary', 'op': 'exists'},
                    'actions': [
                      {'type': 'owner', 'value': 'enriched'},
                    ],
                  },
                  for (var start = 8; start < outputs.length; start += 8)
                    {
                      'id': 'routes-$start',
                      'when': {'field': 'summary', 'op': 'exists'},
                      'actions': [
                        for (final id in outputs.skip(start).take(8))
                          {'type': 'route', 'output_id': id},
                      ],
                    },
                ],
              },
            },
            {'token': fixture.token(1), 'key': fixture.token(2)},
            runMode: 'test',
          );

          final annotations = {
            for (var i = 0; i < 12; i++) 'note_$i': 'x' * 1024,
          };
          await support.seed(session, [
            payload.alert(
              startsAt: '2026-11-12T12:00:00Z',
              labels: {'alertname': 'quarantine', 'owner': 'original-owner'},
            ),
            for (var i = 0; i < 40; i++)
              payload.alert(
                startsAt: '2026-11-10T12:00:00Z',
                labels: {'alertname': 'routed-$i'},
                annotations: annotations,
              ),
          ]);
          Future<void> process({int? limit}) async {
            final worker = PipelineRepository(
              session,
              clock: () => support.now,
              elapsedForTest: () => Duration.zero,
              fanoutLimitForTest: limit,
            );
            expect(await worker.pinOne(), isTrue);
            expect(await worker.processOne(), isTrue);
          }

          await process();
          final charge = (await session.db.unsafeQuery('''
          SELECT r.status,
            (SELECT sum(octet_length(e.payload)) FROM events e
              WHERE (e.raw_observed_at,e.raw_id)=(r.observed_at,r.raw_id)),
            (SELECT sum(octet_length(o.payload)) FROM outbox o JOIN events e
              ON (o.event_observed_at,o.event_id,o.event_disposition)=
                 (e.observed_at,e.event_id,e.disposition)
              WHERE (e.raw_observed_at,e.raw_id)=(r.observed_at,r.raw_id)),
            (SELECT count(DISTINCT output_id) FROM outbox)
          FROM raw_inbox r
        ''')).single;
          expect(charge[0], 'done');
          expect(charge[3], 64);
          final total = (charge[1]! as int) + (charge[2]! as int);
          expect(
            total,
            inInclusiveRange(
              pipelineFanoutLimit - 256 * 1024,
              pipelineFanoutLimit,
            ),
          );
          final events = await session.db.unsafeQuery(
            'SELECT disposition,payload FROM events',
          );
          expect(events, hasLength(41));
          final decoded = [
            for (final row in events)
              CloudEvent.decode(row[1]! as Uint8List).event,
          ];
          expect(
            decoded
                .singleWhere((e) => e.labels['alertname'] == 'quarantine')
                .labels['owner'],
            'enriched',
          );
          expect(
            decoded
                .expand((e) => e.pipeline.enrichmentErrors)
                .map((e) => e.code),
            contains('batch_bound'),
          );

          await support.seed(session, [
            payload.alert(
              startsAt: '2026-11-12T12:00:00Z',
              labels: {'alertname': 'rejected-quarantine'},
            ),
          ]);
          await process(limit: 1);
          final rejected = (await session.db.unsafeQuery('''
          SELECT f."errorClass",
            (SELECT count(*) FROM events e
              WHERE (e.raw_observed_at,e.raw_id)=(r.observed_at,r.raw_id))
          FROM raw_inbox r JOIN pipeline_failures f
            ON (f."rawObservedAt",f."rawId")=(r.observed_at AT TIME ZONE 'UTC',r.raw_id)
          WHERE r.status='failed'
        ''')).single;
          expect(rejected.toList(), ['batch_bound', 0]);
          expect(await support.count(session, 'observation_keys'), 40);
          expect(await support.count(session, 'alerts'), 40);
        },
        timeout: const Timeout(Duration(minutes: 5)),
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
