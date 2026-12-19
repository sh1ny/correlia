import 'dart:async';
import 'dart:typed_data';

import 'package:correlia_server/src/access/first_admin_setup.dart';
import 'package:correlia_server/src/access/key_check.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:test/test.dart';

const _origin = 'http://localhost:8082';
const _secret = 'unit-test-service-secret-0123456789abcdef';
final _keys = AccessKeys.fromSecret(_secret, _origin);

KeyCheckRow _row({
  String secret = _secret,
  String origin = _origin,
  int rotation = 1,
}) => KeyCheckRow(
  hmac: keyCheckHmac(secret),
  rotation: rotation,
  origin: origin,
  installationId: '0123456789abcdef0123456789abcdef',
);

KeyRead _read(
  KeyCheckRow row, {
  bool adminExists = false,
  int? liveTokenRotation,
}) => KeyRead(
  row: row,
  adminExists: adminExists,
  liveTokenRotation: liveTokenRotation,
);

final _write = (generation: 1, writerId: Uint8List(16));

/// A key-check place whose answers the test sets.
final class _FakeStore implements KeyStore {
  /// The answer of the next reads; a completer holds one read open.
  FutureOr<TxResult<KeyRead>> Function() reads = () =>
      TxCommitted(_read(_row()));

  /// The answer of the next setups.
  TxResult<GuardedSetup> Function(SetupMemory memory) setups = (_) =>
      TxCommitted(
        SetupWrote(
          rotation: 1,
          token: FirstAdminToken.generate(),
          write: _write,
        ),
      );

  var setupCalls = 0;

  @override
  Future<TxResult<KeyRead>> read(Duration limit) async => reads();

  @override
  Future<(TxResult<GuardedSetup>, TokenWrite?)> setup(
    SetupMemory memory,
    Duration Function() elapsed,
  ) async {
    setupCalls++;
    final result = setups(memory);
    return (
      result,
      switch (result) {
        TxCommitted(value: SetupWrote(:final write)) => write,
        _ => _write,
      },
    );
  }
}

final class _Harness {
  _Harness({Duration readLimit = const Duration(seconds: 2)}) {
    watch = KeyWatch(
      keys: _keys,
      store: store,
      log: lines.add,
      announce: announced.add,
      clock: () => now,
      readLimit: readLimit,
      onUnready: () => unreadyCalls++,
      traceReads: true,
    );
  }

  final store = _FakeStore();
  final lines = <String>[];
  final announced = <FirstAdminToken?>[];
  var now = Duration.zero;
  var unreadyCalls = 0;
  late final KeyWatch watch;

  Future<void> tickAt(int seconds, {int milliseconds = 0}) {
    now = Duration(seconds: seconds, milliseconds: milliseconds);
    return watch.tick();
  }
}

