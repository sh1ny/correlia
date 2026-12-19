/// The periodic key and origin check of an api or all process (D24, D29).
library;

import 'dart:async';

import 'first_admin_setup.dart';
import 'key_check.dart';

/// How one transaction ended.
sealed class TxResult<T> {
  const TxResult();
}

/// The transaction committed and the process saw it.
final class TxCommitted<T> extends TxResult<T> {
  /// A seen commit of [value].
  const TxCommitted(this.value);

  /// What the body returned.
  final T value;
}

/// The transaction failed before `COMMIT`; it rolled back.
final class TxRolledBack<T> extends TxResult<T> {
  /// A known rollback, for [error].
  const TxRolledBack(this.error);

  /// The failure.
  final Object error;
}

/// The body finished but the commit's outcome is unknown.
final class TxUnknown<T> extends TxResult<T> {
  /// An unknown outcome, for [error].
  const TxUnknown(this.error);

  /// The failure.
  final Object error;
}

/// Runs [body] in one transaction on the key-check place.
typedef Transact =
    Future<TxResult<T>> Function<T>(
      Future<T> Function(SqlTx tx) body,
    );

/// The key-check place of one process: one read, creating the rows when
/// none exist, and one guarded setup (D17, D29).
abstract interface class KeyStore {
  /// Reads the key check within [limit], creating the rows first when none
  /// exist.
  Future<TxResult<KeyRead>> read(Duration limit);

  /// Runs one guarded setup for [memory]; [elapsed] is the process clock.
  /// Returns how the transaction ended and the write it attempted, if any.
  Future<(TxResult<GuardedSetup>, TokenWrite?)> setup(
    SetupMemory memory,
    Duration Function() elapsed,
  );
}

/// The [KeyStore] over a database reached through [transact].
final class SqlKeyStore implements KeyStore {
  /// A store for [keys] over [transact]; setup runs over [setupTransact]
  /// when given, because its deadline is longer than a read's (D17).
  const SqlKeyStore(
    this.keys,
    this.transact, {
    this.setupTransact,
    this.afterSetupLocks,
  });

  /// What this process holds.
  final AccessKeys keys;

  /// Runs one transaction of a read.
  final Transact transact;

  /// Runs the setup transaction, or [transact] when null.
  final Transact? setupTransact;

  /// Runs once setup holds both locks (a test hook).
  final Future<void> Function(SqlTx tx)? afterSetupLocks;

  @override
  Future<TxResult<KeyRead>> read(Duration limit) async {
    final first = await transact<KeyRead>((tx) async {
      await tx.query(
        "SET LOCAL statement_timeout = '${limit.inMilliseconds}'",
      );
      return readKeyState(tx);
    });
    if (first case TxCommitted(value: KeyRead(row: null))) {
      final created = await transact<void>((tx) async {
        await tx.query(
          "SET LOCAL lock_timeout = '${setupLockAllowance.inMilliseconds}'",
        );
        await createAccessRows(tx, keys);
      });
      if (created case TxRolledBack(:final error) || TxUnknown(:final error)) {
        return TxRolledBack(error);
      }
      return transact<KeyRead>(readKeyState);
    }
    return first;
  }

  @override
  Future<(TxResult<GuardedSetup>, TokenWrite?)> setup(
    SetupMemory memory,
    Duration Function() elapsed,
  ) async {
    TokenWrite? write;
    final result = await (setupTransact ?? transact)<GuardedSetup>((
      tx,
    ) async {
      final decided = await guardedSetup(
        tx,
        keys,
        memory,
        elapsed: elapsed,
        afterLocks: afterSetupLocks,
      );
      if (decided case SetupWrote(write: final w)) write = w;
      return decided;
    });
    return (result, write);
  }
}

/// The names `/startupz` gives the access checks.
abstract final class AccessCheckName {
  /// The service key does not match, or no valid verdict exists.
  static const accessKey = 'access_key';

  /// The configured console origin differs from the installation's.
  static const consoleOrigin = 'console_origin';

  /// First-admin setup has not committed for the current rotation.
  static const firstAdminSetup = 'first_admin_setup';
}

typedef _Verdict = ({Duration startedAt, int rotation, String installationId});

