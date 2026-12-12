@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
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
