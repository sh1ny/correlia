@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:correlia_server/src/pipeline/queue_operations.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';
import 'ingest_config_test.dart' show outputId;
import 'pipeline_routing_test.dart' show secondOutput;

Fields _web(String id) => {
  'id': id,
  'kind': 'webhook',
  'url': 'https://example.test/$id',
  'signing_key_ref': 'key',
};
Fields _matcher(List<Fields> actions) => {
  'language': 'matcher',
  'version': 1,
  'rules': [
    {
      'id': 'early',
      'when': {'field': 'summary', 'op': 'exists'},
      'actions': actions,
    },
    {
      'id': 'late',
      'when': {'field': 'summary', 'op': 'exists'},
      'actions': [
        {'type': 'set_label', 'key': 'accepted', 'value': 'yes'},
      ],
    },
  ],
};
void main() {
  withServerpod(
    'capacity for both families',
    (builder, _) {
      late IncidentPipeline p;
      setUp(() async {
        p = IncidentPipeline(builder.build());
        await IncidentHarness.reset(p.session);
        await installStorageFixture(p.session, p.clock());
        await p.session.db.unsafeSimpleExecute(
          'UPDATE pipeline_output_capacity SET discarded_count=0,overflow_activity_id=NULL,demand_rows=0,demand_bytes=0',
        );
      });
      final once = incidentRule('r', count: 1);
      Future<void> failed() async {
        expect(
          await p.scalar('SELECT "errorClass" FROM pipeline_failures'),
          'batch_bound',
        );
        for (final table in [
          'outbox',
          'events',
          'observation_keys',
          'alerts',
          'incidents',
          'incident_alerts',
          'incident_notification_intents',
          'activity',
        ]) {
          expect(
            await p.scalar('SELECT count(*) FROM $table'),
            0,
            reason: table,
          );
        }
        expect(
          await p.scalar(
            'SELECT count(*) FROM pipeline_output_capacity WHERE demand_rows<>0 OR discarded_count<>0',
          ),
          0,
        );
        expect((await reconcileStorage(p.session)).reserved, 0);
      }

      PipelineRepository bounded(int limit) => PipelineRepository(
        p.session,
        clock: p.clock,
        elapsedForTest: () => Duration.zero,
        fanoutLimitForTest: limit,
      );
      test('Combined limits: one delivery', () async {
        // 512 alerts x (16 opens, 15 crossings, 1 alert route) and one extra opening.
        for (final extra in [true, false]) {
          if (!extra) {
            await IncidentHarness.reset(p.session);
            p = IncidentPipeline(p.session);
          }
          await p.publish(
            [
              for (var n = 0; n < 16; n++)
                incidentRule(
                  'rule$n',
                  keys: ['alertname'],
                  count: n == 0 ? 2 : 1,
                ),
              if (extra)
                incidentRule(
                  'extra',
                  when: {
                    'field': 'labels.alertname',
                    'op': 'equals',
                    'value': 'a0',
                  },
                ),
            ],
            routed: true,
            subscribers: [outputId],
          );
          await p.seed([for (var n = 0; n < 512; n++) problem('a$n', 0)]);
          expect(await p.worker().processOne(), isTrue);
          if (extra) {
            await failed();
            continue;
          }
          expect(await p.scalar('SELECT count(*) FROM outbox'), 16384);
          expect(
            await p.scalar(
              'SELECT count(*) FROM outbox WHERE message_id IS NOT NULL',
            ),
            15872,
          );
          expect(
            await p.scalar(
              'SELECT count(*) FROM incident_notification_intents',
            ),
            7680,
          );
          await reconcileStorage(p.session);
        }
      });
      test('Combined limits: one byte', () async {
        // Measure one subscriber and the retained alerts independently. Fixed-width
        // IDs and ASCII annotation bytes make the remaining space exact.
        Future<void> run(int subscribers, int pad) async {
          await IncidentHarness.reset(p.session);
          p = IncidentPipeline(p.session);
          await p.session.db.unsafeQuery(
            "SELECT setval('incidents_id_seq',1000000)",
          );
          final ids = [
            for (var n = 1; n <= subscribers; n++)
              '11111111-2222-4333-8444-${n.toString().padLeft(12, '0')}',
          ];
          await p.publish(
            [once],
            outputs: ids.map(_web).toList(),
            subscribers: ids,
          );
          await p.seed([
            for (var n = 0; n < 400; n++)
              {
                ...problem('a$n', 0),
                'annotations': {
                  'summary': 'alert',
                  // Keep raw.size six digits before and after padding.
                  'padding': 'x' * (128 + pad ~/ 400 + (n < pad % 400 ? 1 : 0)),
                },
              },
          ]);
          expect(await p.worker().processOne(), isTrue);
        }

        Future<int> bytes(String table) async =>
            await p.scalar(
                  'SELECT sum(octet_length(payload))::bigint FROM $table',
                )
                as int;
        await run(1, 0);
        final available = 16777216 - await bytes('events');
        final lane = await bytes('outbox');
        final count = available ~/ lane, pad = available % lane;
        await run(count, pad);
        expect(await p.scalar('SELECT status FROM raw_inbox'), 'done');
        expect(await bytes('events') + await bytes('outbox'), 16777216);
        expect(await p.scalar('SELECT count(*) FROM outbox'), count * 401);
        await reconcileStorage(p.session);
        await run(count, pad + 1);
        await failed();
      });
      test('Remove an oversized subscription and replay', () async {
        final rules = [
          for (var n = 0; n < 32; n++)
            incidentRule('r$n', count: 1, keys: ['accepted', 'alertname']),
        ];
        final matcher = _matcher([
          {'type': 'set_label', 'key': 'earlier', 'value': 'yes'},
        ]);
        await p.publish(
          rules,
          matcher: matcher,
          subscribers: [outputId],
          routed: true,
        );
        await p.seed([for (var n = 0; n < 253; n++) problem('node$n', 0)]);
        expect(await p.worker().processOne(), isTrue);
        await failed();
        final ops = QueueOperations(p.session, secretStore: testSecretStore);
        final failure = (await ops.list(
          QueueFailureFilter(kind: QueueFailureKind.raw),
        )).failures.single;
        final pin = await p.publish(rules, matcher: matcher, routed: true);
        expect(
          (await ops.replayOne(
            QueueFailureKind.raw,
            failure.occurrence,
            'test',
          )).queued,
          1,
        );
        // Replay changes the pin, not the turn taken by the parked batch.
        final replay = p.worker();
        expect(await replay.processOne(), isTrue);
        expect(replay.counters.retryReasons, {'wide_busy': 1});
        expect(await p.scalar('SELECT attempt_count FROM raw_inbox'), 0);
        expect(await p.scalar('SELECT count(*) FROM outbox'), 0);
        p.now = p.now.add(const Duration(seconds: 1));
        await p.session.db.unsafeExecute(
          "UPDATE storage_fixture SET instant='${p.now.toIso8601String()}'",
        );
        expect(await replay.processOne(), isTrue);
        expect(await p.scalar('SELECT config_snapshot_id FROM raw_inbox'), pin);
        expect(
          await p.scalar(
            'SELECT count(*) FROM outbox WHERE message_id IS NULL',
          ),
          253,
        );
        expect(
          await p.scalar(
            'SELECT count(*) FROM outbox WHERE message_id IS NOT NULL',
          ),
          0,
        );
        final events = await p.events();
        expect(events, hasLength(253));
        for (final e in events) {
          expect(e.labels['accepted'], 'yes');
          expect(e.labels['earlier'], 'yes');
        }
        expect(
          await p.scalar('SELECT count(*) FROM incident_alerts WHERE active'),
          253 * 32,
        );
        expect(
          await p.scalar(
            "SELECT count(*) FROM activity WHERE entity_kind='incident'",
          ),
          253 * 64,
        );
        expect(
          await p.scalar('SELECT count(*) FROM incident_notification_intents'),
          253 * 32,
        );
        await reconcileStorage(p.session);
      });
      test('Matcher additions exceed the raw batch fanout budget', () async {
        final matcher = _matcher([
          {'type': 'route', 'output_id': secondOutput},
          {'type': 'set_label', 'key': 'oversize', 'value': 'x' * 900},
        ]);
        await p.publish(
          [once],
          matcher: matcher,
          outputs: [_web(outputId), _web(secondOutput)],
          routed: true,
          subscribers: [outputId],
        );
        await p.commit([problem('a', 0)], owner: bounded(6000));
        expect(
          await p.scalar(
            "SELECT count(*) FROM matcher_failure WHERE rule_id='early'",
          ),
          1,
        );
        final event = (await p.events()).single;
        expect(event.labels['accepted'], 'yes');
        expect(event.labels['oversize'], isNull);
        expect(
          await p.scalar(
            "SELECT count(*) FROM outbox WHERE output_id='$secondOutput'",
          ),
          0,
        );
        expect(
          await p.scalar(
            "SELECT count(*) FROM outbox WHERE output_id='$outputId' AND message_id IS NULL",
          ),
          1,
        );
        await p.ledger(['opened', 'threshold_crossed'], copies: 2);
      });
      test('Deferral preserves the entire batch', () async {
        final pin = await p.publish(
          [once],
          routed: true,
          subscribers: [outputId],
          operations: {
            'output_budgets': {
              outputId: {'max_rows': 16384, 'overflow_policy': 'block_ingest'},
            },
          },
        );
        final db = p.session.db;
        await db.seedStorageExecute(
          '''INSERT INTO outbox(created_at,delivery_id,event_observed_at,event_id,event_disposition,
        output_id,config_snapshot_id,target_url,signing_key_ref,signing_key_commitment,payload)
        SELECT correlia_now(),gen_random_uuid(),correlia_now(),gen_random_uuid(),'ready','$outputId','$pin','https://example.test','key','old',convert_to('x','UTF8') FROM generate_series(1,16383)''',
        );
        await p.seed([problem('a', 0)]);
        final worker = p.worker();
        expect(await worker.processOne(), isTrue);
        expect(await p.scalar('SELECT status FROM raw_inbox'), 'pending');
        expect(
          await p.scalar(
            "SELECT attempt_count FROM raw_inbox WHERE status='pending'",
          ),
          0,
        );
        expect(
          await p.scalar(
            "SELECT demand_rows FROM pipeline_output_capacity WHERE output_id='$outputId'",
          ),
          3,
        );
        final bytes = await p.scalar(
          "SELECT demand_bytes FROM pipeline_output_capacity WHERE output_id='$outputId'",
        );
        expect(await p.scalar('SELECT count(*) FROM events'), 0);
        expect(await p.scalar('SELECT count(*) FROM observation_keys'), 0);
        expect(await p.incidents(), isEmpty);
        await p.ledger([]);
        await db.unsafeExecute(
          "UPDATE outbox SET status='delivered' WHERE delivery_id IN (SELECT delivery_id FROM outbox LIMIT 2)",
        );
        p.now = p.now.add(const Duration(minutes: 1));
        await db.unsafeExecute(
          "UPDATE storage_fixture SET instant='${p.now.toIso8601String()}'",
        );
        expect(await worker.processOne(), isTrue);
        expect(
          await p.scalar(
            "SELECT sum(octet_length(payload))::bigint FROM outbox WHERE signing_key_commitment!='old'",
          ),
          bytes,
        );
        await p.ledger(['opened', 'threshold_crossed'], copies: 2);
        await reconcileStorage(p.session);
      });
      test('Discard isolates a subscriber', () async {
        await p.publish(
          [once],
          subscribers: [outputId, secondOutput],
          routed: true,
          outputs: [_web(outputId), _web(secondOutput)],
          operations: {
            'output_budgets': {
              outputId: {'max_rows': 1},
            },
          },
        );
        await p.commit([problem('a', 0)]);
        await p.ledger(['opened', 'threshold_crossed'], copies: 2);
        expect(
          await p.scalar(
            "SELECT count(*) FROM outbox WHERE output_id='$outputId' AND message_id IS NULL",
          ),
          1,
        );
        expect(
          await p.scalar(
            "SELECT count(*) FROM outbox WHERE output_id='$secondOutput' AND message_id IS NOT NULL",
          ),
          2,
        );
        expect(
          await p.scalar(
            "SELECT discarded_count FROM pipeline_output_capacity WHERE output_id='$outputId'",
          ),
          2,
        );
        await reconcileStorage(p.session);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: true,
    testGroupTagsOverride: ['db'],
  );
}