/// Reads the key check before the process first reports ready and then
/// every [interval], keeps the verdict and the mismatch generation, and runs
/// first-admin setup after a matching read when D17 asks for it.
final class KeyWatch {
  /// A watch for [keys] over [transact].
  KeyWatch({
    required this.keys,
    required this.store,
    required this.log,
    required this.announce,
    Duration Function()? clock,
    this.interval = const Duration(seconds: 10),
    this.readLimit = const Duration(seconds: 2),
    this.validity = const Duration(seconds: 20),
    this.onUnready,
    this.traceReads = false,
    this.periodic = true,
    this.onTokenWrite,
  }) : _now = clock ?? (Stopwatch()..start()).elapsedFunction;

  /// What this process holds.
  final AccessKeys keys;

  /// Reads the key check and runs setup.
  final KeyStore store;

  /// Writes one line to the process log; never a secret.
  final void Function(String line) log;

  /// Announces a setup's token, or the command to run when none was written
  /// (D17).
  final void Function(FirstAdminToken? token) announce;

  /// Called with each committed token write, before [announce] (a test
  /// hook: the generation and writer id let a test name the writer).
  final void Function(FirstAdminToken token, TokenWrite write)? onTokenWrite;

  final Duration Function() _now;

  /// How often the row is read.
  final Duration interval;

  /// The limit of one read.
  final Duration readLimit;

  /// How long a verdict is valid from its read's start.
  final Duration validity;

  /// Called when the process stops being ready for access.
  final void Function()? onUnready;

  /// Whether each read is logged (a test hook).
  final bool traceReads;

  /// Whether [start] reads every [interval]; a test that drives the clock
  /// itself turns this off and calls [readNow].
  final bool periodic;

  /// This process's setup memory.
  final setup = SetupMemory();

  _Verdict? _verdict;
  var _generation = 0;
  var _unmetKey = AccessCheckName.accessKey;
  String? _logged;
  var _wasReady = false;
  var _reads = 0;
  var _started = false;
  Timer? _timer;
  Future<void>? _running;

  /// The access check that is not met, or null when access is ready.
  String? get unmetCheck {
    final verdict = _verdict;
    if (verdict == null || _now() - verdict.startedAt >= validity) {
      return _unmetKey;
    }
    if (!setup.satisfiedFor(verdict.rotation)) {
      return AccessCheckName.firstAdminSetup;
    }
    return null;
  }

  /// Whether the key, the origin and setup all hold.
  bool get ready => unmetCheck == null;

  /// The installation id of the last matching read.
  String? get installationId => _verdict?.installationId;

  /// The process clock of this watch.
  Duration now() => _now();

  /// When the current verdict lapses on the process clock, or null while
  /// access is not ready.
  Duration? get validUntil => switch (_verdict) {
    final verdict? when ready => verdict.startedAt + validity,
    _ => null,
  };

  /// Starts the first read now and then, when [periodic], one every
  /// [interval]; completes when the first read, and any setup after it, has
  /// ended, whatever it found.
  Future<void> start() {
    _started = true;
    readNow();
    if (periodic) _timer = Timer.periodic(interval, (_) => readNow());
    return _running ?? Future.value();
  }

  /// Starts one read unless one is in flight.
  void readNow() {
    if (_running != null) return;
    _running = tick().whenComplete(() => _running = null);
  }

  /// The read of a session-watch tick, which drives the reads of a watch
  /// that is not [periodic]: once [start] has run and until [stop], starts
  /// one read unless one is in flight, and completes when it ends.
  Future<void> tickRead() {
    if (!_started) return Future.value();
    readNow();
    return _running ?? Future.value();
  }

  /// Stops the periodic reads and waits for one in flight.
  Future<void> stop() async {
    _started = false;
    _timer?.cancel();
    await _running;
  }

