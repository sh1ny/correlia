@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart' show Transaction;
import 'package:test/test.dart';

import '../support/incident_fixture.dart';
import '../support/incident_operator_pipeline.dart';
import '../support/incident_pipeline.dart';
import '../support/postgres_lock_witness.dart' show ContentionGate;

const _hang = Duration(minutes: 2);

Future<(OperatorPipeline, int, int, int)> _fixture() async {
  final f = await OperatorPipeline.open();
  await f.p.publish([incidentRule('r')]);
  await f.commit([
    problem('a', 1),
    problem('b', 1),
    problem('c', 1, labels: {'grp': 'two'}),
  ], 1);
  final a = await f.alertId('a');
  final c = await f.alertId('c');
  final source = (await _active(f, a)).single.$2;
  final target = (await _active(f, c)).single.$2;
  return (f, source, target, a);
}

Future<Map<String, Object?>> _move(
  OperatorPipeline f,
  String kind,
  int source,
  int target,
  int a,
) async => {
  ...await f.request(source, 1),
  if (kind == 'merge') ...{
    'targetIncidentId': '$target',
    'targetExpectedVersion': '${await f.version(target)}',
  } else
    'alertId': '$a',
};

Future<void> _park(OperatorPipeline f, Transaction tx) =>
    f.session.db.unsafeSimpleExecute(
      'SET LOCAL idle_in_transaction_session_timeout=0',
      transaction: tx,
    );

Future<int> _pid(OperatorPipeline f, Transaction tx) async =>
    (await f.session.db.unsafeQuery(
          'SELECT pg_backend_pid()',
          transaction: tx,
        )).single[0]
        as int;

Future<Set<(String, int)>> _active(OperatorPipeline f, int alert) async => {
  for (final row in await f.p.rows(
    'SELECT rule_id,incident_id FROM incident_alerts WHERE alert_id=$alert AND active',
  ))
    (row['rule_id'] as String, row['incident_id'] as int),
};

Future<void> _effects(OperatorPipeline f, Set<String> kinds) async {
  expect(
    (await f.ledger()).map((r) => r['change_kind']),
    unorderedEquals(kinds),
  );
  expect(await f.p.scalar('SELECT count(*) FROM outbox'), 0);
}