void main() {
  group('KeyWatch', () {
    test('names access_key before its first read', () {
      final h = _Harness();
      expect(h.watch.unmetCheck, AccessCheckName.accessKey);
      expect(h.watch.ready, isFalse);
    });

    test('a matching read and a committed setup make the process ready, '
        'and the setup token is announced once', () async {
      final h = _Harness();
      await h.tickAt(0);
      expect(h.watch.unmetCheck, isNull);
      expect(h.store.setupCalls, 1);
      expect(h.announced, hasLength(1));
      expect(h.announced.single!.text, startsWith(firstAdminTokenPrefix));
      expect(
        h.lines,
        containsAllInOrder([
          'key check read 1 started 0 match',
          'Key check matches',
          'First-admin setup committed for rotation 1',
        ]),
      );
      await h.tickAt(10);
      expect(h.store.setupCalls, 1, reason: 'setup holds for rotation 1');
      expect(h.lines.where((l) => l == 'Key check matches'), hasLength(1));
    });

    test('SI28h: a verdict lapses 20 s after its read started while later '
        'reads fail, and the first matching read restores it', () async {
      final h = _Harness();
      await h.tickAt(0);
      expect(h.watch.ready, isTrue);
      h.store.reads = () => TxRolledBack(StateError('read failed'));
      await h.tickAt(10);
      h.now = const Duration(seconds: 19, milliseconds: 999);
      expect(h.watch.ready, isTrue);
      h.now = const Duration(seconds: 20);
      expect(h.watch.unmetCheck, AccessCheckName.accessKey);
      await h.tickAt(20);
      expect(h.unreadyCalls, 1);
      h.store.reads = () => TxCommitted(_read(_row(), adminExists: true));
      await h.tickAt(30);
      expect(h.watch.unmetCheck, isNull);
      expect(h.lines, contains('Key check read failed: StateError'));
    });

    test('PR1: a changed key names access_key at the next read; the key '
        'set back matches at the read after, with no restart', () async {
      final h = _Harness();
      h.store.reads = () => TxCommitted(_read(_row(), adminExists: true));
      await h.tickAt(0);
      expect(h.watch.ready, isTrue);
      h.store.reads = () => TxCommitted(
        _read(_row(secret: 'another-service-secret-0123456789abcdef')),
      );
      await h.tickAt(10);
      expect(h.watch.unmetCheck, AccessCheckName.accessKey);
      expect(h.unreadyCalls, 1);
      expect(
        h.lines,
        contains(startsWith('Not ready: the service secret does not match')),
      );
      expect(h.lines.join('\n'), isNot(contains(_secret)));
      h.store.reads = () => TxCommitted(_read(_row(), adminExists: true));
      await h.tickAt(20);
      expect(h.watch.unmetCheck, isNull);
    });

    test('a read that outlasts its limit counts as failed', () async {
      final h = _Harness(readLimit: const Duration(milliseconds: 20));
      final never = Completer<TxResult<KeyRead>>();
      h.store.reads = () => never.future;
      await h.tickAt(0);
      expect(h.watch.unmetCheck, AccessCheckName.accessKey);
      expect(h.lines, contains('key check read 1 started 0 failed'));
    });

    test('a match read before an observed mismatch is discarded', () async {
      final h = _Harness();
      final held = Completer<TxResult<KeyRead>>();
      h.store.reads = () => held.future;
      final tick = h.tickAt(0);
      h.watch.observeMismatch(origin: true, recorded: 'http://localhost:9082');
      held.complete(TxCommitted(_read(_row(), adminExists: true)));
      await tick;
      expect(h.watch.unmetCheck, AccessCheckName.consoleOrigin);
      expect(h.lines, contains('key check read 1 started 0 discarded'));
      h.store.reads = () => TxCommitted(_read(_row(), adminExists: true));
      await h.tickAt(10);
      expect(h.watch.unmetCheck, isNull);
    });

    test('SI29: a differing origin names console_origin and logs both '
        'origins once', () async {
      final h = _Harness();
      h.store.reads = () =>
          TxCommitted(_read(_row(origin: 'http://localhost:9082')));
      await h.tickAt(0);
      await h.tickAt(10);
      expect(h.watch.unmetCheck, AccessCheckName.consoleOrigin);
      final logged = h.lines.where((l) => l.contains('differs')).toList();
      expect(logged, hasLength(1));
      expect(logged.single, contains(_origin));
      expect(logged.single, contains('http://localhost:9082'));
      expect(h.store.setupCalls, 0);
    });

    test('PR3: a setup that rolls back names first_admin_setup and runs '
        'again after the next matching read', () async {
      final h = _Harness();
      h.store.setups = (_) => TxRolledBack(
        StateError('55P03 lock_not_available'),
      );
      await h.tickAt(0);
      expect(h.watch.unmetCheck, AccessCheckName.firstAdminSetup);
      expect(
        h.lines,
        contains('First-admin setup rolled back: lock_not_available'),
      );
      h.store.setups = (_) => TxCommitted(
        SetupWrote(
          rotation: 1,
          token: FirstAdminToken.generate(),
          write: _write,
        ),
      );
      await h.tickAt(10);
      expect(h.store.setupCalls, 2);
      expect(h.watch.unmetCheck, isNull);
      expect(h.announced, hasLength(1));
    });

    test('an unknown setup outcome keeps its write as an attempt', () async {
      final h = _Harness();
      h.store.setups = (_) => TxUnknown(StateError('connection lost'));
      await h.tickAt(0);
      expect(h.watch.unmetCheck, AccessCheckName.firstAdminSetup);
      expect(h.watch.setup.state, isA<SetupUnknown>());
      expect(h.watch.setup.attempts, [_write]);
    });

    test('PR3b: after a plain reset the next rotation with a live token of '
        'it needs no setup; after a flagged one setup runs and prints a new '
        'token', () async {
      final h = _Harness();
      await h.tickAt(0);
      h.store.reads = () =>
          TxCommitted(_read(_row(rotation: 2), liveTokenRotation: 2));
      await h.tickAt(10);
      expect(h.watch.unmetCheck, isNull);
      expect(h.store.setupCalls, 1, reason: 'the plain reset takes no guard');
      expect(h.announced, hasLength(1));

      h.store.reads = () => TxCommitted(_read(_row(rotation: 3)));
      h.store.setups = (_) => TxRolledBack(StateError('55P03'));
      await h.tickAt(20);
      expect(h.watch.unmetCheck, AccessCheckName.firstAdminSetup);
      h.store.setups = (_) => TxCommitted(
        SetupWrote(
          rotation: 3,
          token: FirstAdminToken.generate(),
          write: _write,
        ),
      );
      await h.tickAt(30);
      expect(h.watch.unmetCheck, isNull);
      expect(h.announced, hasLength(2));
    });
  });

  group('SetupMemory', () {
    test('a seen commit completes setup for its rotation only', () {
      final memory = SetupMemory()
        ..record(
          const SetupCommitted(rotation: 4, token: null, adminExists: true),
        );
      expect(memory.satisfiedFor(4), isTrue);
      expect(memory.satisfiedFor(5), isFalse);
      expect(memory.startObligation, isFalse);
    });

    test('a known rollback changes nothing', () {
      final memory = SetupMemory()
        ..record(const SetupRolledBack('lock_not_available'), write: _write);
      expect(memory.state, isA<SetupNotDone>());
      expect(memory.attempts, isEmpty);
      expect(memory.startObligation, isTrue);
    });

    test('in state 3 an admin or a live token of the new rotation records '
        'it as done without setup', () {
      final memory = SetupMemory()
        ..record(
          const SetupCommitted(rotation: 1, token: null, adminExists: false),
        );
      expect(
        memory.needsSetup(_read(_row(rotation: 2), adminExists: true)),
        isFalse,
      );
      expect(memory.satisfiedFor(2), isTrue);
      expect(
        memory.needsSetup(_read(_row(rotation: 3), liveTokenRotation: 3)),
        isFalse,
      );
      expect(memory.needsSetup(_read(_row(rotation: 4))), isTrue);
      expect(memory.satisfiedFor(4), isFalse);
    });
  });
}
