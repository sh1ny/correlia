@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/event.dart' show EventSeverity;
import 'package:correlia_server/src/db/sql_tx.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/postgres_lock_witness.dart';

Matcher _refused(String code) =>
    throwsA(isA<IncidentWriteError>().having((e) => e.code, 'code', code));

void main() {
  final cluster = LockWitnessCluster();
  tearDownAll(cluster.close);
  withServerpod(
    'incident locking',
    (builder, _) {
      late IncidentHarness h;

      setUp(() async {
        final session = builder.build();
        await IncidentHarness.reset(session);
        h = IncidentHarness(session);
      });

      tearDown(() async => h.expectCountersMatch());

      /// Runs [holder] until it parks, then [waiter] until the lock witness
      /// sees it wait for the holder on [statement]; then releases both.
      ///
      /// [holder] gets `capture`, which records its backend identity, and
      /// `park`, which reports it held and waits for the release. With
      /// [advisory] false the wait is on a row lock. [whileBlocked] runs after
      /// the witness sees the wait and before the release.
      Future<(Future<A>, Future<B>)> contend<A, B>(
        Future<A> Function(TxHook capture, Future<void> Function() park) holder,
        Future<B> Function(TxHook enter) waiter, {
        String statement = 'correlia_lock_groups',
        bool advisory = true,
        Future<void> Function()? whileBlocked,
      }) async {
        final witness = await PostgresLockWitness.start(h.session);
        try {
          final gate = ContentionGate();
          final held = Completer<LockActor>();
          LockActor? actor;
          final first = gate.run(
            () => holder(
              (s, tx) async => actor = await pooledLockActor(s, tx),
              () async {
                held.complete(actor!);
                await gate.future;
              },
            ),
          );
          final entered = Completer<LockActor>();
          late Future<B> second;
          try {
            final blocker = await Future.any([
              held.future,
              first.then<LockActor>(
                (_) => throw StateError('the holder did not park'),
              ),
            ]);
            second = gate.run(
              () => waiter(
                (s, tx) async => entered.complete(
                  await pooledLockActor(s, tx, waiter: SqlTimeouts.poolDefault),
                ),
              ),
            );
            final waiting = await Future.any([
              entered.future,
              second.then<LockActor>(
                (_) => throw StateError('the waiter did not start'),
              ),
            ]);
            await witness.blockedBy(
              waiting,
              blocker,
              second,
              statement: statement,
              advisory: advisory,
            );
            await whileBlocked?.call();
          } finally {
            await gate.join();
          }
          return (first, second);
        } finally {
          await witness.close();
        }
      }

      /// A holder that parks just before it commits.
      TxHook parkBeforeCommit(
        TxHook capture,
        Future<void> Function() park,
      ) => (s, tx) async {
        await capture(s, tx);
        await park();
      };

      /// Whether another transaction could take each of [keys]: false means
      /// a transaction holds it.
      Future<List<bool>> groupLocksFree(List<int> keys) async {
        final probe = builder.build();
        return probe.db.transaction(
          (tx) async => [
            for (final key in keys)
              (await probe.db.unsafeQuery(
                    'SELECT pg_try_advisory_xact_lock(1129271890,@key::int)',
                    parameters: QueryParameters.named({
                      'key': (key >> 54) + 512,
                    }),
                    transaction: tx,
                  )).single[0]
                  as bool,
          ],
        );
      }

      Future<int> count(String table) async =>
          (await h.rows('SELECT count(*) AS n FROM $table')).single['n'] as int;

      Future<(String, String)> collision() async {
        final seen = <int, (String, int)>{};
        for (var i = 0; i <= 1024; i++) {
          final label = 'host$i';
          final event = h.event('x', at: at(1), labels: {'grp': label});
          final c = (await h.candidates(event)).single;
          final key = GroupAddress(
            event.tenant,
            c.rule.id,
            c.key.digest,
          ).lockKey;
          final bucket = (key >> 54) + 512;
          if (seen[bucket] case (final prior, final old) when old != key) {
            return (prior, label);
          }
          seen[bucket] = (label, key);
        }
        throw StateError('Expected two distinct full keys in one bucket');
      }

      test('A bucket collision is not a discovered group', () async {
        final (a, b) = await collision();
        final late = await h.firing('x', t: 1, labels: {'grp': a});
        final other = builder.build();
        await expectLater(
          other.db.transaction(($tx) async {
            final tx = ServerpodSqlTx(other, $tx, timeoutInSeconds: 5);
            final w = IncidentWriter(other, beforeQuery: () async {});
            final groups = await w.groupsFor(tx, [GroupDiscovery.of(late)]);
            await h.fire('x', t: 0, labels: {'grp': b});
            await w.lockGroups(tx, groups);
            await w.prepare(tx, [late]);
          }),
          _refused('lock_set_stale'),
        );
        final id = (await h.incidentIds()).single;
        await h.applyAll(
          [late],
          afterLock: (s, tx) async {
            final held = await s.db.unsafeQuery(
              "SELECT count(*) FROM pg_locks WHERE locktype='advisory' AND pid=pg_backend_pid() AND classid=1129271890",
              transaction: tx,
            );
            expect(held.single[0], 1);
          },
        );
        expect(await h.activeIn('x'), [id]);
        expect((await h.incident(id))['observation_count'], 2);
      });

      test('Different groups in one bucket', () async {
        final (a, b) = await collision();
        final x = await h.firing('x', t: 0, labels: {'grp': a});
        final y = await h.firing('y', t: 1, labels: {'grp': b});
        final (first, second) = await contend(
          (capture, park) =>
              h.applyAll([x], beforeCommit: parkBeforeCommit(capture, park)),
          (enter) => h.applyAll([y], via: builder.build(), onStart: enter),
        );
        expect((await first).single.opened, 1);
        expect((await second).single.opened, 1);
        final [left, right] = await h.incidentIds();
        expect(await h.activeIn('x'), [left]);
        expect(await h.activeIn('y'), [right]);
        expect(
          (await h.incident(left))['lock_key'],
          isNot((await h.incident(right))['lock_key']),
        );
        for (final id in [left, right]) {
          expect(await h.ledger(id), [(1, 'opened')]);
          expect((await h.incident(id))['active_members'], 1);
        }
      });

      test('batched membership and versions match individual commits', () async {
        Future<List<Object?>> run({required bool batch}) async {
          h.publish([
            incidentRule(
              'old',
              count: 2,
              unit: 'distinct_hosts',
              hostField: 'labels.host',
              cap: 6,
            ),
          ]);
          const a = {'grp': 'g', 'host': 'a'};
          const b = {'grp': 'g', 'host': 'b'};
          await h.fire('closed', t: 0, labels: a);
          await h.close((await h.incidentIds()).single);
          await h.clear('closed', t: 1);
          await h.fire('x', t: 2, labels: a);
          Future<void> apply(List<AlertChange> changes) async {
            if (batch) {
              await h.applyAll(changes);
            } else {
              for (final change in changes) {
                await h.apply(change);
              }
            }
          }

          await apply([
            await h.firing('closed', t: 3, labels: b),
            await h.firing(
              'x',
              t: 4,
              labels: b,
              severity: EventSeverity.critical,
            ),
            await h.clearing('closed', t: 5),
            await h.firing('closed', t: 6, labels: a),
            await h.firing('new', t: 10, labels: b),
            await h.clearing('new', t: 11),
            await h.firing('new', t: 12, labels: a),
          ]);
          h.publish([incidentRule('replacement', count: 1)]);
          await apply([
            await h.firing('new', t: 13, labels: b),
            await h.clearing('x', t: 14),
            await h.clearing('closed', t: 15),
          ]);
          await h.expectCountersMatch();
          final ids = await h.incidentIds();
          expect(ids, hasLength(4));
          return [
            for (final id in ids) await h.entries(id),
            for (final (from, to, reason) in await h.links())
              (ids.indexOf(from), ids.indexOf(to), reason),
            ...await h.rows(
              '''SELECT to_jsonb(i)-'id'-'created_at'-'updated_at'-'closed_at' AS state
              FROM incidents i ORDER BY id''',
            ),
            ...await h.rows(
              '''SELECT dense_rank() OVER(ORDER BY incident_id) AS incident,
              dense_rank() OVER(ORDER BY alert_id) AS alert,
              row_number() OVER(ORDER BY join_seq) AS joined,
              to_jsonb(m)-'incident_id'-'alert_id'-'join_seq' AS member
              FROM incident_alerts m ORDER BY incident_id,alert_id''',
            ),
            ...await h.rows(
              '''SELECT rule_id,group_digest,host_key,members FROM incident_hosts
              JOIN incidents ON id=incident_id ORDER BY id,host_key''',
            ),
          ];
        }

        final individual = await run(batch: false);
        await IncidentHarness.reset(h.session);
        h = IncidentHarness(h.session);
        expect(await run(batch: true), individual);
      });

      test('cor1_concurrent_problems_enter_one_uncapped_group', () async {
        h.publish([incidentRule('r', count: 2)]);
        final x = await h.firing('x', t: 0);
        final y = await h.firing('y', t: 1);
        final (first, second) = await contend(
          (capture, park) => h.applyAll(
            [x],
            via: builder.build(),
            beforeCommit: parkBeforeCommit(capture, park),
          ),
          (enter) => h.applyAll([y], via: builder.build(), onStart: enter),
        );
        expect((await first).single.opened, 1);
        expect((await second).single.joined, 1);
        final id = (await h.incidentIds()).single;
        expect(await h.activeIn('x'), [id]);
        expect(await h.activeIn('y'), [id]);
        expect((await h.incident(id))['crossed_version'], isNotNull);
        expect(await h.ledger(id), [
          (1, 'opened'),
          (2, 'member_joined'),
          (3, 'threshold_crossed'),
        ]);
      });

      test('a_second_admitting_incident_is_rejected_by_the_store', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        final activity = await count('activity');
        await expectLater(
          h.session.db.transaction((tx) async {
            await h.session.db.unsafeExecute(
              '''INSERT INTO activity (occurred_at, entity_kind, entity_id,
entity_version, change_kind, actor_kind)
VALUES (now(), 'incident', @id, 99, 'opened', 'pipeline')''',
              parameters: QueryParameters.named({'id': id}),
              transaction: tx,
            );
            await h.session.db.unsafeExecute(
              '''INSERT INTO incidents (tenant, rule_id, group_digest, lock_key,
group_namespace, display_parts, status, admission_open, opened_seconds,
opened_nanos, snapshot_id, threshold_unit, threshold_count, host_selector,
max_open_seconds, reopen_seconds, version, created_at, updated_at)
SELECT tenant, rule_id, group_digest, lock_key, group_namespace,
display_parts, 'open', true, opened_seconds, opened_nanos, snapshot_id,
threshold_unit, threshold_count, host_selector, max_open_seconds,
reopen_seconds, 1, now(), now() FROM incidents WHERE id = @id''',
              parameters: QueryParameters.named({'id': id}),
              transaction: tx,
            );
          }),
          throwsA(
            isA<DatabaseQueryException>()
                .having((e) => e.code, 'code', '23505')
                .having(
                  (e) => '${e.constraintName} ${e.message}',
                  'constraint',
                  contains('incidents_admitting_idx'),
                ),
          ),
        );
        expect(await h.incidentIds(), [id]);
        expect(await count('activity'), activity);
      });

      test('a_second_active_membership_is_rejected_by_the_store', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        final before = await h.membership(id, 'x');
        await expectLater(
          h.session.db.transaction((tx) async {
            // A second incident of the group that does not admit, so only
            // the membership index can refuse the row below.
            final copy = await h.session.db.unsafeQuery(
              '''INSERT INTO incidents (tenant, rule_id, group_digest, lock_key,
group_namespace, display_parts, status, admission_open, admission_end,
opened_seconds, opened_nanos, snapshot_id, threshold_unit, threshold_count,
host_selector, max_open_seconds, reopen_seconds, version, created_at,
updated_at)
SELECT tenant, rule_id, group_digest, lock_key, group_namespace,
display_parts, 'open', false, 'cap', opened_seconds, opened_nanos, snapshot_id,
threshold_unit, threshold_count, host_selector, max_open_seconds,
reopen_seconds, 1, now(), now() FROM incidents WHERE id = @id
RETURNING id''',
              parameters: QueryParameters.named({'id': id}),
              transaction: tx,
            );
            await h.session.db.unsafeExecute(
              '''INSERT INTO incident_alerts (incident_id, alert_id, rule_id,
active, severity, host_key, first_joined_seconds, first_joined_nanos,
last_joined_seconds, last_joined_nanos, join_seq)
SELECT @copy, alert_id, rule_id, true, severity, host_key,
first_joined_seconds, first_joined_nanos, last_joined_seconds,
last_joined_nanos, join_seq + 1 FROM incident_alerts WHERE incident_id = @id''',
              parameters: QueryParameters.named({
                'id': id,
                'copy': copy.single[0],
              }),
              transaction: tx,
            );
          }),
          throwsA(
            isA<DatabaseQueryException>()
                .having((e) => e.code, 'code', '23505')
                .having(
                  (e) => '${e.constraintName} ${e.message}',
                  'constraint',
                  contains('incident_alerts_active_idx'),
                ),
          ),
        );
        expect(await h.incidentIds(), [id]);
        expect(await h.membership(id, 'x'), before);
        expect(await h.activeIn('x'), [id]);
      });

      group('cor2_a_join_races_a_close', () {
        test('the close locks first', () async {
          await h.fire('x', t: 0);
          final a = (await h.incidentIds()).single;
          final y = await h.firing('y', t: 1);
          final (close, join) = await contend(
            (capture, park) => h.close(
              a,
              via: builder.build(),
              afterLock: (s, tx) async {
                await capture(s, tx);
                await park();
              },
            ),
            (enter) => h.applyAll([y], via: builder.build(), onStart: enter),
          );
          expect(await close, OperatorOutcome.applied);
          expect((await join).single.opened, 1);
          final [_, b] = await h.incidentIds();
          expect(await h.activeIn('y'), [b]);
          expect(await h.links(), [(a, b, 'closed')]);
          expect(await h.status(a), 'closed');
        });

        test('the join locks first', () async {
          await h.fire('x', t: 0);
          final a = (await h.incidentIds()).single;
          final seen = (await h.incident(a))['version'] as int;
          final y = await h.firing('y', t: 1);
          final (join, close) = await contend(
            (capture, park) => h.applyAll(
              [y],
              via: builder.build(),
              beforeCommit: parkBeforeCommit(capture, park),
            ),
            (enter) => h.close(
              a,
              version: seen,
              via: builder.build(),
              onStart: enter,
            ),
          );
          expect((await join).single.joined, 1);
          await expectLater(close, _refused('stale_version'));
          // The refusal reads the incident row and writes nothing.
          expect(h.operation!.last, 1);
          expect(await h.status(a), 'open');
          expect(await h.close(a), OperatorOutcome.applied);
          expect(await h.status(a), 'closed');
          expect(await h.activeIn('y'), [a]);
          expect(await h.incidentIds(), [a]);
        });
      });

      test('two_multi_alert_transactions_in_opposite_group_order', () async {
        const g1 = {'grp': 'g1'};
        const g2 = {'grp': 'g2'};
        await h.fire('seed-2', t: 0, labels: g2);
        await h.fire('seed-1', t: 1, labels: g1);
        final [i10, i20] = await h.incidentIds();
        final forward = [
          await h.firing('a1', t: 2, labels: g1),
          await h.firing('a2', t: 3, labels: g2),
        ];
        final backward = [
          await h.firing('b2', t: 4, labels: g2),
          await h.firing('b1', t: 5, labels: g1),
        ];
        final keys = [
          for (final id in [i10, i20])
            (await h.incident(id))['lock_key'] as int,
        ]..sort();
        // Park when the first bucket is held, regardless of discovery paging.
        final holder = builder.build();
        late Transaction holderTx;
        Map<String, Object?>? free;
        final (first, second) = await contend(
          (capture, park) => h.applyAll(
            forward,
            via: holder,
            onStart: (s, tx) async {
              holderTx = tx;
              await capture(s, tx);
            },
            beforeQuery: () async {
              if (free != null) return;
              final locks = await holder.db.unsafeQuery(
                '''SELECT count(*) FROM pg_locks WHERE pid=pg_backend_pid()
                AND locktype='advisory' AND classid=1129271890 AND granted AND objsubid=2''',
                transaction: holderTx,
              );
              if (locks.single[0] == 1) await park();
            },
          ),
          (enter) => h.applyAll(backward, via: builder.build(), onStart: enter),
          whileBlocked: () async {
            final probe = builder.build();
            free = await probe.db.transaction(
              (tx) async => (await probe.db.unsafeQuery(
                '''SELECT pg_try_advisory_xact_lock(1129271890,@low::int) AS low,
pg_try_advisory_xact_lock(1129271890,@high::int) AS high''',
                parameters: QueryParameters.named({
                  'low': (keys.first >> 54) + 512,
                  'high': (keys.last >> 54) + 512,
                }),
                transaction: tx,
              )).single.toColumnMap(),
            );
          },
        );
        // The holder took the lower key first and the higher one is free.
        expect(free, {'low': false, 'high': true});
        expect([for (final r in await first) r.joined], [1, 1]);
        expect([for (final r in await second) r.joined], [1, 1]);
        expect(await h.activeIn('a1'), [i20]);
        expect(await h.activeIn('b1'), [i20]);
        expect(await h.activeIn('a2'), [i10]);
        expect(await h.activeIn('b2'), [i10]);
      });

      test('a_batch_locks_the_lower_incident_row_first', () async {
        const g1 = {'grp': 'g1'};
        const g2 = {'grp': 'g2'};
        await h.fire('seed-2', t: 0, labels: g2);
        await h.fire('seed-1', t: 1, labels: g1);
        final [low, high] = await h.incidentIds();
        // The batch meets the higher ID first, so only the sorted lock order
        // takes the lower row before it waits on the higher one.
        final batch = [
          await h.firing('a1', t: 2, labels: g1),
          await h.firing('a2', t: 3, labels: g2),
        ];
        Future<void> lockRow(
          Session s,
          Transaction tx,
          int id,
        ) => s.db.unsafeQuery(
          'SELECT id FROM incidents WHERE id = @id FOR NO KEY UPDATE NOWAIT',
          parameters: QueryParameters.named({'id': id}),
          transaction: tx,
        );
        final keys = [
          for (final id in [low, high])
            (await h.incident(id))['lock_key'] as int,
        ];
        var lowHeld = false;
        List<bool>? groupsFree;
        final (holder, writer) = await contend(
          (capture, park) {
            final s = builder.build();
            return s.db.transaction((tx) async {
              await capture(s, tx);
              await lockRow(s, tx, high);
              await park();
            });
          },
          (enter) => h.applyAll(batch, via: builder.build(), onStart: enter),
          statement: 'FOR NO KEY UPDATE',
          advisory: false,
          whileBlocked: () async {
            final probe = builder.build();
            try {
              await probe.db.transaction(
                (tx) => lockRow(probe, tx, low),
              );
            } on DatabaseQueryException catch (e) {
              lowHeld = e.code == '55P03';
            }
            groupsFree = await groupLocksFree(keys);
          },
        );
        await holder;
        // Both group locks were held before the first incident row lock.
        expect(groupsFree, [false, false]);
        expect([for (final r in await writer) r.joined], [1, 1]);
        expect(lowHeld, isTrue);
        expect(await h.activeIn('a1'), [high]);
        expect(await h.activeIn('a2'), [low]);
      });

      test('no_incident_row_is_locked_while_a_group_lock_waits', () async {
        const g1 = {'grp': 'g1'};
        const g2 = {'grp': 'g2'};
        await h.fire('seed-2', t: 0, labels: g2);
        await h.fire('seed-1', t: 1, labels: g1);
        final ids = await h.incidentIds();
        final batch = [
          await h.firing('a1', t: 2, labels: g1),
          await h.firing('a2', t: 3, labels: g2),
        ];
        final keys = [
          for (final id in ids) (await h.incident(id))['lock_key'] as int,
        ]..sort();
        List<bool>? rowsFree;
        List<bool>? groupsFree;
        // The holder takes the last group lock the writer needs, so the
        // writer waits on it with every earlier group lock held.
        final (holder, writer) = await contend(
          (capture, park) {
            final s = builder.build();
            return s.db.transaction((tx) async {
              await capture(s, tx);
              await s.db.unsafeQuery(
                'SELECT pg_advisory_xact_lock(1129271890,@key::int)',
                parameters: QueryParameters.named({
                  'key': (keys.last >> 54) + 512,
                }),
                transaction: tx,
              );
              await park();
            });
          },
          (enter) => h.applyAll(batch, via: builder.build(), onStart: enter),
          whileBlocked: () async {
            rowsFree = [];
            for (final id in ids) {
              final probe = builder.build();
              try {
                await probe.db.transaction(
                  (tx) => probe.db.unsafeQuery(
                    'SELECT id FROM incidents WHERE id = @id '
                    'FOR NO KEY UPDATE NOWAIT',
                    parameters: QueryParameters.named({'id': id}),
                    transaction: tx,
                  ),
                );
                rowsFree!.add(true);
              } on DatabaseQueryException catch (e) {
                if (e.code != '55P03') rethrow;
                rowsFree!.add(false);
              }
            }
            groupsFree = await groupLocksFree([keys.first]);
          },
        );
        await holder;
        // The writer held the first group lock and no incident row.
        expect(groupsFree, [false]);
        expect(rowsFree, [true, true]);
        expect([for (final r in await writer) r.joined], [1, 1]);
      });

      test('a_recovery_batch_locks_the_lower_incident_row_first', () async {
        await h.fire('seed-2', t: 0, labels: const {'grp': 'g2'});
        await h.fire('seed-1', t: 1, labels: const {'grp': 'g1'});
        final [low, high] = await h.incidentIds();
        // Clears carry no candidates: prepare finds both rows only through
        // the alerts' memberships, and meets the higher ID first.
        final batch = [
          await h.clearing('seed-1', t: 2),
          await h.clearing('seed-2', t: 3),
        ];
        Future<void> lockRow(
          Session s,
          Transaction tx,
          int id,
        ) => s.db.unsafeQuery(
          'SELECT id FROM incidents WHERE id = @id FOR NO KEY UPDATE NOWAIT',
          parameters: QueryParameters.named({'id': id}),
          transaction: tx,
        );
        final keys = [
          for (final id in [low, high])
            (await h.incident(id))['lock_key'] as int,
        ];
        var lowHeld = false;
        List<bool>? groupsFree;
        final (holder, writer) = await contend(
          (capture, park) {
            final s = builder.build();
            return s.db.transaction((tx) async {
              await capture(s, tx);
              await lockRow(s, tx, high);
              await park();
            });
          },
          (enter) => h.applyAll(batch, via: builder.build(), onStart: enter),
          statement: 'FOR NO KEY UPDATE',
          advisory: false,
          whileBlocked: () async {
            final probe = builder.build();
            try {
              await probe.db.transaction(
                (tx) => lockRow(probe, tx, low),
              );
            } on DatabaseQueryException catch (e) {
              lowHeld = e.code == '55P03';
            }
            groupsFree = await groupLocksFree(keys);
          },
        );
        await holder;
        // Both group locks were held before the first incident row lock.
        expect(groupsFree, [false, false]);
        await writer;
        expect(lowHeld, isTrue);
        expect(await h.activeIn('seed-1'), isEmpty);
        expect(await h.activeIn('seed-2'), isEmpty);
      });

      test('apply_takes_only_the_changes_prepare_planned', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        final before = await h.incident(id);
        final activity = await count('activity');
        final y = await h.firing('y', t: 1);
        final z = await h.firing('z', t: 2);
        final counter = StatementCounter();
        final refusedStatements = <int?>[];
        Future<void> run(
          Future<void> Function(IncidentWriter writer, SqlTx tx) body,
        ) => h.session.db.transaction(($tx) async {
          final tx = ServerpodSqlTx(h.session, $tx, timeoutInSeconds: 5);
          final writer = IncidentWriter(h.session, beforeQuery: counter.hook);
          await writer.lockGroups(
            tx,
            await writer.groupsFor(tx, [
              GroupDiscovery.of(y),
              GroupDiscovery.of(z),
            ]),
          );
          try {
            await body(writer, tx);
          } finally {
            refusedStatements.add(counter.last);
          }
        });
        // Each refused call runs no statement.
        Future<void> refusedApply(
          IncidentWriter writer,
          SqlTx tx,
          AlertChange change,
        ) => counter.during(() => writer.apply(tx, change, now: h.now));

        await expectLater(
          run((writer, tx) => refusedApply(writer, tx, y)),
          _refused('not_prepared'),
        );
        await expectLater(
          run((writer, tx) async {
            await writer.prepare(tx, [y]);
            await refusedApply(writer, tx, z);
          }),
          _refused('not_prepared'),
        );
        await expectLater(
          run((writer, tx) async {
            await writer.prepare(tx, [y]);
            await counter.during(() => writer.prepare(tx, [z]));
          }),
          throwsStateError,
        );
        expect(refusedStatements, [0, 0, 0]);
        expect(await h.incident(id), before);
        expect(await count('activity'), activity);
        expect(await h.activeIn('y'), isEmpty);
        expect(await h.activeIn('z'), isEmpty);
      });

      test(
        're_fires_into_each_other_s_groups_link_closed_incidents_without_deadlock',
        () async {
          const g1 = {'grp': 'g1'};
          const g2 = {'grp': 'g2'};
          await h.fire('x', t: 0, labels: g1);
          final a = (await h.incidentIds()).last;
          await h.close(a);
          await h.fire('y', t: 1, labels: g2);
          final b = (await h.incidentIds()).last;
          await h.close(b);
          await h.clear('x', t: 2);
          await h.clear('y', t: 3);
          final xInG2 = await h.firing('x', t: 4, labels: g2);
          final yInG1 = await h.firing('y', t: 5, labels: g1);
          final (first, second) = await contend(
            (capture, park) => h.applyAll(
              [xInG2],
              via: builder.build(),
              beforeCommit: parkBeforeCommit(capture, park),
            ),
            (enter) =>
                h.applyAll([yInG1], via: builder.build(), onStart: enter),
          );
          expect((await first).single.opened, 1);
          expect((await second).single.opened, 1);
          final [_, _, xLanding, yLanding] = await h.incidentIds();
          expect(await h.activeIn('x'), [xLanding]);
          expect(await h.activeIn('y'), [yLanding]);
          expect(
            await h.links(),
            containsAll([
              (a, xLanding, 'closed'),
              (b, yLanding, 'closed'),
            ]),
          );
        },
      );

      test('a_link_insert_does_not_wait_for_an_incident_row_lock', () async {
        await h.fire('x', t: 0);
        await h.fire('y', t: 1, labels: {'grp': 'g2'});
        final [a, b] = await h.incidentIds();
        final repeat = await h.firing('x', t: 2);
        final gate = ContentionGate();
        final parked = Completer<void>();
        final holder = gate.run(
          () => h.applyAll(
            [repeat],
            via: builder.build(),
            beforeCommit: (s, tx) async {
              parked.complete();
              await gate.future;
            },
          ),
        );
        try {
          await Future.any([
            parked.future,
            holder.then<void>((_) => throw StateError('holder did not park')),
          ]);
          // A wait would end in a lock timeout, not a pass.
          final linker = builder.build();
          await linker.db.transaction((tx) async {
            await linker.db.unsafeSimpleExecute(
              "SET LOCAL lock_timeout = '2s'",
              transaction: tx,
            );
            await linker.db.unsafeExecute(
              '''INSERT INTO incident_links (predecessor_id, successor_id, reason,
created_at) VALUES (@a, @b, 'resolved', now())''',
              parameters: QueryParameters.named({'a': a, 'b': b}),
              transaction: tx,
            );
          });
        } finally {
          await gate.join();
        }
        await holder;
        expect(await h.links(), [(a, b, 'resolved')]);
      });

      test('a_batch_opens_an_incident_and_then_joins_it', () async {
        h.publish([incidentRule('r', count: 3)]);
        final results = await h.applyAll([
          await h.firing('x', t: 0),
          await h.firing('y', t: 1),
        ]);
        expect(results.first.opened, 1);
        expect(results.last.joined, 1);
        final id = (await h.incidentIds()).single;
        expect(await h.activeIn('x'), [id]);
        expect(await h.activeIn('y'), [id]);
        expect(await h.ledger(id), [(1, 'opened'), (2, 'member_joined')]);
      });

      test('a_batch_fires_and_then_clears_the_same_alert', () async {
        h.publish([incidentRule('r', count: 3)]);
        final results = await h.applyAll([
          await h.firing('x', t: 0),
          await h.clearing('x', t: 1),
        ]);
        expect(results.first.opened, 1);
        expect(results.last.resolved, 1);
        final id = (await h.incidentIds()).single;
        expect(await h.activeIn('x'), isEmpty);
        expect((await h.membership(id, 'x'))!['active'], isFalse);
        expect(await h.status(id), 'resolved');
        expect(await h.ledger(id), [(1, 'opened'), (2, 'resolved')]);
      });

      test('a_membership_that_moved_after_discovery_forces_a_retry', () async {
        const g = {'grp': 'g'};
        const hGroup = {'grp': 'h'};
        await h.fire('w', t: 0, labels: hGroup);
        final incidentH = (await h.incidentIds()).single;
        final x = await h.firing('x', t: 3, labels: g);
        final gate = Completer<void>();
        final locked = Completer<void>();
        final other = builder.build();
        final counter = StatementCounter();
        final stale = other.db.transaction(($tx) async {
          final tx = ServerpodSqlTx(other, $tx, timeoutInSeconds: 5);
          final writer = IncidentWriter(other, beforeQuery: counter.hook);
          await writer.lockGroups(
            tx,
            await writer.groupsFor(tx, [GroupDiscovery.of(x)]),
          );
          locked.complete();
          await gate.future;
          await counter.during(() => writer.prepare(tx, [x]));
          throw StateError('prepare accepted a stale lock plan');
        });
        await Future.any([
          locked.future,
          stale.then<void>((_) => throw StateError('the writer did not park')),
        ]);
        await h.fire('x', t: 1, labels: hGroup);
        await h.clear('x', t: 2);
        expect(await h.activeIn('x'), isEmpty);
        // H's row stays locked elsewhere until prepare returns: a prepare that
        // locked a row before rejecting its plan would wait here and time out.
        final rowHeld = Completer<void>();
        final blocker = builder.build();
        final holding = blocker.db.transaction((tx) async {
          await blocker.db.unsafeQuery(
            'SELECT id FROM incidents WHERE id = @id FOR NO KEY UPDATE',
            parameters: QueryParameters.named({'id': incidentH}),
            transaction: tx,
          );
          rowHeld.complete();
          await stale.then((_) {}, onError: (Object _) {});
        });
        await Future.any([
          rowHeld.future,
          holding.then<void>((_) => throw StateError('the row was not held')),
        ]);
        gate.complete();
        await expectLater(stale, _refused('lock_set_stale'));
        // Only active and latest membership reads, before any destination lock.
        expect(counter.last, 2);
        await holding;
        expect(await h.activeIn('x'), isEmpty);
        final retry = await h.apply(x);
        expect(retry.rejoined, 1);
        expect(await h.activeIn('x'), [incidentH]);
        expect((await h.incidentIds()), [incidentH]);
      });

      test(
        'an_active_membership_outside_the_lock_set_forces_a_retry',
        () async {
          const g = {'grp': 'g'};
          await h.fire('w', t: 0, labels: g);
          final incidentW = (await h.incidentIds()).single;
          final x = await h.firing('x', t: 3, labels: g);
          expect(x.candidates.map((c) => c.rule.id), ['r']);
          final gate = Completer<void>();
          final locked = Completer<void>();
          final other = builder.build();
          final counter = StatementCounter();
          final stale = other.db.transaction(($tx) async {
            final tx = ServerpodSqlTx(other, $tx, timeoutInSeconds: 5);
            final writer = IncidentWriter(other, beforeQuery: counter.hook);
            await writer.lockGroups(
              tx,
              await writer.groupsFor(tx, [GroupDiscovery.of(x)]),
            );
            locked.complete();
            await gate.future;
            await counter.during(() => writer.prepare(tx, [x]));
            throw StateError('prepare accepted a stale lock plan');
          });
          await Future.any([
            locked.future,
            stale.then<void>(
              (_) => throw StateError('the writer did not park'),
            ),
          ]);
          // After discovery, x becomes an active member under rule s, whose
          // group the parked writer never locked.
          h.publish([
            incidentRule('r'),
            incidentRule('s', keys: ['alt']),
          ]);
          await h.fire('x', t: 1, labels: {'alt': 'a'});
          final incidentS = (await h.incidentsOf('s')).single;
          expect(await h.activeIn('x'), [incidentS]);
          // W's row stays locked elsewhere until prepare returns: a prepare
          // that locked a row before rejecting its plan would wait here.
          final rowHeld = Completer<void>();
          final blocker = builder.build();
          final holding = blocker.db.transaction((tx) async {
            await blocker.db.unsafeQuery(
              'SELECT id FROM incidents WHERE id = @id FOR NO KEY UPDATE',
              parameters: QueryParameters.named({'id': incidentW}),
              transaction: tx,
            );
            rowHeld.complete();
            await stale.then((_) {}, onError: (Object _) {});
          });
          await Future.any([
            rowHeld.future,
            holding.then<void>(
              (_) => throw StateError('the row was not held'),
            ),
          ]);
          gate.complete();
          await expectLater(stale, _refused('lock_set_stale'));
          // prepare ran only x's membership lookup: no candidate lookup and
          // no row lock.
          expect(counter.last, 1);
          await holding;
          expect(await h.activeIn('x'), [incidentS]);
          expect((await h.incident(incidentW))['version'], 1);
        },
      );

      test('a_failed_lock_set_leaves_the_writer_refusing_writes', () async {
        await h.fire('x', t: 0);
        await h.fire('y', t: 1, labels: const {'grp': 'g2'});
        final ids = await h.incidentIds();
        final before = [for (final id in ids) await h.incident(id)];
        final activity = await count('activity');
        final z = await h.firing('z', t: 2);
        var locks = 0;
        var armed = false;
        final counter = StatementCounter();
        await h.session.db.transaction(($tx) async {
          final tx = ServerpodSqlTx(h.session, $tx, timeoutInSeconds: 5);
          final writer = IncidentWriter(
            h.session,
            beforeQuery: () async {
              await counter.hook();
              if (armed && ++locks == 2) throw StateError('deadline');
            },
          );
          final groups = {
            for (final id in ids) await writer.groupOf(tx, id),
          };
          armed = true;
          await expectLater(writer.lockGroups(tx, groups), throwsStateError);
          armed = false;
          // Each refusal comes before its call's first statement.
          await expectLater(
            counter.during(() => writer.apply(tx, z, now: h.now)),
            _refused('group_not_locked'),
          );
          expect(counter.last, 0);
          await expectLater(
            counter.during(
              () => writer.close(
                tx,
                ids.first,
                expectedVersion: before.first['version'] as int,
                actor: const OperatorActor('operator-a'),
                now: h.now,
              ),
            ),
            _refused('group_not_locked'),
          );
          expect(counter.last, 0);
          await expectLater(
            counter.during(() => writer.lockGroups(tx, groups)),
            throwsStateError,
          );
          expect(counter.last, 0);
        });
        expect([for (final id in ids) await h.incident(id)], before);
        expect(await count('activity'), activity);
        expect(await h.activeIn('z'), isEmpty);
      });

      test(
        'a_first_seen_alert_locks_its_groups_before_its_row_exists',
        () async {
          h.publish([incidentRule('r')]);
          final event = h.event('x', at: at(0));
          final candidates = await h.candidates(event);
          expect(await h.rows('SELECT id FROM alerts'), isEmpty);
          final other = builder.build();
          Future<int> visible(String table) async =>
              (await other.db.unsafeQuery(
                    'SELECT count(*) FROM $table',
                  )).single[0]
                  as int;
          final result = await h.session.db.transaction(($tx) async {
            final tx = ServerpodSqlTx(h.session, $tx, timeoutInSeconds: 5);
            final writer = IncidentWriter(h.session, beforeQuery: () async {});
            final groups = await writer.groupsFor(tx, [
              GroupDiscovery(tenant: event.tenant, candidates: candidates),
            ]);
            expect(groups, hasLength(1));
            await writer.lockGroups(tx, groups);
            final x = await h.firing('x', t: 0, transaction: $tx);
            await writer.prepare(tx, [x]);
            final applied = await writer.apply(tx, x, now: h.now);
            for (final table in ['alerts', 'incidents', 'incident_alerts']) {
              expect(await visible(table), 0, reason: table);
            }
            return applied;
          });
          expect(result.opened, 1);
          expect(await h.activeIn('x'), await h.incidentIds());
        },
      );

      test('a_write_through_another_transaction_is_refused', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        final before = await h.incident(id);
        final activity = await count('activity');
        final y = await h.firing('y', t: 1);
        final counter = StatementCounter();
        final writer = IncidentWriter(h.session, beforeQuery: counter.hook);
        // Each refusal comes before its call's first statement, both while
        // the writer's transaction is open and after it commits.
        final group = await h.session.db.transaction(($a) async {
          final a = ServerpodSqlTx(h.session, $a, timeoutInSeconds: 5);
          final group = await writer.groupOf(a, id);
          await writer.lockGroups(a, {group});
          final other = builder.build();
          await expectLater(
            other.db.transaction(
              (b) => counter.during(
                () => writer.apply(
                  ServerpodSqlTx(other, b, timeoutInSeconds: 5),
                  y,
                  now: h.now,
                ),
              ),
            ),
            _refused('wrong_transaction'),
          );
          expect(counter.last, 0);
          return group;
        });
        expect(group.lockKey, before['lock_key']);
        for (final write in <Future<Object?> Function(SqlTx)>[
          (b) => writer.prepare(b, [y]),
          (b) => writer.apply(b, y, now: h.now),
          (b) => writer.close(
            b,
            id,
            expectedVersion: before['version'] as int,
            actor: const OperatorActor('operator-a'),
            now: h.now,
          ),
        ]) {
          await expectLater(
            h.session.db.transaction(
              (b) => counter.during(
                () => write(ServerpodSqlTx(h.session, b, timeoutInSeconds: 5)),
              ),
            ),
            _refused('wrong_transaction'),
          );
          expect(counter.last, 0);
        }
        expect(await h.incident(id), before);
        expect(await count('activity'), activity);
        expect(await h.activeIn('y'), isEmpty);
      });

      test(
        'operator_calls_cannot_share_a_transaction_with_other_actions',
        () async {
          await h.fire('x', t: 0);
          await h.fire('y', t: 1, labels: const {'grp': 'g2'});
          final [low, high] = await h.incidentIds();
          final versions = [
            for (final id in [low, high]) (await h.incident(id))['version'],
          ];
          final activity = await count('activity');
          final z = await h.firing('z', t: 2);
          Future<OperatorOutcome> act(
            IncidentWriter writer,
            SqlTx tx,
            int id,
          ) => writer.acknowledge(
            tx,
            id,
            expectedVersion: versions[id == low ? 0 : 1] as int,
            actor: const OperatorActor('operator-a'),
            now: h.now,
          );
          final counter = StatementCounter();
          Future<void> run(
            Future<void> Function(IncidentWriter writer, SqlTx tx) body,
          ) => h.session.db.transaction(($tx) async {
            final tx = ServerpodSqlTx(h.session, $tx, timeoutInSeconds: 5);
            final writer = IncidentWriter(h.session, beforeQuery: counter.hook);
            await writer.lockGroups(tx, {
              await writer.groupOf(tx, low),
              await writer.groupOf(tx, high),
            });
            await body(writer, tx);
          });
          // Each refused call fails before its first statement.
          await expectLater(
            run((writer, tx) async {
              await act(writer, tx, high);
              await counter.during(() => act(writer, tx, low));
            }),
            _refused('operator_scope'),
          );
          expect(counter.last, 0);
          await expectLater(
            run((writer, tx) async {
              await writer.prepare(tx, [z]);
              await counter.during(() => act(writer, tx, low));
            }),
            _refused('operator_scope'),
          );
          expect(counter.last, 0);
          await expectLater(
            run((writer, tx) async {
              await act(writer, tx, low);
              await counter.during(() => writer.prepare(tx, [z]));
            }),
            _refused('operator_scope'),
          );
          expect(counter.last, 0);
          await expectLater(
            run((writer, tx) async {
              await act(writer, tx, low);
              await counter.during(() => writer.apply(tx, z, now: h.now));
            }),
            _refused('operator_scope'),
          );
          expect(counter.last, 0);
          expect([
            for (final id in [low, high]) (await h.incident(id))['version'],
          ], versions);
          expect(await count('activity'), activity);
          expect(await h.activeIn('z'), isEmpty);
        },
      );

      test('inputs_changed_after_prepare_apply_as_planned', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        final fired = await h.firing('y', t: 1);
        final candidates = [...fired.candidates];
        final y = AlertFired(
          fired.alertId,
          fired.event,
          fired.rawId,
          candidates: candidates,
        );
        final z = await h.firing('z', t: 2);
        final counter = StatementCounter();
        final result = await h.session.db.transaction(($tx) async {
          final tx = ServerpodSqlTx(h.session, $tx, timeoutInSeconds: 5);
          final writer = IncidentWriter(h.session, beforeQuery: counter.hook);
          await writer.lockGroups(
            tx,
            await writer.groupsFor(tx, [
              GroupDiscovery.of(y),
              GroupDiscovery.of(z),
            ]),
          );
          final batch = <AlertChange>[y];
          final preparing = writer.prepare(tx, batch);
          batch[0] = z;
          await preparing;
          candidates.clear();
          await expectLater(
            counter.during(() => writer.apply(tx, z, now: h.now)),
            _refused('not_prepared'),
          );
          // The refusal comes before the apply's first statement.
          expect(counter.last, 0);
          return writer.apply(tx, y, now: h.now);
        });
        expect(result.joined, 1);
        expect(await h.activeIn('y'), [id]);
        expect(await h.activeIn('z'), isEmpty);
      });

      test('a_change_without_the_group_lock_fails', () async {
        final (a, b) = await collision();
        final x = await h.firing('x', t: 0, labels: {'grp': a});
        final y = await h.firing('y', t: 0, labels: {'grp': b});
        final counter = StatementCounter();
        await expectLater(
          h.session.db.transaction(($tx) async {
            final tx = ServerpodSqlTx(h.session, $tx, timeoutInSeconds: 5);
            final writer = IncidentWriter(h.session, beforeQuery: counter.hook);
            final groups = await writer.groupsFor(tx, [GroupDiscovery.of(y)]);
            await writer.lockGroups(tx, groups);
            await counter.during(() => writer.prepare(tx, [x]));
          }),
          _refused('group_not_locked'),
        );
        // The active and latest reads precede candidate validation.
        expect(counter.last, 2);
        await expectLater(
          h.session.db.transaction(($tx) async {
            final tx = ServerpodSqlTx(h.session, $tx, timeoutInSeconds: 5);
            final writer = IncidentWriter(h.session, beforeQuery: counter.hook);
            await counter.during(() => writer.apply(tx, x, now: h.now));
          }),
          _refused('group_not_locked'),
        );
        // Without lockGroups the refusal comes before any statement.
        expect(counter.last, 0);
        expect(await h.incidentIds(), isEmpty);
        expect(await count('incident_alerts'), 0);
        expect(await count('activity'), 0);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: false,
    configOverride: cluster.override,
    testGroupTagsOverride: ['db'],
  );
}