void main() {
  test(
    'COR-9 an automatic join commits between an operator\'s check and alert lock',
    () async {
      for (final kind in ['merge', 'split']) {
        final (f, source, target, a) = await _fixture();
        final incident = (await f.p.incidents()).firstWhere(
          (i) => i['id'] == source,
        );
        final digest = incident['group_digest'] as String;
        final key = incident['lock_key'] as int;
        final sameBucketRule = Iterable.generate(65536, (n) => 'other-$n')
            .firstWhere((rule) {
              final other = GroupAddress('default', rule, digest).lockKey;
              return other != key && other >> 54 == key >> 54;
            });
        await f.p.publish([incidentRule('r'), incidentRule(sameBucketRule)]);
        final discovered = Completer<void>();
        final gate = ContentionGate();
        var attempts = 0;
        f.runtime.incidentPhaseForTest = (phase, tx) async {
          if (phase != IncidentOperatorPhase.discovered || ++attempts != 1) {
            return;
          }
          await _park(f, tx);
          discovered.complete();
          await gate.future;
        };
        final args = await _move(f, kind, source, target, a);
        final move = gate.run(() => f.action(kind, args));
        await discovered.future.timeout(_hang);
        await f.commit([problem('a', 2)], 2);
        final other = (await _active(
          f,
          a,
        )).singleWhere((m) => m.$1 == sameBucketRule);
        final joined = (await f.p.incidents()).firstWhere(
          (i) => i['id'] == other.$2,
        );
        expect((joined['lock_key'] as int) >> 54, key >> 54);
        expect(joined['lock_key'], isNot(key));
        await gate.join();
        final result = await move;
        final destination = int.parse(result.relatedIncidentId!);
        expect(attempts, 2);
        expect(await _active(f, a), {('r', destination), other});
        await _effects(
          f,
          kind == 'merge'
              ? {'merged_out', 'merged_in'}
              : {'split_out', 'split_opened'},
        );
      }
    },
  );

  test(
    'COR-9 an automatic join waits behind the operator\'s held group',
    () async {
      for (final kind in ['merge', 'split']) {
        final (f, source, target, a) = await _fixture();
        await f.p.publish([incidentRule('r'), incidentRule('other')]);
        final holder = Completer<int>(), waiter = Completer<int>();
        final gate = ContentionGate();
        f.runtime.incidentPhaseForTest = (phase, tx) async {
          if (phase != IncidentOperatorPhase.groupLocked ||
              holder.isCompleted) {
            return;
          }
          await _park(f, tx);
          holder.complete(await _pid(f, tx));
          await gate.future;
        };
        final args = await _move(f, kind, source, target, a);
        final move = gate.run(() => f.action(kind, args));
        final holding = await holder.future.timeout(_hang);
        final worker = PipelineRepository(
          f.session,
          clock: f.p.clock,
          elapsedForTest: () => Duration.zero,
          retryDelay: (_) => Duration.zero,
          groupLockHangGuardForTest: _hang,
          afterDiscoveryForTest: (tx) async {
            if (!waiter.isCompleted) waiter.complete(await _pid(f, tx));
          },
        );
        await f.instant(2);
        await f.p.seed([problem('a', 2)], at: 2, owner: worker);
        final join = gate.run(worker.processOne);
        await f
            .waitForLock(
              holder: holding,
              waiter: await waiter.future.timeout(_hang),
              statement: 'correlia_lock_groups',
              operation: join,
            )
            .timeout(_hang);
        await gate.join();
        final destination = int.parse((await move).relatedIncidentId!);
        expect(await join, isTrue);
        if (kind == 'merge') {
          expect(worker.counters.retryReasons['lock_set_stale'], 1);
          expect(await worker.processOne(), isTrue);
        }
        expect(
          await f.p.scalar(
            "SELECT count(*) FROM raw_inbox WHERE status!='done'",
          ),
          0,
        );
        final active = await _active(f, a);
        expect(active, contains(('r', destination)));
        expect(active.where((m) => m.$1 == 'other'), hasLength(1));
        expect(active, hasLength(2));
        await _effects(
          f,
          kind == 'merge'
              ? {'merged_out', 'merged_in'}
              : {'split_out', 'split_opened'},
        );
      }
    },
  );

  test('COR-9 a recovery discovers its alert before a move', () async {
    for (final kind in ['merge', 'split']) {
      final (f, source, target, a) = await _fixture();
      await f.p.publish([incidentRule('r'), incidentRule('other')]);
      await f.commit([problem('a', 2)], 2);
      final discovered = Completer<void>();
      final gate = ContentionGate();
      final worker = PipelineRepository(
        f.session,
        clock: f.p.clock,
        elapsedForTest: () => Duration.zero,
        retryDelay: (_) => Duration.zero,
        afterDiscoveryForTest: (tx) async {
          if (discovered.isCompleted) return;
          discovered.complete();
          await gate.future;
        },
      );
      await f.instant(3);
      await f.p.seed([problem('a', 3, clear: true)], at: 3, owner: worker);
      final recovery = gate.run(worker.processOne);
      await discovered.future.timeout(_hang);
      await f.action(kind, await _move(f, kind, source, target, a));
      await gate.join();
      expect(await recovery, isTrue);
      if (kind == 'merge') {
        expect(worker.counters.retryReasons['lock_set_stale'], 1);
        expect(await worker.processOne(), isTrue);
      }
      expect(await _active(f, a), isEmpty);
      expect(
        await f.p.scalar("SELECT count(*) FROM raw_inbox WHERE status!='done'"),
        0,
      );
      expect(
        await f.p.scalar(
          "SELECT count(*) FROM activity WHERE actor_kind='pipeline' AND entity_kind='incident' AND change_kind IN ('resolved','member_left')",
        ),
        2,
      );
      await _effects(
        f,
        kind == 'merge'
            ? {'merged_out', 'merged_in'}
            : {'split_out', 'split_opened'},
      );
    }
  });

  test('A same-group join races a close through the API', () async {
    for (final closeWins in [false, true]) {
      final (f, source, _, a) = await _fixture();
      final holder = Completer<int>();
      final gate = ContentionGate();
      f.runtime.incidentPhaseForTest = (phase, tx) async {
        if (phase !=
                (closeWins
                    ? IncidentOperatorPhase.groupLocked
                    : IncidentOperatorPhase.discovered) ||
            holder.isCompleted) {
          return;
        }
        await _park(f, tx);
        holder.complete(await _pid(f, tx));
        await gate.future;
      };
      final args = await f.request(source, 1);
      final close = gate.run(() => f.action('close', args));
      final holding = await holder.future.timeout(_hang);
      if (closeWins) {
        final waiting = Completer<int>();
        final worker = PipelineRepository(
          f.session,
          clock: f.p.clock,
          elapsedForTest: () => Duration.zero,
          retryDelay: (_) => Duration.zero,
          groupLockHangGuardForTest: _hang,
          afterDiscoveryForTest: (tx) async {
            if (!waiting.isCompleted) waiting.complete(await _pid(f, tx));
          },
        );
        await f.instant(2);
        await f.p.seed([problem('new', 2)], at: 2, owner: worker);
        final joined = gate.run(worker.processOne);
        await f
            .waitForLock(
              holder: holding,
              waiter: await waiting.future.timeout(_hang),
              statement: 'correlia_lock_groups',
              operation: joined,
            )
            .timeout(_hang);
        await gate.join();
        await close;
        expect(await joined, isTrue);
        expect(
          await f.p.scalar("SELECT status FROM incidents WHERE id=$source"),
          'closed',
        );
        expect(await _active(f, a), {('r', source)});
        expect(
          await f.p.scalar(
            "SELECT count(*) FROM incident_links WHERE predecessor_id=$source AND reason='closed'",
          ),
          1,
        );
        await _effects(f, {'closed'});
      } else {
        await f.commit([problem('new', 2)], 2);
        await gate.join();
        await expectLater(close, operatorRefuses('stale_version'));
        expect(
          await f.p.scalar(
            "SELECT active_members FROM incidents WHERE id=$source",
          ),
          3,
        );
        await _effects(f, {});
      }
      expect(
        await f.p.scalar("SELECT count(*) FROM raw_inbox WHERE status!='done'"),
        0,
      );
    }
  });

  test('An operator transaction uses the production SQL limits', () async {
    final (f, source, _, _) = await _fixture();
    f.runtime.incidentBudgetForTest = null;
    f.runtime.incidentElapsedForTest = () => Duration.zero;
    late final List<Object?> limits;
    f.runtime.incidentPhaseForTest = (phase, tx) async {
      if (phase != IncidentOperatorPhase.discovered) return;
      final rows = await f.session.db.unsafeQuery('''
        SELECT (extract(epoch FROM current_setting('lock_timeout')::interval)*1000)::int,
               (extract(epoch FROM current_setting('statement_timeout')::interval)*1000)::int,
               (extract(epoch FROM current_setting('idle_in_transaction_session_timeout')::interval)*1000)::int
      ''', transaction: tx);
      limits = rows.single.toList();
    };
    await f.action('acknowledge', await f.request(source, 1));
    expect(limits, [4499, 4500, 1000]);
    await _effects(f, {'acknowledged'});
  });

  test('A wide batch holds operator locks', () async {
    final (f, source, target, _) = await _fixture();
    var elapsed = Duration.zero;
    f.runtime.incidentElapsedForTest = () => elapsed;
    await f.p.publish([
      incidentRule('r'),
      for (var n = 1; n < 32; n++) incidentRule('wide-$n', keys: ['alertname']),
    ]);
    final locked = Completer<int>();
    final gate = ContentionGate();
    final worker = PipelineRepository(
      f.session,
      clock: f.p.clock,
      elapsedForTest: () => Duration.zero,
      afterGroupLocksForTest: (tx) async {
        final count =
            (await f.session.db.unsafeQuery(
                  "SELECT count(*) FROM pg_locks WHERE pid=pg_backend_pid() AND locktype='advisory' AND classid=1129271890",
                  transaction: tx,
                )).single[0]
                as int;
        expect(count, 1024);
        locked.complete(await _pid(f, tx));
        await gate.future;
      },
    );
    await f.instant(2);
    await f.p.seed(
      [for (var n = 0; n < 1000; n++) problem('wide-$n', 2)],
      at: 2,
      owner: worker,
    );
    final batch = gate.run(worker.processOne);
    final holder = await locked.future.timeout(_hang);
    final args = await _move(f, 'merge', source, target, 0);
    final refused = gate.run(() => f.action('merge', args));
    final waiter = await f
        .waitForLock(
          holder: holder,
          statement: 'correlia_lock_groups',
          operation: refused,
        )
        .timeout(_hang);
    final refusal = expectLater(refused, operatorRefuses('operator_deadline'));
    elapsed = f.runtime.incidentBudgetForTest!;
    // Deliver the backend timeout signal only after observing the actual wait.
    expect(await f.p.scalar('SELECT pg_cancel_backend($waiter)'), isTrue);
    await refusal;
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_operator_requests'),
      0,
    );
    await gate.join();
    expect(await batch, isTrue);
    elapsed = Duration.zero;
    final retry = await _move(f, 'merge', source, target, 0);
    await f.action('merge', retry);
    await _effects(f, {'merged_out', 'merged_in', 'threshold_crossed'});
    expect(
      await f.p.scalar('''
      SELECT count(*) FROM incident_notification_intents
      WHERE incident_id=$target AND operator_activity_id IS NOT NULL
    '''),
      1,
    );
  });
}
