@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/matcher/query_client.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/pipeline/queue_operations.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';
import '../support/team_fixture.dart';
import 'ingest_config_test.dart' show outputId;

void main() {
  withServerpod(
    'incident retries',
    (builder, _) {
      late IncidentPipeline p;
      setUp(() async {
        p = IncidentPipeline(builder.build());
        await IncidentHarness.reset(p.session);
        await installStorageFixture(p.session, p.clock());
      });
      Future<void> clean() async {
        for (final table in [
          'events',
          'alerts',
          'incidents',
          'incident_alerts',
          'observation_keys',
          'activity',
          'outbox',
          'incident_notification_intents',
        ]) {
          expect(
            await p.scalar('SELECT count(*) FROM $table'),
            0,
            reason: table,
          );
        }
      }

      Future<void> inject(String code) async {
        await p.session.db.unsafeSimpleExecute('''
        CREATE FUNCTION inject_failure() RETURNS trigger LANGUAGE plpgsql AS \$\$
          BEGIN RAISE EXCEPTION 'injected' USING ERRCODE='$code'; END; \$\$;
        CREATE TRIGGER injected BEFORE INSERT ON outbox FOR EACH ROW EXECUTE FUNCTION inject_failure();
        ''');
        addTearDown(
          () => p.session.db.unsafeSimpleExecute(
            'DROP FUNCTION IF EXISTS inject_failure() CASCADE',
          ),
        );
      }

      test('Incident delivery fails after state changes', () async {
        await p.publish(
          [incidentRule('r', count: 1)],
          routed: true,
          subscribers: [outputId],
        );
        await p.seed([problem('a', 0)]);
        await p.session.db.unsafeSimpleExecute(r'''
          CREATE SEQUENCE copy_number START 1;
          CREATE FUNCTION reject_snapshot() RETURNS trigger LANGUAGE plpgsql AS $$
          BEGIN
            IF nextval('copy_number')=2 AND NEW.message_id IS NOT NULL AND
               EXISTS(SELECT FROM incident_notification_intents)
            THEN RAISE EXCEPTION 'injected' USING ERRCODE='40001'; END IF;
            RETURN NEW;
          END; $$;
          CREATE TRIGGER reject_snapshot BEFORE INSERT ON outbox
          FOR EACH ROW EXECUTE FUNCTION reject_snapshot();
        ''');
        addTearDown(
          () => p.session.db.unsafeSimpleExecute(
            'DROP FUNCTION reject_snapshot() CASCADE; DROP SEQUENCE copy_number',
          ),
        );
        final worker = p.worker();
        expect(await worker.processOne(), isTrue);
        expect(await p.scalar('SELECT last_value FROM copy_number'), 2);
        expect(worker.counters.retryReasons, {'serialization': 1});
        await clean();
        expect(await p.scalar('SELECT outcome_json FROM raw_inbox'), isNull);
        expect(
          (await reconcileStorage(p.session)).reserved,
          pipelineFanoutLimit,
        );
        expect(await worker.processOne(), isTrue);
        expect(await p.scalar('SELECT count(*) FROM outbox'), 3);
        expect((await p.outcome())['incident_crossed'], 1);
        await p.ledger(['opened', 'threshold_crossed'], copies: 2);
        expect((await reconcileStorage(p.session)).reserved, 0);
      });

      for (final (code, reason) in [
        ('40001', 'serialization'),
        ('40P01', 'deadlock'),
        ('53200', 'shared_memory'),
      ]) {
        test(
          switch (code) {
            '40001' => 'Serialization retries outlast five attempts',
            '53200' => 'Shared memory pressure',
            _ => 'Deadlock retries on the same pin',
          },
          () async {
            final pin = await p.publish([
              incidentRule('r', count: 1),
            ], routed: true);
            await p.seed([problem('a', 0), problem('b', 0)]);
            await inject(code);
            var sample = 0.0;
            final logs = <String>[];
            final w = PipelineRepository(
              p.session,
              clock: p.clock,
              elapsedForTest: () => Duration.zero,
              jitter: () => sample,
              log: logs.add,
            );
            final attempts = code == '40001' ? 7 : 2;
            for (var n = 1; n <= attempts; n++) {
              expect(await w.processOne(), isTrue);
              await clean();
              final row = (await p.rows(
                'SELECT status,config_snapshot_id,attempt_count,next_attempt_at,processing_epoch FROM raw_inbox',
              )).single;
              expect(row['status'], 'pending');
              expect(row['config_snapshot_id'], pin);
              expect(row['attempt_count'], 0);
              expect(row['processing_epoch'], 0);
              final base = (1 << (n - 1)).clamp(1, 30);
              expect(
                row['next_attempt_at'],
                p.now.add(
                  Duration(milliseconds: base * (sample == 0 ? 500 : 1000)),
                ),
              );
              p.now = row['next_attempt_at'] as DateTime;
              sample = 1;
              expect(w.counters.retryReasons, {reason: n});
              expect(w.counters.transientRetries, n);
            }
            if (code == '53200') expect(logs, contains(contains('53200')));
            await p.session.db.unsafeSimpleExecute(
              'DROP FUNCTION inject_failure() CASCADE',
            );
            expect(await w.processOne(), isTrue);
            expect(await p.scalar('SELECT count(*) FROM outbox'), 2);
            await p.ledger(['opened', 'threshold_crossed', 'member_joined']);
          },
        );
      }
      test('Superseded failure recording cannot move a newer retry', () async {
        await p.publish([incidentRule('r')], routed: true);
        await p.seed([problem('a', 0)]);
        await inject('40001');
        final newer = p.worker();
        final stale = PipelineRepository(
          builder.build(),
          clock: p.clock,
          elapsedForTest: () => Duration.zero,
          beforeRecordErrorForTest: () async {
            expect(await newer.processOne(), isTrue);
          },
        );
        expect(await stale.processOne(), isTrue);
        expect(stale.counters.retryReasons, isEmpty);
        expect(stale.counters.transientRetries, 0);
        expect(newer.counters.retryReasons, {'serialization': 1});
        expect(await p.scalar('SELECT next_attempt_at FROM raw_inbox'), p.now);
        await clean();
      });
      test(
        'Persistent incident work exceeds the processing deadline',
        () async {
          final pin = await p.publish([
            incidentRule('r', count: 1),
          ], routed: true);
          await p.seed([problem('a', 0)]);
          var time = Duration.zero;
          final w = PipelineRepository(
            p.session,
            clock: p.clock,
            retryDelay: (_) => Duration.zero,
            elapsedForTest: () => time,
            beforeIntentWriteForTest: (_) async =>
                time = const Duration(seconds: 10),
            beforeRecordErrorForTest: () async => time = Duration.zero,
          );
          for (var i = 1; i <= 5; i++) {
            expect(await w.processOne(), isTrue);
            await clean();
            expect(await p.scalar('SELECT attempt_count FROM raw_inbox'), i);
            expect(
              await p.scalar('SELECT config_snapshot_id FROM raw_inbox'),
              pin,
            );
          }
          expect(w.counters.retryReasons, {'processing_deadline': 5});
          expect(await p.scalar('SELECT status FROM raw_inbox'), 'failed');
          final ops = QueueOperations(p.session, clock: p.clock);
          final failure = (await ops.list(
            QueueFailureFilter(kind: QueueFailureKind.raw),
          )).failures.single;
          expect(
            (await ops.replayOne(
              QueueFailureKind.raw,
              failure.occurrence,
              'operator',
            )).queued,
            1,
          );
          expect(await p.scalar('SELECT processing_epoch FROM raw_inbox'), 1);
          expect(
            await p.scalar('SELECT config_snapshot_id FROM raw_inbox'),
            pin,
          );
          expect(await p.worker().processOne(), isTrue);
          await p.ledger(['opened', 'threshold_crossed']);
        },
      );
      test('Duplicate reaches only the freshness path', () async {
        await p.publish([incidentRule('r', count: 1)], routed: true);
        await p.commit([problem('a', 0)]);
        final original = (await p.incidents()).single;
        final bucket = ((original['lock_key'] as int) >> 54) + 512;
        await p.seed([problem('a', 0)], at: 2);
        final other = builder.build();
        await other.db.transaction((tx) async {
          await other.db.unsafeQuery(
            'SELECT pg_advisory_xact_lock(1129271890,$bucket)',
            transaction: tx,
          );
          expect(await p.worker().processOne(), isTrue);
          expect(await p.scalar('SELECT "lastObservedAt" FROM alerts'), p.now);
        });
        expect((await p.incidents()).single, original);
        expect((await p.outcome())['duplicate_observation'], 1);
        expect(await p.scalar('SELECT count(*) FROM outbox'), 1);
        await p.ledger(['opened', 'threshold_crossed']);
      });
      Future<Fields> patch({
        required bool query,
        String Function()? value,
      }) async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((r) async {
          await r.drain<void>();
          r.response.write(
            jsonEncode({
              'status': 'success',
              'data': {
                'resultType': 'scalar',
                'result': [0, value?.call() ?? '42'],
              },
            }),
          );
          await r.response.close();
        });
        return {
          'language': 'matcher',
          'version': 1,
          if (query)
            'query_targets': {
              'demo': {'url': 'http://127.0.0.1:${server.port}/api/v1/query'},
            },
          'rules': [
            {
              'id': 'enrich',
              'when': {'field': 'summary', 'op': 'exists'},
              'actions': [
                if (query)
                  {
                    'type': 'query',
                    'target': 'demo',
                    'expr': 'up',
                    'key': 'patch',
                  }
                else
                  {'type': 'set_label', 'key': 'patch', 'value': '42'},
              ],
            },
          ],
        };
      }

      MatcherQueryClient client() {
        final c = MatcherQueryClient(arm: (_, _) => () {});
        addTearDown(c.close);
        return c;
      }

      test(
        'A leased wide row yields and releases its lease on deferral',
        () async {
          final matcher = await patch(query: true);
          // Keep the query-bearing snapshot but do not send external requests.
          (matcher['rules']! as List<Fields>).single['when'] = {
            'field': 'labels.absent',
            'op': 'exists',
          };
          await p.publish([
            incidentRule('wide', keys: ['alertname'], count: 1),
          ], matcher: matcher);
          for (final n in [0, 1]) {
            await p.seed([
              for (var i = 0; i < 1000; i++) problem('node-$n-$i', n),
            ], at: n);
          }
          var leases = 0;
          final w = PipelineRepository(
            p.session,
            clock: p.clock,
            leaseClockForTest: p.clock,
            queryClient: client(),
            elapsedForTest: () => Duration.zero,
            evaluationElapsedForTest: () => Duration.zero,
            afterLeaseForTest: () async {
              leases++;
            },
            jitter: () => 0,
          );
          expect(await w.processOne(), isTrue);
          expect(await w.processOne(), isTrue);
          expect(leases, 2);
          expect(w.counters.retryReasons, {'wide_busy': 1});
          final row = (await p.rows(
            "SELECT lease_token,attempt_count,next_attempt_at FROM raw_inbox WHERE status='pending'",
          )).single;
          expect(row['lease_token'], isNull);
          expect(row['attempt_count'], 0);
          expect(
            row['next_attempt_at'],
            p.now.add(const Duration(milliseconds: 500)),
          );
          p.now = p.now.add(const Duration(milliseconds: 500));
          expect(await w.processOne(), isTrue);
          expect(w.counters.retryReasons, {'wide_busy': 2});
          expect(
            await p.scalar('SELECT resume_at FROM pipeline_wide_turn'),
            p.now.add(const Duration(milliseconds: 500)),
          );
          p.now = p.now.add(const Duration(milliseconds: 500));
          expect(await w.processOne(), isTrue);
          expect(leases, 4);
          expect(
            await p.scalar(
              "SELECT count(*) FROM raw_inbox WHERE status='done'",
            ),
            2,
          );
          expect(await p.scalar('SELECT count(*) FROM incident_alerts'), 2000);
          expect(
            await p.scalar(
              'SELECT count(*) FROM incident_notification_intents',
            ),
            2000,
          );
        },
      );

      test('Lease expiry ends the hold without reviving the lost worker', () async {
        final matcher = await patch(query: true);
        (matcher['rules']! as List<Fields>).single['when'] = {
          'field': 'labels.absent',
          'op': 'exists',
        };
        await p.publish([
          incidentRule('wide', keys: ['alertname'], count: 1),
        ], matcher: matcher);
        await p.seed([for (var i = 0; i < 1000; i++) problem('node-$i', 0)]);
        await p.seed([problem('later', 1)], at: 1);
        await p.session.db.unsafeExecute(
          "UPDATE pipeline_wide_turn SET resume_at='${p.now.add(const Duration(seconds: 1)).toIso8601String()}'",
        );
        PipelineRepository worker({Future<void> Function()? afterLease}) =>
            PipelineRepository(
              p.session,
              clock: p.clock,
              leaseClockForTest: p.clock,
              queryClient: client(),
              elapsedForTest: () => Duration.zero,
              evaluationElapsedForTest: () => Duration.zero,
              afterLeaseForTest: afterLease,
              jitter: () => 0,
            );
        final peer = worker();
        expect(await peer.processOne(), isTrue);
        expect(peer.counters.retryReasons, {'wide_busy': 1});
        p.now = p.now.add(const Duration(seconds: 1));
        final lost = worker(
          afterLease: () async {
            expect(await peer.processOne(), isFalse);
            p.now = p.now.add(const Duration(seconds: 30));
            // The later receipt has an earlier due time than the deferred retry.
            expect(await peer.processOne(), isTrue);
            expect(
              await p.scalar(
                "SELECT status FROM raw_inbox ORDER BY observed_at DESC LIMIT 1",
              ),
              'done',
            );
            expect(await p.scalar('SELECT count(*) FROM events'), 1);
          },
        );
        expect(await lost.processOne(), isTrue);
        expect(await p.scalar('SELECT count(*) FROM events'), 1);
        expect(
          await worker(
            afterLease: () async {
              expect(
                await p.scalar(
                  'SELECT count(*) FROM raw_inbox WHERE wide_deferred',
                ),
                0,
              );
            },
          ).processOne(),
          isTrue,
        );
        expect(await p.scalar('SELECT count(*) FROM events'), 1001);
        expect(
          await p.scalar('SELECT count(*) FROM incident_notification_intents'),
          1001,
        );
      });

      final byPatch = incidentRule('r', keys: ['patch'], count: 1);
      test('A cutoff can remove a match: staged query patch', () async {
        final matcher = await patch(query: true);
        matcher['rules'] = <Fields>[
          {
            'id': 'first',
            'when': {'field': 'summary', 'op': 'exists'},
            'actions': [
              {'type': 'set_label', 'key': 'early', 'value': 'retained'},
            ],
          },
          ...matcher['rules']! as List<Fields>,
        ];
        await p.publish(
          [
            byPatch,
            incidentRule('fallback', keys: ['early']),
          ],
          matcher: matcher,
          subscribers: [outputId],
        );
        var elapsed = Duration.zero;
        final owner = PipelineRepository(
          p.session,
          clock: p.clock,
          leaseClockForTest: p.clock,
          queryClient: client(),
          elapsedForTest: () => elapsed,
          evaluationElapsedForTest: () => Duration.zero,
          beforeStagedPatchForTest: (id) {
            if (id == 'enrich') elapsed = const Duration(seconds: 2);
          },
        );
        await p.commit([problem('a', 0)], owner: owner);
        final event = (await p.events()).single;
        expect(event.labels['early'], 'retained');
        expect(event.labels['patch'], isNull);
        expect((await p.incidents()).single['rule_id'], 'fallback');
        expect(
          await p.scalar(
            "SELECT failure_count FROM matcher_failure WHERE rule_id='enrich'",
          ),
          1,
        );
        await p.ledger(['opened'], copies: 1, eachEffect: true);
        expect(owner.counters.retryReasons, isEmpty);
      });
      test('Lease expires before correlation commit', () async {
        var value = '41';
        await p.publish(
          [byPatch],
          matcher: await patch(query: true, value: () => value),
          routed: true,
          subscribers: [outputId],
        );
        await p.seed([problem('a', 0)]);
        final next = PipelineRepository(
          builder.build(),
          clock: p.clock,
          leaseClockForTest: p.clock,
          queryClient: client(),
          elapsedForTest: () => Duration.zero,
          evaluationElapsedForTest: () => Duration.zero,
        );
        Fields? committed;
        final first = PipelineRepository(
          p.session,
          clock: p.clock,
          leaseClockForTest: p.clock,
          queryClient: client(),
          elapsedForTest: () => Duration.zero,
          evaluationElapsedForTest: () => Duration.zero,
          beforeLeaseLockForTest: (_) async {
            p.now = p.now.add(const Duration(seconds: 31));
            value = '42';
            expect(await next.processOne(), isTrue);
            committed = await p.outcome();
          },
        );
        expect(await first.processOne(), isTrue);
        expect(await p.outcome(), committed);
        expect(first.counters.retryReasons, isEmpty);
        expect((await p.events()).single.labels['patch'], '42');
        expect(
          (await p.incidents()).single['display_parts'].toString(),
          contains('42'),
        );
        expect(await p.scalar('SELECT count(*) FROM outbox'), 3);
        await p.ledger(
          ['opened', 'threshold_crossed'],
          copies: 2,
          eachEffect: true,
        );
      });
      for (final staged in [false, true]) {
        test(
          'A key wait does not discard enrichment: staged $staged',
          () async {
            await p.publish([byPatch], matcher: await patch(query: staged));
            await p.seed([problem('a', 0)]);
            await p.seed([problem('a', 0), problem('b', 1)], at: 1);
            final ready = Completer<void>(), release = Completer<void>();
            final first = PipelineRepository(
              builder.build(),
              clock: p.clock,
              leaseClockForTest: p.clock,
              queryClient: client(),
              elapsedForTest: () => Duration.zero,
              evaluationElapsedForTest: () => Duration.zero,
              afterKeyReservationForTest: () async {
                ready.complete();
                await release.future;
              },
            );
            var time = Duration.zero;
            final w = PipelineRepository(
              p.session,
              clock: p.clock,
              leaseClockForTest: p.clock,
              queryClient: client(),
              elapsedForTest: () => time,
              evaluationElapsedForTest: () => Duration.zero,
              retryDelay: (_) => Duration.zero,
              afterKeyProbeForTest: () async {
                time = const Duration(seconds: 2);
                release.complete();
              },
              beforeRecordErrorForTest: () async => time = Duration.zero,
            );
            final work = first.processOne();
            try {
              await Future.any([
                ready.future,
                work.then<void>((_) => throw StateError('holder exited')),
              ]);
              expect(await w.processOne(), isTrue);
            } finally {
              if (!release.isCompleted) release.complete();
              await work;
            }
            expect(w.counters.retryReasons, {'key_cutoff': 1});
            expect(
              await p.scalar(
                "SELECT attempt_count FROM raw_inbox WHERE status='pending'",
              ),
              0,
            );
            expect(await p.scalar('SELECT count(*) FROM events'), 1);
            await p.ledger(['opened', 'threshold_crossed']);
            expect(await w.processOne(), isTrue);
            expect((await p.outcome())['duplicate_observation'], 1);
            expect((await p.events()).last.labels['patch'], '42');
            await p.ledger(['opened', 'threshold_crossed', 'member_joined']);
          },
        );
      }
      test('Correct and replay a failing regex selection', () async {
        final first = await p.publish([
          incidentRule('old'),
          incidentRule('bad', when: matchName),
        ]);
        await p.seed([problem('node', 0)]);
        final worker = p.worker(regex: controlledRegex(expire: () => true));
        for (var attempt = 0; attempt < 5; attempt++) {
          expect(await worker.processOne(), isTrue);
        }
        await p.ledger([]);
        final ops = QueueOperations(p.session, clock: p.clock);
        final failure = (await ops.list(
          QueueFailureFilter(kind: QueueFailureKind.raw),
        )).failures.single;
        expect(
          await p.scalar('SELECT config_snapshot_id FROM raw_inbox'),
          first,
        );
        final corrected = await p.publish([incidentRule('fixed', count: 1)]);
        expect(
          (await ops.replayOne(
            QueueFailureKind.raw,
            failure.occurrence,
            'operator',
          )).queued,
          1,
        );
        await worker.pinOne();
        expect(await worker.processOne(), isTrue);
        final row = (await p.incidents()).single;
        expect(row['snapshot_id'], corrected);
        expect(row['rule_id'], 'fixed');
        expect(row['observation_count'], 1);
        await p.ledger(['opened', 'threshold_crossed']);
      });

      for (final replayed in [false, true]) {
        test('AS19 Retry and replay', () async {
          await teamPeople(p.session, ['red', 'blue', 'green']);
          Future<String> publish(String team) => p.publish(
            [incidentRule('r', count: 1, team: team)],
            matcher: {
              'language': 'matcher',
              'version': 1,
              'rules': [
                {
                  'id': 'own',
                  'when': {'field': 'summary', 'op': 'exists'},
                  'actions': [
                    {'type': 'team', 'value': 'label $team'},
                  ],
                },
              ],
            },
            routed: true,
            subscribers: [outputId],
          );
          Future<List<Object?>> keys() async => [
            for (final row in await p.rows(
              'SELECT a.team_id AS alert,i.team_id,i.snapshot_id '
              'FROM alerts a,incidents i',
            ))
              ...row.values,
          ];
          final a = await publish('red');
          await p.seed([problem('node', 0)]);
          // A permanent error exhausts its attempts and fails the raw row.
          await inject(replayed ? '23514' : '40001');
          final worker = p.worker();
          for (var n = 0; n < (replayed ? 5 : 1); n++) {
            expect(await worker.processOne(), isTrue);
            await clean();
          }
          final b = await publish('blue');
          await p.session.db.unsafeSimpleExecute(
            'DROP FUNCTION inject_failure() CASCADE',
          );
          final ops = QueueOperations(
            p.session,
            secretStore: testSecretStore,
            clock: p.clock,
          );
          Future<void> replay(QueueFailureKind kind) async {
            final failure = (await ops.list(
              QueueFailureFilter(kind: kind),
            )).failures.first;
            final result = await ops.replayOne(
              kind,
              failure.occurrence,
              'operator',
            );
            expect(result.queued, 1);
          }

          expect(
            await p.scalar('SELECT status FROM raw_inbox'),
            replayed ? 'failed' : 'pending',
          );
          if (replayed) await replay(QueueFailureKind.raw);
          final c = await publish('green');
          expect(await worker.processOne(), isTrue);
          final expected = replayed
              ? ['label blue', 'blue', b]
              : ['label red', 'red', a];
          expect(await keys(), expected);
          expect((await p.events()).single.labels['team'], expected.first);
          expect(p.pin, c);

          Future<List<Fields>> bytes() => p.rows(
            'SELECT delivery_id,payload::text FROM outbox ORDER BY 1',
          );
          final sent = await bytes();
          expect(sent, hasLength(3));
          await p.session.db.unsafeExecute(
            "UPDATE outbox SET status='dead',dead_reason='network'",
          );
          await replay(QueueFailureKind.delivery);
          expect(
            await p.scalar("SELECT count(*) FROM outbox WHERE status='queued'"),
            1,
          );
          expect(await bytes(), sent);
          expect(await keys(), expected);
        });
      }
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: true,
    testGroupTagsOverride: ['db'],
  );
}
