import 'dart:async';

import 'package:correlia_server/src/access/access.dart';
import 'package:correlia_server/src/access/first_admin_setup.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/access/sign_out.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _ana = 'ana@example.org';
const _otherSecret = 'another-test-service-secret-0123456789abcdef';
const _otherOrigin = 'http://localhost:9099';

/// A store that can hold one read's result until the test releases it.
final class _HeldStore implements KeyStore {
  _HeldStore(this.inner);

  final KeyStore inner;
  Completer<void>? _armed;
  Completer<void>? _release;
  Completer<void>? _read;

  /// Holds the next read's result; the returned future completes once that
  /// read has finished in the database.
  Future<void> holdNext() {
    _armed = _release = Completer<void>();
    return (_read = Completer<void>()).future;
  }

  /// Lets the held read return its result.
  void release() => _release!.complete();

  @override
  Future<TxResult<KeyRead>> read(Duration limit) async {
    final result = await inner.read(limit);
    final release = _armed;
    if (release != null) {
      _armed = null;
      _read!.complete();
      await release.future;
    }
    return result;
  }

  @override
  Future<(TxResult<GuardedSetup>, TokenWrite?)> setup(
    SetupMemory memory,
    Duration Function() elapsed,
  ) => inner.setup(memory, elapsed);
}

final class _Machines implements MachineCredentials {
  const _Machines();

  @override
  MachineCaller? resolve(String bearer) => bearer == 'incident-token'
      ? const MachineCaller('alpha', MachineScope.incident)
      : null;
}

/// A lookup neither call may use.
final class _NoLookup implements SessionLookup {
  @override
  Future<SessionLookupResult> find(String cookieSecret) =>
      throw StateError('a machine or local call read a session');

  @override
  Future<void> touch(FoundSession session) =>
      throw StateError('a machine or local call touched a session');
}

/// One process: its key watch over a holdable store.
final class _Process {
  _Process(SignInBench bench, this.keys)
    : store = _HeldStore(SqlKeyStore(keys, bench.transact())) {
    watch = KeyWatch(
      keys: keys,
      store: store,
      log: lines.add,
      announce: (_) {},
      clock: () => Duration.zero,
      traceReads: true,
      periodic: false,
    );
  }

  final AccessKeys keys;
  final _HeldStore store;
  late final KeyWatch watch;
  final lines = <String>[];

  /// The machine-credential call and the local-tool call, judged with this
  /// process's readiness.
  Future<List<AccessOutcome>> calls() async => [
    for (final (method, bearer, local) in [
      ('incidentOperator.acknowledge', 'incident-token', false),
      ('ruleSimulator.simulate', null, true),
    ])
      await judgeCall(
        CallFacts(
          method: method,
          role: ProcessRole.api,
          ready: watch.ready,
          authorization: bearer == null
              ? const NoAuthorization()
              : BearerAuthorization(bearer),
          cookieSecret: null,
          sessionHeader: null,
          localAllowed: local,
        ),
        lookup: _NoLookup(),
        machines: const _Machines(),
        check: const RuleAccessCheck(),
      ),
  ];

  /// The outcome of each read, in order, from the read trace.
  List<String> get reads => [
    for (final line in lines)
      if (line.startsWith('key check read ')) line.split(' ').last,
  ];
}

Future<void> _reset(
  SignInBench bench,
  AccessKeys keys,
  ResetFlags flags,
) async {
  final result = await bench.transact()<ResetOutcome>(
    (tx) async => (await resetAccess(tx, keys, flags)).$1,
  );
  expect(
    result,
    isA<TxCommitted<ResetOutcome>>().having(
      (r) => r.value,
      'value',
      isA<ResetDone>(),
    ),
  );
}

final _refusedAsMismatch = [
  isA<Refusal>()
      .having((r) => r.answer, 'answer', AccessAnswer.operatorDenied)
      .having((r) => r.stage, 'stage', 'startup'),
  isA<Refusal>().having(
    (r) => r.answer,
    'answer',
    AccessAnswer.consoleDenied,
  ),
];

final _bothProceed = [isA<Proceed>(), isA<Proceed>()];

void main() {
  withServerpod(
    'late key reads',
    (builder, _) {
      late SignInBench bench;
      late int ana;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
        await bench.person('admin@example.org', state: 'active', role: 'admin');
        ana = await bench.person(_ana);
      });

      test('SI29g a late matching read cannot restore readiness: a code '
          'request sees a flagged key reset; a restart recovers', () async {
        final process = _Process(bench, benchKeys);
        await process.watch.tick();
        expect(process.watch.ready, isTrue);
        expect(await process.calls(), _bothProceed);

        final held = process.store.holdNext();
        final late = process.watch.tick();
        await held;

        final newKeys = AccessKeys.fromSecret(_otherSecret, benchOrigin);
        await _reset(bench, newKeys, const ResetFlags(newServiceSecret: true));
        final requests = bench.service(
          onMismatch: process.watch.observeMismatch,
        );
        expect(await requests.requestCode(_ana), isA<RequestUnavailable>());
        expect(process.watch.ready, isFalse);

        process.store.release();
        await late;
        expect(process.reads, ['match', 'discarded']);
        expect(process.watch.ready, isFalse);
        expect(process.watch.unmetCheck, AccessCheckName.accessKey);
        expect(await process.calls(), _refusedAsMismatch);

        final restarted = _Process(bench, newKeys);
        await restarted.watch.tick();
        expect(restarted.reads, ['match']);
        expect(restarted.watch.ready, isTrue);
        expect(await restarted.calls(), _bothProceed);
      });

      test('SI29g a late matching read cannot restore readiness: a sign-out '
          'sees an origin-only reset; undoing it recovers', () async {
        final session = await bench.signIn(ana, _ana);
        final handle = await bench.handleOf(session.sessionId);
        final installation = await bench.installationId();
        final process = _Process(bench, benchKeys);
        await process.watch.tick();
        expect(process.watch.ready, isTrue);

        final held = process.store.holdNext();
        final late = process.watch.tick();
        await held;

        await _reset(
          bench,
          AccessKeys(benchKeys.hmac, _otherOrigin),
          const ResetFlags(newConsoleOrigin: true),
        );
        final signOut = await bench
            .signOuts(onMismatch: process.watch.observeMismatch)
            .signOut(
              cookieSecret: session.secret,
              expectedSession: handle,
              expectedInstallation: installation,
            );
        expect(signOut, isA<SignOutUnavailable>());
        expect(process.watch.unmetCheck, AccessCheckName.consoleOrigin);

        // The reset is undone before the held result returns, so that
        // result matches the row as it now stands; it still started before
        // the mismatch, so it is discarded.
        await _reset(
          bench,
          benchKeys,
          const ResetFlags(newConsoleOrigin: true),
        );
        process.store.release();
        await late;
        expect(process.reads, ['match', 'discarded']);
        expect(process.watch.ready, isFalse);
        expect(await process.calls(), _refusedAsMismatch);

        await process.watch.tick();
        expect(process.reads, ['match', 'discarded', 'match']);
        expect(process.watch.ready, isTrue);
        expect(await process.calls(), _bothProceed);
      });
    },
    testGroupTagsOverride: ['db'],
    rollbackDatabase: RollbackDatabase.disabled,
  );
}
