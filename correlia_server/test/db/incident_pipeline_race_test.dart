@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fairness.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/postgres_lock_witness.dart';

void main() {
  final cluster = LockWitnessCluster();
  tearDownAll(cluster.close);
  withServerpod(
    'pipeline concurrency',
    (builder, _) {
      late IncidentPipeline p;
      late Session other;
      setUp(() async {
        p = IncidentPipeline(builder.build());
        other = builder.build();
        await IncidentHarness.reset(p.session);
      });
      final rule = incidentRule('r', count: 2);
      Future<void> simultaneous(List<Fields> a, List<Fields> b) async {
        await p.publish([rule]);
        await p.seed(a);
        await p.seed(b, at: 1);
        final barrier = Completer<void>();
        final arrived = <int>{};
        PipelineRepository worker(Session s) => PipelineRepository(
          s,
          clock: p.clock,
          elapsedForTest: () => Duration.zero,
          afterDiscoveryForTest: (tx) async {
            arrived.add(
              (await s.db.unsafeQuery(
                    'SELECT pg_backend_pid()',
                    transaction: tx,
                  )).single[0]
                  as int,
            );
            if (arrived.length == 2) barrier.complete();
            await barrier.future;
          },
        );
        final owners = [worker(p.session), worker(other)];
        expect(
          await Future.wait(
            owners.map(
              (o) => o.processOne().whenComplete(() {
                if (!barrier.isCompleted) barrier.complete();
              }),
            ),
          ),
          [true, true],
        );
        expect(arrived, hasLength(2));
        for (final o in owners) {
          expect(o.counters.transientRetries, 0);
          expect(o.counters.internalAttempts, 0);
        }
        expect(
          await p.scalar("SELECT count(*) FROM raw_inbox WHERE status='done'"),
          2,
        );
        for (final i in await p.incidents()) {
          expect(i['active_members'], 2);
          expect(i['status'], 'open');
          expect(i['crossed_version'], 3);
        }
      }

      test('AS17 Ordered fold', () async {
        await p.publish([rule], excluded: ['team']);
        Fields own(int t, String? team, {String name = 'node'}) =>
            problem(name, t, labels: {'team': ?team});
        Future<List<Fields>> stored() => p.rows(
          "SELECT team_id,version FROM alerts ORDER BY id",
        );
        await p.commit([
          own(3, 'last'),
          own(1, 'early'),
          own(2, 'middle'),
          own(3, 'copy'),
        ], at: 3);
        expect((await stored()).single['team_id'], 'last');
        await p.commit([own(5, null), own(4, 'four'), own(3, 'again')], at: 5);
        expect((await stored()).single['team_id'], isNull);

        // Another writer commits between the forecast and the locked fold.
        Future<PipelineRepository> crossed(Fields mine, Fields theirs) async {
          var ran = false;
          final peer = p.worker();
          await p.seed([mine], at: 20);
          final owner = PipelineRepository(
            other,
            clock: p.clock,
            retryDelay: (_) => Duration.zero,
            elapsedForTest: () => Duration.zero,
            afterDiscoveryForTest: (_) async {
              if (ran) return;
              ran = true;
              await p.seed([theirs], at: 21);
              expect(await peer.processOne(), isTrue);
            },
          );
          expect(await owner.processOne(), isTrue);
          expect(ran, isTrue);
          return owner;
        }

        // The forecast still wins over an older peer.
        await crossed(own(8, 'mine'), own(7, 'peer'));
        expect((await stored()).single['team_id'], 'mine');
        // The forecast loses to a newer peer and leaks nothing.
        final owner = await crossed(own(9, 'loser'), own(10, 'winner'));
        expect((await stored()).single['team_id'], 'winner');
        while (await owner.processOne()) {}
        expect((await stored()).single['team_id'], 'winner');
        expect(
          await p.scalar("SELECT count(*) FROM raw_inbox WHERE status!='done'"),
          0,
        );
      });

      test('A deferred firing precedes its clear', () async {
        await p.publish([
          incidentRule('wide', keys: ['alertname'], count: 1),
        ]);
        await p.seed([for (var i = 0; i < 1000; i++) problem('node-$i', 0)]);
        await p.seed([problem('node-0', 1, clear: true)], at: 1);
        await p.session.db.unsafeExecute(
          "UPDATE pipeline_wide_turn SET resume_at='${p.now.add(const Duration(seconds: 1)).toIso8601String()}'",
        );
        final worker = PipelineRepository(
          p.session,
          clock: p.clock,
          elapsedForTest: () => Duration.zero,
          jitter: () => 0,
        );
        expect(await worker.processOne(), isTrue);
        expect(worker.counters.retryReasons, {'wide_busy': 1});
        final overtook = await worker.processOne();
        p.now = p.now.add(const Duration(seconds: 1));
        expect(await worker.processOne(), isTrue);
        expect(await p.scalar('SELECT count(*) FROM incidents'), 1000);
        expect(
          await p.scalar('SELECT count(*) FROM incident_notification_intents'),
          1000,
        );
        expect(overtook, isFalse);
        expect(await worker.processOne(), isTrue);
        expect(
          await p.scalar(
            "SELECT count(*) FROM incidents WHERE status='resolved'",
          ),
          1,
        );
        expect(
          await p.scalar("SELECT count(*) FROM incidents WHERE status='open'"),
          999,
        );
        expect(
          await p.scalar("SELECT count(*) FROM raw_inbox WHERE status='done'"),
          2,
        );
        expect(
          await p.scalar(
            "SELECT count(*) FROM activity WHERE change_kind='threshold_crossed'",
          ),
          1000,
        );
      });

      test(
        'Death during a deferred claim leaves the original row reclaimable',
        () async {
          await publishFairness(p.session, p.clock, rules: 1);
          final peer = p.worker();
          for (final name in ['deferred', 'later']) {
            await storeFairness(
              p.session,
              p.now,
              const Uuid().v4(),
              name,
              wide: true,
            );
            expect(await peer.pinOne(), isTrue);
            p.now = p.now.add(const Duration(seconds: 1));
          }
          await p.session.db.unsafeExecute(
            "UPDATE pipeline_wide_turn SET resume_at='${p.now.add(const Duration(seconds: 1)).toIso8601String()}'",
          );
          expect(await peer.processOne(), isTrue);
          expect(peer.counters.retryReasons, {'wide_busy': 1});
          await storeFairness(
            p.session,
            p.now,
            const Uuid().v4(),
            'other',
            wide: false,
          );
          expect(await peer.pinOne(), isTrue);
          expect(await peer.processOne(), isTrue);
          expect(
            await p.scalar(
              "SELECT status FROM raw_inbox WHERE source_id='$smallSource'",
            ),
            'done',
          );
          p.now = p.now.add(const Duration(seconds: 1));
          final lost = StateError(
            'worker stopped before recording any outcome',
          );
          bool? skipped;
          final holder = PipelineRepository(
            other,
            clock: p.clock,
            elapsedForTest: () => Duration.zero,
            afterClaim: () async {
              // The raw row is locked, but a peer must not skip ahead.
              skipped = await peer.processOne();
              throw lost;
            },
            // Model process death: transaction rollback, no retry recorder.
            beforeRecordErrorForTest: () async => throw lost,
          );
          await expectLater(holder.processOne(), throwsA(same(lost)));
          expect(skipped, isFalse);
          expect(await peer.processOne(), isTrue);
          expect(
            await p.scalar(
              "SELECT status FROM raw_inbox ORDER BY observed_at LIMIT 1",
            ),
            'done',
          );
          expect(
            await p.scalar(
              'SELECT count(*) FROM raw_inbox WHERE wide_deferred',
            ),
            0,
          );
          p.now = p.now.add(const Duration(seconds: 1));
          expect(await peer.processOne(), isTrue);
          expect(
            await p.scalar(
              'SELECT count(*) FROM incident_notification_intents',
            ),
            2001,
          );
        },
      );

      test('Other sources progress between wide commits', () async {
        await publishFairness(p.session, p.clock, rules: 1);
        final peer = p.worker();
        for (final tag in ['a', 'b', 'c', 'small']) {
          await storeFairness(
            p.session,
            p.now,
            const Uuid().v4(),
            tag,
            wide: tag != 'small',
          );
          p.now = p.now.add(const Duration(seconds: 1));
        }
        // Two wide rows are pinned. A third is ahead of the unrelated
        // receipt in the pin queue. Neither queue may hide the small row.
        expect(await peer.pinOne(), isTrue);
        expect(await peer.pinOne(), isTrue);
        expect(await peer.processOne(), isTrue);
        expect(await p.scalar('SELECT count(*) FROM incidents'), 1000);
        expect(await peer.pinOne(), isTrue);
        expect(await peer.processOne(), isTrue);
        expect(
          await p.scalar(
            "SELECT status FROM raw_inbox WHERE source_id='$smallSource'",
          ),
          'done',
        );
        expect(await p.scalar('SELECT count(*) FROM incidents'), 1001);
        expect(await peer.pinOne(), isTrue);
        p.now = p.now.add(const Duration(microseconds: 999999));
        expect(await peer.processOne(), isTrue);
        expect(peer.counters.retryReasons, {'wide_busy': 1});
        expect(await p.scalar('SELECT count(*) FROM observation_keys'), 1001);
        expect(await p.scalar('SELECT count(*) FROM events'), 1001);
        expect(await p.scalar('SELECT sum(attempt_count) FROM raw_inbox'), 0);
        // At the boundary the older eligible wide row wins again, even
        // when a stream of new narrow work is ready to claim.
        p.now = p.now.add(const Duration(microseconds: 1));
        for (var i = 0; i < 3; i++) {
          await storeFairness(
            p.session,
            p.now,
            const Uuid().v4(),
            'later-$i',
            wide: false,
          );
          expect(await peer.pinOne(), isTrue);
        }
        expect(await peer.processOne(), isTrue);
        expect(await p.scalar('SELECT count(*) FROM incidents'), 2001);
        for (var i = 0; i < 3; i++) {
          expect(await peer.processOne(), isTrue);
        }
        expect(await p.scalar('SELECT count(*) FROM incidents'), 2004);
        p.now = p.now.add(const Duration(seconds: 1));
        expect(await peer.processOne(), isTrue);
        expect(
          await p.scalar("SELECT count(*) FROM raw_inbox WHERE status='done'"),
          7,
        );
        for (final table in [
          'incidents',
          'events',
          'incident_alerts',
          'incident_notification_intents',
        ]) {
          expect(
            await p.scalar('SELECT count(*) FROM $table'),
            3004,
            reason: table,
          );
        }
        expect(
          await p.scalar(
            "SELECT count(*) FROM activity WHERE entity_kind='incident'",
          ),
          6008,
        );
      });

      test(
        'A held wide turn defers another worker before group locks',
        () async {
          await publishFairness(p.session, p.clock, rules: 1);
          final peer = p.worker();
          for (final tag in ['a', 'b']) {
            await storeFairness(
              p.session,
              p.now,
              const Uuid().v4(),
              tag,
              wide: true,
            );
            expect(await peer.pinOne(), isTrue);
            p.now = p.now.add(const Duration(seconds: 1));
          }
          final first = PipelineRepository(
            other,
            clock: p.clock,
            elapsedForTest: () => Duration.zero,
            afterGroupLocksForTest: (_) async {
              await peer.processOne();
            },
          );
          expect(await first.processOne(), isTrue);
          expect(first.counters.retryReasons, isEmpty);
          expect(peer.counters.retryReasons, {'wide_busy': 1});
          expect(
            await p.scalar(
              "SELECT attempt_count FROM raw_inbox WHERE status='pending'",
            ),
            0,
          );
          expect(await p.scalar('SELECT count(*) FROM incidents'), 1000);
          p.now = p.now.add(const Duration(seconds: 1));
          expect(await peer.processOne(), isTrue);
          expect(await p.scalar('SELECT count(*) FROM incidents'), 2000);
        },
      );

      test(
        'A rolled-back wide settlement yields after recording the retry',
        () async {
          await publishFairness(p.session, p.clock, rules: 1);
          await storeFairness(
            p.session,
            p.now,
            const Uuid().v4(),
            'rollback',
            wide: true,
          );
          final worker = p.worker();
          expect(await worker.pinOne(), isTrue);
          await p.session.db.unsafeSimpleExecute(r'''
          CREATE FUNCTION reject_turn() RETURNS trigger LANGUAGE plpgsql AS $$
          BEGIN
            IF EXISTS (SELECT FROM events) THEN
              RAISE EXCEPTION 'injected' USING ERRCODE='40001';
            END IF;
            RETURN NEW;
          END; $$;
          CREATE TRIGGER reject_turn AFTER UPDATE ON pipeline_wide_turn
          FOR EACH ROW EXECUTE FUNCTION reject_turn();
        ''');
          try {
            expect(await worker.processOne(), isTrue);
            expect(worker.counters.retryReasons, {'serialization': 1});
            expect(
              await p.scalar('SELECT resume_at FROM pipeline_wide_turn'),
              p.now.add(const Duration(seconds: 1)),
            );
            expect(await p.scalar('SELECT count(*) FROM events'), 0);
            expect(await p.scalar('SELECT count(*) FROM incidents'), 0);
            expect(await p.scalar('SELECT count(*) FROM activity'), 0);
            expect(await p.scalar('SELECT attempt_count FROM raw_inbox'), 0);
          } finally {
            await p.session.db.unsafeSimpleExecute(
              'DROP FUNCTION reject_turn() CASCADE',
            );
          }
          final peer = PipelineRepository(
            other,
            clock: p.clock,
            elapsedForTest: () => Duration.zero,
          );
          expect(await peer.processOne(), isTrue);
          expect(peer.counters.retryReasons, {'wide_busy': 1});
          expect(await p.scalar('SELECT attempt_count FROM raw_inbox'), 0);
          p.now = p.now.add(const Duration(seconds: 1));
          expect(await peer.processOne(), isTrue);
          expect(await p.scalar('SELECT status FROM raw_inbox'), 'done');
          expect(await p.scalar('SELECT count(*) FROM incidents'), 1000);
          expect(
            await p.scalar(
              'SELECT count(*) FROM incident_notification_intents',
            ),
            1000,
          );
        },
      );

      test(
        'Many operations in few groups take a turn and tolerate clock reversal',
        () async {
          await publishFairness(p.session, p.clock, competing: true);
          final worker = p.worker();
          for (final name in ['a', 'b', 'c', 'small']) {
            await storeFairness(
              p.session,
              p.now,
              const Uuid().v4(),
              name,
              wide: name != 'small',
              second: name == 'b',
              grouped: true,
            );
            p.now = p.now.add(const Duration(seconds: 1));
          }
          expect(await worker.pinOne(), isTrue);
          expect(await worker.pinOne(), isTrue);
          expect(await worker.processOne(), isTrue);
          expect(await p.scalar('SELECT count(*) FROM incidents'), 416);
          expect(await p.scalar('SELECT count(*) FROM incident_alerts'), 32000);
          expect(await worker.pinOne(), isTrue);
          expect(await worker.processOne(), isTrue);
          expect(
            await p.scalar(
              "SELECT status FROM raw_inbox WHERE source_id='$smallSource'",
            ),
            'done',
          );
          expect(await worker.processOne(), isTrue);
          expect(worker.counters.retryReasons, {'wide_busy': 1});
          await p.session.db.unsafeExecute(
            "UPDATE pipeline_wide_turn SET resume_at=resume_at+interval '1 hour'",
          );
          expect(await worker.processOne(), isTrue);
          expect(await p.scalar('SELECT count(*) FROM incident_alerts'), 64032);
          expect(
            await p.scalar(
              'SELECT count(*) FROM incident_notification_intents',
            ),
            864,
          );
        },
      );

      for (final reason in [
        'batch_bound',
        'output_deferral',
        'processing_deadline',
      ]) {
        test('A wide $reason yields to a smaller receipt', () async {
          final park = reason == 'batch_bound',
              block = reason == 'output_deferral';
          await publishFairness(
            p.session,
            p.clock,
            rules: park ? 9 : 1,
            subscribe: park,
            block: block,
          );
          for (final tag in ['first', 'older', 'small']) {
            await storeFairness(
              p.session,
              p.now,
              const Uuid().v4(),
              tag,
              wide: tag != 'small',
            );
            p.now = p.now.add(const Duration(seconds: 1));
          }
          final peer = p.worker();
          expect(await peer.pinOne(), isTrue);
          expect(await peer.pinOne(), isTrue);
          await p.session.db.unsafeExecute(
            "UPDATE pipeline_wide_turn SET resume_at='${p.now.add(const Duration(seconds: 1)).toIso8601String()}'",
          );
          expect(await peer.processOne(), isTrue);
          expect(peer.counters.retryReasons, {'wide_busy': 1});
          expect(
            await p.scalar(
              'SELECT count(*) FROM raw_inbox WHERE wide_deferred',
            ),
            1,
          );
          p.now = p.now.add(const Duration(seconds: 1));
          var elapsed = Duration.zero;
          final first = PipelineRepository(
            other,
            clock: p.clock,
            elapsedForTest: () => elapsed,
            afterGroupLocksForTest: (_) async {
              if (reason == 'processing_deadline') {
                elapsed = const Duration(seconds: 10);
              }
            },
            beforeRecordErrorForTest: () async => elapsed = Duration.zero,
          );
          expect(await first.processOne(), isTrue);
          expect(
            await p.scalar(
              'SELECT count(*) FROM raw_inbox WHERE wide_deferred',
            ),
            0,
          );
          expect(await p.scalar('SELECT count(*) FROM events'), 0);
          expect(
            await p.scalar(
              "SELECT count(*) FROM activity WHERE entity_kind='incident'",
            ),
            0,
          );
          expect(
            await p.scalar('SELECT resume_at FROM pipeline_wide_turn'),
            p.now.add(const Duration(seconds: 1)),
          );
          if (park) {
            expect(
              await p.scalar('SELECT "errorClass" FROM pipeline_failures'),
              'batch_bound',
            );
          } else if (block) {
            expect(
              await p.scalar(
                'SELECT sum(demand_rows)::bigint FROM pipeline_output_capacity',
              ),
              1000,
            );
          } else {
            expect(first.counters.retryReasons, {'processing_deadline': 1});
            expect(
              await p.scalar('SELECT sum(attempt_count) FROM raw_inbox'),
              1,
            );
          }
          expect(await peer.pinOne(), isTrue);
          expect(await peer.processOne(), isTrue);
          expect(
            await p.scalar(
              "SELECT status FROM raw_inbox WHERE source_id='$smallSource'",
            ),
            'done',
          );
          expect(await p.scalar('SELECT count(*) FROM events'), 1);
          await p.ledger([
            for (var i = 0; i < (park ? 9 : 1); i++) ...[
              'opened',
              'threshold_crossed',
            ],
          ], copies: park ? 18 : 0);
        });
      }

      test('COR-1 concurrent threshold crossing', () async {
        await simultaneous([problem('a', 0)], [problem('b', 1)]);
        await p.ledger(['opened', 'member_joined', 'threshold_crossed']);
      });
      test('Opposite batch order', () async {
        await simultaneous(
          [
            problem('a', 0),
            problem('b', 0, labels: {'grp': 'two'}),
          ],
          [
            problem('c', 1, labels: {'grp': 'two'}),
            problem('d', 1),
          ],
        );
        await p.ledger([
          'opened',
          'opened',
          'member_joined',
          'threshold_crossed',
          'member_joined',
          'threshold_crossed',
        ]);
        expect(
          await p.scalar(
            'SELECT count(DISTINCT alert_id) FROM incident_alerts WHERE active',
          ),
          4,
        );
      });
      for (final closeFirst in [true, false]) {
        test('COR-2 close races admission: close first $closeFirst', () async {
          await p.publish([rule]);
          await p.commit([problem('a', 0)]);
          final id = (await p.h.incidentIds()).single;
          await p.seed([problem('b', 1)], at: 1);
          final closing = Completer<void>();
          late Future<OperatorOutcome> close;
          final w = PipelineRepository(
            p.session,
            clock: p.clock,
            elapsedForTest: () => Duration.zero,
            afterDiscoveryForTest: (tx) async {
              if (closeFirst) {
                close = p.h.close(id, via: other, version: 1);
                expect(await close, OperatorOutcome.applied);
              }
            },
            afterGroupLocksForTest: (tx) async {
              if (closeFirst) return;
              close = p.h.close(
                id,
                via: other,
                version: 3,
                onStart: (s, t) async {
                  closing.complete();
                },
              );
              await closing.future;
            },
          );
          expect(await w.processOne(), isTrue);
          expect(await close, OperatorOutcome.applied);
          expect(await p.h.status(id), 'closed');
          if (closeFirst) {
            expect(
              await p.scalar(
                "SELECT count(*) FROM incidents WHERE status='open' AND admission_open",
              ),
              1,
            );
            expect(
              await p.scalar(
                "SELECT predecessor_id FROM incident_links WHERE reason='closed'",
              ),
              id,
            );
            await p.ledger(['opened', 'closed', 'opened']);
          } else {
            expect((await p.incidents()).single['active_members'], 2);
            await p.ledger([
              'opened',
              'member_joined',
              'threshold_crossed',
              'closed',
            ]);
          }
        });
      }
      Future<void> interleave(
        Future<void> Function() move,
        String reason,
      ) async {
        final w = PipelineRepository(
          p.session,
          clock: p.clock,
          elapsedForTest: () => Duration.zero,
          retryDelay: (_) => Duration.zero,
          afterDiscoveryForTest: (_) => move(),
        );
        expect(await w.processOne(), isTrue);
        expect(w.counters.retryReasons, {reason: 1});
        expect(
          await p.scalar(
            "SELECT attempt_count FROM raw_inbox WHERE status='pending'",
          ),
          0,
        );
        expect(w.counters.transientRetries, 1);
        expect(await p.worker().processOne(), isTrue);
        expect(
          await p.scalar("SELECT count(*) FROM raw_inbox WHERE status!='done'"),
          0,
        );
      }

      Future<void> applyPeer(Fields event, int t) async {
        await p.seed([event], at: t);
        final worker = PipelineRepository(
          other,
          clock: p.clock,
          elapsedForTest: () => Duration.zero,
        );
        expect(await worker.processOne(), isTrue);
        expect(worker.counters.internalAttempts, 0);
      }

      for (final first in [true, false]) {
        test('COR-9 cross-rule join: first seen $first', () async {
          await p.publish([rule]);
          if (!first) await p.commit([problem('a', 0)]);
          await p.seed([problem('a', 5, clear: true)], at: 5);
          await p.publish([incidentRule('other')]);
          await interleave(() async {
            await applyPeer(problem('a', 3), 3);
            expect(
              await p.scalar(
                'SELECT count(*) FROM incident_alerts WHERE active',
              ),
              first ? 1 : 2,
            );
          }, first ? 'plan_changed' : 'lock_set_stale');
          expect(
            await p.scalar('SELECT count(*) FROM incident_alerts WHERE active'),
            0,
          );
          await p.ledger([
            if (!first) 'opened',
            'opened',
            'resolved',
            if (!first) 'resolved',
          ]);
        });
      }
      test('COR-9 latest membership moves', () async {
        await p.publish([rule]);
        await p.commit([problem('a', 0), problem('a', 1, clear: true)], at: 1);
        await p.seed([problem('a', 6)], at: 6);
        await p.publish([
          incidentRule('r', keys: ['alertname']),
        ]);
        await interleave(() async {
          await applyPeer(problem('a', 3), 3);
          await applyPeer(problem('a', 4, clear: true), 4);
        }, 'lock_set_stale');
        expect(
          await p.scalar('SELECT count(*) FROM incident_alerts WHERE active'),
          1,
        );
        await p.ledger([
          'opened',
          'resolved',
          'opened',
          'resolved',
          'reopened',
        ]);
      });
      for (final us in [1000000, 999999]) {
        test(
          us == 1000000
              ? 'A successful wait consumes the deadline'
              : 'A brief wait does not excuse excess work',
          () async {
            await p.publish([rule], routed: true);
            await p.commit([problem('a', 0)]);
            await p.seed([problem('b', 1)], at: 1);
            final key =
                (await p.scalar('SELECT lock_key FROM incidents')) as int;
            final free = us == 1000000;
            final witness = await PostgresLockWitness.start(p.session);
            addTearDown(witness.close);
            for (var attempt = 1; attempt <= (free ? 1 : 5); attempt++) {
              final gate = ContentionGate();
              final held = Completer<LockActor>();
              final holder = gate.run(
                () => other.db.transaction((tx) async {
                  final actor = await pooledLockActor(other, tx);
                  await other.db.unsafeQuery(
                    'SELECT pg_advisory_xact_lock(1129271890,${(key >> 54) + 512})',
                    transaction: tx,
                  );
                  held.complete(actor);
                  await gate.future;
                }),
              );
              final blocked = Completer<LockActor>();
              var time = Duration.zero;
              var measured = 0;
              final worker = PipelineRepository(
                p.session,
                clock: p.clock,
                elapsedForTest: () => time,
                retryDelay: (_) => Duration.zero,
                afterDiscoveryForTest: (tx) async => blocked.complete(
                  await pooledLockActor(
                    p.session,
                    tx,
                    waiter: SqlTimeouts.pipelineWork,
                  ),
                ),
                measuredGroupWaitForTest: (d) {
                  measured++;
                  return time = Duration(microseconds: us);
                },
                beforeIntentWriteForTest: (_) async =>
                    time = const Duration(seconds: 10),
                beforeRecordErrorForTest: () async => time = Duration.zero,
              );
              final actor = await Future.any([
                held.future,
                holder.then<LockActor>(
                  (_) => throw StateError('holder exited'),
                ),
              ]);
              final work = gate.run(worker.processOne);
              try {
                final waiter = await Future.any([
                  blocked.future,
                  work.then<LockActor>(
                    (_) => throw StateError('waiter exited'),
                  ),
                ]);
                await witness.blockedBy(
                  waiter,
                  actor,
                  work,
                  statement: 'correlia_lock_groups',
                  advisory: true,
                );
              } finally {
                await gate.join();
              }
              expect(await work, isTrue);
              await holder;
              expect(measured, 1);
              expect(
                await p.scalar(
                  "SELECT attempt_count FROM raw_inbox WHERE status!='done'",
                ),
                free ? 0 : attempt,
              );
              expect(worker.counters.retryReasons, {
                (free ? 'wait_deadline' : 'processing_deadline'): 1,
              });
              await p.ledger(['opened']);
            }
            if (free) {
              expect(await p.worker().processOne(), isTrue);
              await p.ledger(['opened', 'member_joined', 'threshold_crossed']);
            } else {
              expect(
                await p.scalar(
                  "SELECT count(*) FROM raw_inbox WHERE status='failed'",
                ),
                1,
              );
              expect(
                await p.scalar('SELECT count(*) FROM pipeline_failures'),
                1,
              );
              expect(await p.scalar('SELECT count(*) FROM outbox'), 1);
            }
          },
        );
      }
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: false,
    configOverride: cluster.override,
    testGroupTagsOverride: ['db'],
  );
}
