@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:correlia_server/src/db/sql_tx.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/postgres_lock_witness.dart';

Matcher _scope() => throwsA(
  isA<IncidentWriteError>().having((e) => e.code, 'code', 'operator_scope'),
);
const _actor = OperatorActor('lock-operator');

void main() {
  final cluster = LockWitnessCluster();
  tearDownAll(cluster.close);
  withServerpod(
    'operator lock plans',
    (builder, _) {
      late IncidentHarness h;
      late List<OperatorIncident> rows;
      setUp(() async {
        h = IncidentHarness(builder.build());
        await IncidentHarness.reset(h.session);
        await h.fire('a', t: 0);
        await h.fire('b', t: 1, labels: {'grp': 'g2'});
        rows = [
          for (final id in await h.incidentIds())
            (id: id, version: (await h.incident(id))['version'] as int),
        ];
      });

      test('A second action is refused even on the same incident', () async {
        final [source, target] = rows;
        for (final first in ['acknowledge', 'link']) {
          await expectLater(
            h.session.db.transaction(($tx) async {
              final tx = ServerpodSqlTx(h.session, $tx, timeoutInSeconds: 5);
              final writer = IncidentWriter(
                h.session,
                beforeQuery: () async {},
              );
              if (first == 'link') {
                await writer.changeMembership(
                  tx,
                  LinkIncidents(source, target),
                  actor: _actor,
                  now: h.now,
                );
              } else {
                await writer.lockOperatorIncident(tx, source.id);
                await writer.acknowledge(
                  tx,
                  source.id,
                  expectedVersion: source.version,
                  actor: _actor,
                  now: h.now,
                );
              }
              await writer.unacknowledge(
                tx,
                source.id,
                expectedVersion: source.version + 1,
                actor: _actor,
                now: h.now,
              );
            }),
            _scope(),
          );
        }
        expect(
          await h.rows("SELECT 1 FROM activity WHERE actor_kind='operator'"),
          isEmpty,
        );
        expect(await h.rows('SELECT 1 FROM incident_links'), isEmpty);
        expect((await h.incident(source.id))['version'], source.version);
      });

      test('A pair locks in canonical order', () async {
        final [low, high] = rows;
        final groupOf = IncidentWriter(h.session, beforeQuery: () async {});
        final groups = await h.session.db.transaction((t) async {
          final tx = ServerpodSqlTx(h.session, t, timeoutInSeconds: 5);
          return [
            await groupOf.groupOf(tx, low.id),
            await groupOf.groupOf(tx, high.id),
          ];
        });
        final buckets = [for (final g in groups) (g.lockKey >> 54) + 512]
          ..sort();
        expect(buckets.first, isNot(buckets.last));
        final witness = await PostgresLockWitness.start(h.session);
        final blockerSession = builder.build(),
            opSession = builder.build(),
            observer = builder.build();
        try {
          for (final groupPhase in [true, false]) {
            final gate = ContentionGate();
            final held = Completer<LockActor>(),
                started = Completer<LockActor>();
            final block = gate.run(
              () => blockerSession.db.transaction((tx) async {
                final id = await pooledLockActor(blockerSession, tx);
                if (groupPhase) {
                  await blockerSession.db.unsafeQuery(
                    'SELECT pg_advisory_xact_lock(1129271890,${buckets.last})',
                    transaction: tx,
                  );
                } else {
                  await blockerSession.db.unsafeQuery(
                    'SELECT id FROM incidents WHERE id=${high.id} FOR NO KEY UPDATE',
                    transaction: tx,
                  );
                }
                held.complete(id);
                await gate.future;
              }),
            );
            try {
              final holder = await held.future;
              final waiter = gate.run(
                () => opSession.db.transaction(($tx) async {
                  final tx = ServerpodSqlTx(
                    opSession,
                    $tx,
                    timeoutInSeconds: 5,
                  );
                  started.complete(
                    await pooledLockActor(
                      opSession,
                      $tx,
                      waiter: SqlTimeouts.poolDefault,
                    ),
                  );
                  final writer = IncidentWriter(
                    opSession,
                    beforeQuery: () async {},
                    lockHangGuardForTest: const Duration(minutes: 2),
                  );
                  return writer.changeMembership(
                    tx,
                    LinkIncidents(rows.last, rows.first),
                    actor: _actor,
                    now: h.now,
                  );
                }),
              );
              await witness.blockedBy(
                await started.future,
                holder,
                waiter,
                statement: groupPhase
                    ? 'correlia_lock_groups'
                    : 'FOR NO KEY UPDATE',
                advisory: groupPhase,
              );
              if (groupPhase) {
                final check = await observer.db.transaction(
                  (tx) => observer.db.unsafeQuery(
                    'SELECT pg_try_advisory_xact_lock(1129271890,${buckets.first})',
                    transaction: tx,
                  ),
                );
                expect(check.single[0], isFalse);
              } else {
                await expectLater(
                  observer.db.unsafeQuery(
                    'SELECT id FROM incidents WHERE id=${low.id} FOR NO KEY UPDATE NOWAIT',
                  ),
                  throwsA(
                    isA<DatabaseQueryException>().having(
                      (e) => e.code,
                      'SQLSTATE',
                      '55P03',
                    ),
                  ),
                );
              }
              expect(
                await h.rows(
                  "SELECT 1 FROM activity WHERE actor_kind='operator'",
                ),
                hasLength(groupPhase ? 0 : 2),
              );
              await gate.join();
              await waiter;
            } finally {
              await gate.join();
              await block;
            }
            rows = [
              for (final id in [low.id, high.id])
                (id: id, version: (await h.incident(id))['version'] as int),
            ];
          }
          expect(
            await h.rows("SELECT 1 FROM activity WHERE actor_kind='operator'"),
            hasLength(2),
          );
        } finally {
          await witness.close();
        }
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: false,
    configOverride: cluster.override,
    testGroupTagsOverride: ['db'],
  );
}