  /// Takes a mismatch that another path observed: the process is not ready
  /// until a read that starts after it matches (D29).
  void observeMismatch({required bool origin, String? recorded}) {
    _generation++;
    _verdict = null;
    _unmetKey = origin
        ? AccessCheckName.consoleOrigin
        : AccessCheckName.accessKey;
    _report(
      origin ? 'origin:$recorded' : 'key',
      origin
          ? 'Not ready: allowedOrigins ${keys.origin} differs from the '
                "installation's console origin $recorded; set the same "
                'origin everywhere, or run `access end-all-sessions '
                '--accept-new-console-origin`'
          : 'Not ready: the service secret does not match the key check; '
                'set the same serviceSecret on every process, or run '
                '`access end-all-sessions --accept-new-service-secret`',
    );
    _checkUnready();
  }

  void _report(String state, String line) {
    if (_logged == state) return;
    _logged = state;
    log(line);
  }

  void _checkUnready() {
    final ready = this.ready;
    if (_wasReady && !ready) onUnready?.call();
    _wasReady = ready;
  }

  /// One read, and setup after it when needed.
  Future<void> tick() async {
    final n = ++_reads;
    final started = _now();
    final generation = _generation;
    _checkUnready();
    final KeyRead read;
    switch (await _read()) {
      case TxCommitted(:final value):
        read = value;
      case TxRolledBack(:final error) || TxUnknown(:final error):
        _trace(n, started, 'failed');
        _report(
          'failed:${error.runtimeType}',
          'Key check read failed: '
              '${error.runtimeType}',
        );
        _checkUnready();
        return;
    }
    final row = read.row!;
    if (row.keyDiffers(keys)) {
      _trace(n, started, 'key');
      observeMismatch(origin: false);
      return;
    }
    if (row.originDiffers(keys)) {
      _trace(n, started, 'origin');
      observeMismatch(origin: true, recorded: row.origin);
      return;
    }
    if (generation != _generation) {
      _trace(n, started, 'discarded');
      return;
    }
    _trace(n, started, 'match');
    _verdict = (
      startedAt: started,
      rotation: row.rotation,
      installationId: row.installationId,
    );
    _unmetKey = AccessCheckName.accessKey;
    _report('match', 'Key check matches');
    if (setup.needsSetup(read)) await _setup();
    _checkUnready();
  }

  void _trace(int n, Duration started, String outcome) {
    if (traceReads) {
      log('key check read $n started ${started.inMilliseconds} $outcome');
      log(
        'key check timing read $n took '
        '${(_now() - started).inMilliseconds}ms',
      );
    }
  }

  Future<TxResult<KeyRead>> _read() async {
    try {
      return await store.read(readLimit).timeout(readLimit);
    } on TimeoutException catch (error) {
      return TxRolledBack(error);
    }
  }

  Future<void> _setup() async {
    final (result, write) = await store.setup(setup, _now);
    switch (result) {
      case TxCommitted(
        value: SetupWrote(:final rotation, :final token, write: final written),
      ):
        setup.record(
          SetupCommitted(rotation: rotation, token: token, adminExists: false),
        );
        log('First-admin setup committed for rotation $rotation');
        onTokenWrite?.call(token, written);
        announce(token);
      case TxCommitted(
        value: SetupNoWrite(:final rotation, :final adminExists),
      ):
        setup.record(
          SetupCommitted(
            rotation: rotation,
            token: null,
            adminExists: adminExists,
          ),
        );
        log('First-admin setup committed for rotation $rotation');
        if (!adminExists) announce(null);
      case TxCommitted(value: SetupKeyDiffers(:final origin)):
        observeMismatch(origin: origin, recorded: '(read under the guard)');
      case TxRolledBack(:final error):
        log('First-admin setup rolled back: ${accessErrorClass(error)}');
      case TxUnknown(:final error):
        setup.record(
          SetupOutcomeUnknown(accessErrorClass(error)),
          write: write,
        );
        log('First-admin setup outcome unknown: ${accessErrorClass(error)}');
    }
  }
}

/// The class of a setup failure, for the log: the SQL state when there is
/// one, else the error type.
String accessErrorClass(Object error) {
  final text = '$error';
  final state = RegExp(r'\b(55P03|57014|40P01|40001)\b').firstMatch(text);
  return switch (state?.group(1)) {
    '55P03' => 'lock_not_available',
    '57014' => 'query_canceled',
    final code? => code,
    null => error.runtimeType.toString(),
  };
}

extension on Stopwatch {
  Duration Function() get elapsedFunction =>
      () => elapsed;
}
