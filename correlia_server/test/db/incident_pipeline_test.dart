@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/icinga2_delivery.dart' show delivery;
import '../support/icinga2_pipeline.dart';
import '../support/icinga2_stream_pipeline.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../unit/correlation/fixture.dart';
import 'ingest_config_test.dart' show outputId;

void main() {
  withServerpod(
    'incident processing',
    (builder, _) {
      late IncidentPipeline p;
      late Session session;
      setUp(() async {
        session = builder.build();
        await IncidentHarness.reset(session);
        p = IncidentPipeline(session);
      });
      final once = incidentRule(
        'first',
        count: 1,
        reopen: 60,
        unit: 'observations',
      );
      test('Newer clear listed first', () async {
        await p.publish([once]);
        await p.commit([problem('a', 2, clear: true), problem('a', 1)], at: 2);
        await p.ledger(['opened', 'threshold_crossed', 'resolved']);
        final i = (await p.incidents()).single;
        expect(i['active_members'], 0);
        expect(i['status'], 'resolved');
        final outcome = await p.outcome();
        for (final k in ['opened', 'crossed', 'shrunk', 'resolved']) {
          expect(outcome['incident_$k'], 1, reason: k);
        }
      });

      Future<String> streamPin({bool shared = false}) => publishStreamDb(
        session,
        routed: false,
        incidents: true,
        shared: shared,
        correlation: correlationSection([
          correlationRule(
            'by-host',
            {'kind': 'same_host'},
            threshold: {'count': 1, 'unit': 'observations'},
          ),
        ]),
      );
      DateTime before(int t) => streamDbNow.subtract(Duration(seconds: t));
      Future<String> deliver(
        String pin,
        List<Fields> checks, {
        bool sync = false,
      }) async {
        final raw = await seedStreamDb(session, pin, checks, sync: sync);
        await processIcinga2(session, streamDbNow);
        return raw;
      }

      test('Redelivery and ineligible evidence', () async {
        final pin = await streamPin(shared: true);
        final a = streamDbCheck(before(10));
        final first = await deliver(pin, [a, a]);
        expect(
          await outcomeOf(session, first),
          containsPair('duplicate_observation', 1),
        );
        final original = (await p.incidents()).single;
        final repeat = await deliver(pin, [a]);
        expect(
          await outcomeOf(session, repeat),
          containsPair('duplicate_observation', 1),
        );
        final excluded = await deliver(pin, [
          streamDbCheck(before(30)),
          streamDbCheck(before(8 * 86400)),
          streamDbCheck(before(-2 * 86400)),
        ]);
        final counts = await outcomeOf(session, excluded);
        for (final key in ['stale', 'late', 'future_dated']) {
          expect(counts[key], 1, reason: key);
        }
        final comment = delivery(
          set: {
            'host': 'stream-host',
            'service': 'stream-service',
            'notification_type': 'CUSTOM',
            'notification_author': 'operator',
            'notification_comment': 'observed',
            'last_state_change': timeText(before(10)),
            'notification_time': timeText(streamDbNow),
          },
        );
        await deliverIcinga2(
          session,
          comment,
          streamDbNow,
          source: icinga2OtherDbSourceId,
        );
        expect(
          await p.scalar(
            "SELECT count(*) FROM events WHERE convert_from(payload,'UTF8')::json->>'type'='io.correlia.comment.v1'",
          ),
          1,
        );
        expect((await p.incidents()).single, original);
        expect(original['observation_count'], 1);
        await p.ledger(
          ['opened', 'threshold_crossed'],
          copies: 2,
          eachEffect: true,
        );
        expect(
          await p.scalar(
            'SELECT count(*) FROM outbox WHERE message_id IS NULL',
          ),
          1,
        );
      });
      test('Sync repairs but silent sync skips', () async {
        final pin = await streamPin();
        await deliver(pin, [
          streamDbCheck(before(90)),
          streamDbCheck(before(90), service: 'repair'),
        ]);
        await session.db.unsafeExecute(
          '''INSERT INTO icinga2_sync_progress(sync_id,source_id,phase,rows_admitted,started_at)
      VALUES ('$streamDbSyncId','$icinga2DbSourceId','reading',1,@time)''',
          parameters: QueryParameters.named({'time': streamDbNow}),
        );
        final raw = await deliver(pin, [
          streamDbCheck(before(10), sync: true),
          streamDbCheck(before(10), service: 'repair', state: 0, sync: true),
          streamDbCheck(before(10), service: 'gone', state: 0, sync: true),
        ], sync: true);
        final outcome = await outcomeOf(session, raw);
        for (final k in ['confirmed', 'repaired', 'tombstoned']) {
          expect(outcome[k], 1, reason: k);
        }
        await p.ledger(
          [
            'opened',
            'threshold_crossed',
            'member_joined',
            'member_left',
          ],
          copies: 4,
          eachEffect: true,
        );
        expect(
          await p.scalar(
            "SELECT count(*) FROM activity WHERE entity_kind='incident' AND cause_raw_id='$raw'",
          ),
          1,
        );
        final i = (await p.incidents()).single;
        expect(i['observation_count'], 2);
        expect(i['active_members'], 1);
      });
      test('COR-3 independent recovery', () async {
        final pin = await streamPin();
        await deliver(pin, [
          for (final s in [null, 'a', 'b'])
            streamDbCheck(before(90), service: s),
        ]);
        for (final (s, left) in <(String?, int)>[
          ('a', 2),
          (null, 1),
          ('b', 0),
        ]) {
          await deliver(pin, [streamDbCheck(before(10), service: s, state: 0)]);
          final row = (await p.incidents()).single;
          expect(row['active_members'], left);
          expect(row['status'], left == 0 ? 'resolved' : 'open');
        }
        await p.ledger(
          [
            'opened',
            'threshold_crossed',
            'member_joined',
            'member_joined',
            'member_left',
            'member_left',
            'resolved',
          ],
          copies: 7,
          eachEffect: true,
        );
      });
      test('COR-4 recovery across publications', () async {
        for (var i = 0; i < 2; i++) {
          await p.publish([
            for (var j = 0; j < 32; j++) incidentRule('r$i-$j'),
          ]);
          await p.commit([problem('node', i)], at: i);
        }
        await p.publish([]);
        await p.commit([problem('node', 2, clear: true)], at: 2);
        expect(
          await p.scalar(
            'SELECT count(*) FROM incident_alerts WHERE NOT active',
          ),
          64,
        );
        final result = await p.outcome();
        expect(result['incident_shrunk'], 64);
        expect(result['incident_resolved'], 64);
        await p.ledger([
          ...List.filled(64, 'opened'),
          ...List.filled(64, 'resolved'),
        ]);
      });
      test('COR-5 cap and rule edit', () async {
        final first = await p.publish(
          [
            incidentRule('no-cap'),
            incidentRule('cap', cap: 60),
          ],
          subscribers: [outputId],
        );
        await p.commit([problem('a', 0)]);
        await p.commit([problem('a', 60), problem('b', 60)], at: 60);
        expect(
          await p.scalar(
            "SELECT count(*) FROM incident_links WHERE reason='cap'",
          ),
          1,
        );
        await p.publish(
          [
            for (final id in ['cap', 'no-cap'])
              incidentRule(id, keys: ['alertname']),
          ],
          subscribers: [outputId],
        );
        await p.commit([problem('a', 61), problem('b', 61)], at: 61);
        final old = await p.incidents();
        expect(old.map((i) => i['snapshot_id']), everyElement(first));
        expect(old.map((i) => i['active_members']), unorderedEquals([1, 1, 2]));
        await p.commit([problem('a', 62, clear: true)], at: 62);
        expect(
          await p.scalar("SELECT count(*) FROM incidents WHERE status='open'"),
          2,
        );
        await p.commit([problem('b', 63, clear: true)], at: 63);
        expect(
          await p.scalar(
            "SELECT count(*) FROM incidents WHERE status='resolved'",
          ),
          3,
        );
        final entries = await p.rows(
          "SELECT change_kind FROM activity WHERE entity_kind='incident' ORDER BY id",
        );
        final kinds = entries.map((r) => r['change_kind'] as String).toList();
        expect(
          kinds,
          unorderedEquals([
            'opened',
            'opened',
            'member_joined',
            'admission_ended',
            'opened',
            'member_left',
            'resolved',
            'resolved',
            'resolved',
          ]),
        );
        await p.ledger(kinds, copies: 9, eachEffect: true);
        final ended = await p.rows('''SELECT msg->'data' AS data FROM
         (SELECT convert_from(payload,'UTF8')::jsonb AS msg FROM outbox) AS snapshots
         WHERE msg->'data'->>'change_kind'='admission_ended' ''');
        expect(ended.single['data'], containsPair('admission_open', false));
        expect(ended.single['data'], containsPair('active_members', 1));
        expect(ended.single['data'], containsPair('status', 'open'));
      });
      for (final repeatFirst in [true, false]) {
        test(
          'COR-7 re-fire changes group in one row, repeat first: $repeatFirst',
          () async {
            await p.publish(
              [once],
              subscribers: [outputId],
              matcher: {
                'language': 'matcher',
                'version': 1,
                'rules': [
                  {
                    'id': 'move',
                    'when': {
                      'field': 'summary',
                      'op': 'equals',
                      'value': 'move',
                    },
                    'actions': [
                      {'type': 'set_label', 'key': 'grp', 'value': 'two'},
                    ],
                  },
                ],
              },
            );
            await p.commit([problem('a', 0)]);
            final first = (await p.h.incidentIds()).single;
            await p.h.close(first);
            await p.commit([
              if (repeatFirst) problem('a', 1),
              problem('a', 2, clear: true),
              problem('a', 3)..['annotations'] = {'summary': 'move'},
              if (!repeatFirst) problem('a', 4),
            ], at: 4);
            final [previous, next] = await p.incidents();
            expect(previous['group_digest'], isNot(next['group_digest']));
            expect(previous['status'], 'closed');
            expect(previous['active_members'], 0);
            expect(next['active_members'], 1);
            expect(await p.h.links(), [(first, next['id'], 'closed')]);
            await p.ledger(
              [
                'opened',
                'threshold_crossed',
                'closed',
                'member_left',
                'opened',
                'threshold_crossed',
              ],
              copies: 5,
              eachEffect: true,
            );
          },
        );
      }
      test('COR-7 closed and resolved incidents', () async {
        await p.publish([once], subscribers: [outputId]);
        await p.commit([problem('a', 0)]);
        final id = (await p.h.incidentIds()).single;
        await p.h.acknowledge(id, 'owner');
        await p.commit([problem('a', 10, clear: true)], at: 10);
        await p.commit([problem('b', 5)], at: 5);
        final reopened = await p.h.incident(id);
        expect(reopened['owner_ref'], 'owner');
        expect(reopened['observation_count'], 2);
        await p.h.close(id);
        await p.commit([problem('b', 11)], at: 11);
        expect(await p.h.status(id), 'closed');
        expect((await p.h.incident(id))['observation_count'], 2);
        await p.commit([problem('b', 12, clear: true)], at: 12);
        expect(await p.h.status(id), 'closed');
        await p.commit([problem('b', 13)], at: 13);
        expect(
          await p.scalar(
            "SELECT successor_id FROM incident_links WHERE predecessor_id=$id AND reason='closed'",
          ),
          (await p.h.incidentIds()).last,
        );
        await p.ledger(
          [
            'opened',
            'threshold_crossed',
            'acknowledged',
            'resolved',
            'reopened',
            'closed',
            'member_left',
            'opened',
            'threshold_crossed',
          ],
          copies: 7,
          eachEffect: true,
        );
        expect(
          await p.scalar(
            """SELECT count(*) FROM outbox WHERE
          convert_from(payload,'UTF8')::json->'data'->>'status'='closed' AND
          convert_from(payload,'UTF8')::json->'data'->>'change_kind'='member_left' """,
          ),
          1,
        );
      });
      test('Crossing without subscribers', () async {
        await p.publish([once]);
        await p.commit([problem('a', 0)]);
        await p.ledger(['opened', 'threshold_crossed']);
        expect(await p.scalar('SELECT count(*) FROM outbox'), 0);
        expect(
          await p.scalar(
            'SELECT created_at FROM incident_notification_intents',
          ),
          p.now,
        );
      });
      test('Cause evidence expires', () async {
        await p.publish([once]);
        await p.commit([problem('a', 0)]);
        final cause = await p.scalar('SELECT event_id::text FROM events');
        await p.ledger(['opened', 'threshold_crossed']);
        p.now = p.now.add(const Duration(days: 100));
        await session.db.unsafeQuery(
          "SELECT correlia_maintain('events',@now,5)",
          parameters: QueryParameters.named({'now': p.now}),
        );
        expect(await p.scalar('SELECT count(*) FROM events'), 0);
        expect(
          await p.scalar(
            'SELECT cause_event_id::text FROM incident_notification_intents WHERE version=2',
          ),
          cause,
        );
      });
      test('Recross and rollback', () async {
        await p.publish([once], routed: true);
        final w = PipelineRepository(
          session,
          clock: p.clock,
          retryDelay: (_) => Duration.zero,
          elapsedForTest: () => Duration.zero,
          beforeIntentWriteForTest: (tx) async {
            throw StateError('abort before delivery');
          },
        );
        await p.seed([problem('a', 0)]);
        await w.processOne();
        await p.ledger([]);
        expect(await p.incidents(), isEmpty);
        expect(await p.worker().processOne(), isTrue);
        await p.commit([problem('a', 1, clear: true)], at: 1);
        await p.commit([problem('a', 2)], at: 2);
        await p.ledger(['opened', 'threshold_crossed', 'resolved', 'reopened']);
        expect(await p.scalar('SELECT count(*) FROM outbox'), 3);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: false,
    testGroupTagsOverride: ['db'],
  );
}
