/// Rechecks the sessions of open streams, gates their events and bounds
/// how many are open (D15).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import 'access_check.dart';
import 'access_pool.dart';
import 'access_pools.dart';
import 'access_rules.dart';
import 'key_check.dart';
import 'key_watch.dart';
import 'session_secret.dart';
import 'session_store.dart';

/// The open streams one process holds when no test limit is set.
const defaultStreamLimit = 2000;

/// The open streams one session may hold on one process.
const streamsPerSession = 8;

/// The test hook that sets a process's stream limit.
const streamLimitHook = 'CORRELIA_TEST_STREAM_LIMIT';

/// The stream limit of a process: [defaultStreamLimit], unless the test
/// hooks are on and [environment] sets a positive [streamLimitHook].
int streamLimitFor({
  required bool testHooks,
  required Map<String, String> environment,
}) {
  final set = testHooks
      ? int.tryParse(environment[streamLimitHook] ?? '')
      : null;
  return set != null && set > 0 ? set : defaultStreamLimit;
}

/// The process clock of a watch and its timers.
abstract interface class WatchTime {
  /// The process clock now.
  Duration now();

  /// Calls [fire] once the process clock reaches [due].
  WatchTimer at(Duration due, void Function() fire);
}

/// A pending call of [WatchTime.at].
abstract interface class WatchTimer {
  /// Stops the call if it has not happened.
  void cancel();
}

/// A [WatchTime] over a clock function and real timers.
final class ClockWatchTime implements WatchTime {
  /// Time read from [clock].
  ClockWatchTime(Duration Function() clock, {this.followsClock = false})
    : _clock = clock;

  /// Time read from a stopwatch started now.
  factory ClockWatchTime.started() {
    final elapsed = Stopwatch()..start();
    return ClockWatchTime(() => elapsed.elapsed);
  }

  final Duration Function() _clock;

  /// Whether a timer whose real wait ends before the clock reaches its due
  /// time waits again, for a clock that a test stops (test hook). Otherwise
  /// a timer fires after its real wait.
  final bool followsClock;

  @override
  Duration now() => _clock();

  @override
  WatchTimer at(Duration due, void Function() fire) {
    final timer = _RealTimer();
    void arm() {
      final wait = due - _clock();
      timer._timer = Timer(wait.isNegative ? Duration.zero : wait, () {
        if (followsClock && _clock() < due) {
          arm();
        } else {
          fire();
        }
      });
    }

    arm();
    return timer;
  }
}

final class _RealTimer implements WatchTimer {
  Timer? _timer;

  @override
  void cancel() => _timer?.cancel();
}

/// What one stream-check read found for one session.
typedef SessionVerdict = ({bool live, String role, bool due});

/// What one stream-check batch read found.
sealed class StreamCheckRead {
  const StreamCheckRead();
}

/// The recorded console origin matched: a verdict for each session found.
final class StreamVerdicts extends StreamCheckRead {
  /// The [verdicts] by session id.
  const StreamVerdicts(this.verdicts);

  /// The verdict of each session found.
  final Map<int, SessionVerdict> verdicts;
}

/// The recorded console origin differs from this process's, or no
/// key-check row exists ([recorded] null) (D29).
final class StreamOriginDiffers extends StreamCheckRead {
  /// A mismatch with [recorded].
  const StreamOriginDiffers(this.recorded);

  /// The recorded origin.
  final String? recorded;
}

/// The database work of the stream checks.
abstract interface class StreamCheckStore {
  /// One lock-free read of [sessionIds] within [limit], with the recorded
  /// console origin.
  Future<TxResult<StreamCheckRead>> read(List<int> sessionIds, Duration limit);

  /// One best-effort record of use for [sessionIds] within [limit];
  /// returns how many it recorded.
  Future<TxResult<int>> touch(List<int> sessionIds, Duration limit);
}

/// The [StreamCheckStore] over a database reached through [transact].
final class SqlStreamCheckStore implements StreamCheckStore {
  /// A store over [transact] that compares the recorded console origin
  /// with [origin] when one is given; [probe] is the touch's test hook.
  const SqlStreamCheckStore(this.transact, {this.origin, this.probe});

  /// Runs one transaction.
  final Transact transact;

  /// This process's console origin.
  final String? origin;

  /// Runs at each step of the touch (a test hook).
  final SessionProbe? probe;

  @override
  Future<TxResult<StreamCheckRead>> read(
    List<int> sessionIds,
    Duration limit,
  ) => _within(
    limit,
    () => transact((tx) async {
      await _limit(tx, limit);
      final rows = await tx.query(
        '''
      WITH $clockSampleSql
      SELECT k."consoleOrigin", s.id,
        s."endedAt" IS NULL AND p."state" = 'active'
          AND $sessionDeadlineSql > t.now,
        p."role",
        s."lastUsedAt" <= t.now - make_interval(secs => @touch)
      FROM t
      LEFT JOIN access_key_check k ON k.slot = 1
      LEFT JOIN (person_session s JOIN person p ON p.id = s."personId")
        ON s.id = ANY(@ids)
      ''',
        {'ids': sessionIds, 'touch': sessionTouchInterval.inSeconds},
      );
      final recorded = rows.first[0] as String?;
      if (origin case final expected? when recorded != expected) {
        return StreamOriginDiffers(recorded);
      }
      return StreamVerdicts({
        for (final row in rows)
          if (row[1] case final int id)
            id: (
              live: row[2]! as bool,
              role: row[3]! as String,
              due: row[4]! as bool,
            ),
      });
    }),
  );

  @override
  Future<TxResult<int>> touch(List<int> sessionIds, Duration limit) => _within(
    limit,
    () => transact((tx) async {
      await _limit(tx, limit);
      return touchSessions(tx, sessionIds, probe: probe);
    }),
  );

  /// Runs [work] with a deadline of [limit] for place connections (D15,
  /// D28); other transactions keep their statement limit.
  static Future<R> _within<R>(Duration limit, Future<R> Function() work) =>
      CallDeadlines.run(CallDeadline(processNow, limit), work);

  static Future<void> _limit(SqlTx tx, Duration limit) => tx.query(
    "SET LOCAL statement_timeout = '${limit.inMilliseconds}'",
  );
}

/// The open-stream places of one process: at most [limit] in all and
/// [perSession] for one session.
final class StreamPlaces {
  /// Places for [limit] streams.
  StreamPlaces(this.limit, {this.perSession = streamsPerSession});

  /// The streams one process may hold.
  final int limit;

  /// The streams one session may hold.
  final int perSession;

  var _open = 0;
  final _bySession = <int, int>{};

  /// The places held now.
  int get open => _open;

  /// Takes a place for a stream of [sessionId], or null when either bound
  /// is reached.
  StreamPlace? take(int sessionId) {
    final held = _bySession[sessionId] ?? 0;
    if (_open >= limit || held >= perSession) return null;
    _open++;
    _bySession[sessionId] = held + 1;
    return StreamPlace._(this, sessionId);
  }

  void _release(int sessionId) {
    _open--;
    final held = _bySession[sessionId]! - 1;
    if (held == 0) {
      _bySession.remove(sessionId);
    } else {
      _bySession[sessionId] = held;
    }
  }
}

/// One stream's place, released once whatever ends the stream.
final class StreamPlace {
  StreamPlace._(this._places, this.sessionId);

  final StreamPlaces _places;

  /// The session the place counts against.
  final int sessionId;

  var _released = false;

  /// Gives the place back; later calls do nothing.
  void release() {
    if (_released) return;
    _released = true;
    _places._release(sessionId);
  }
}

/// One open stream the watch rechecks.
final class WatchedStream {
  WatchedStream._(
    this._end, {
    required this.place,
    required this.personId,
    required this.method,
    required this.openedAt,
  }) : allowedAt = openedAt;

  /// The stream's place, which names its session.
  final StreamPlace place;

  /// The session the stream was opened with.
  int get sessionId => place.sessionId;

  /// The session's person.
  final int personId;

  /// `endpoint.method`.
  final String method;

  /// When the opening session read began, on the process clock.
  final Duration openedAt;

  /// When the read behind the latest allowing verdict began.
  Duration allowedAt;

  final void Function(SerializableException reason) _end;
  var _applied = 0;
  WatchTimer? _close;
  var _ended = false;

  /// Whether the stream has ended.
  bool get ended => _ended;
}

/// Holds this process's open streams by session, checks them every
/// [interval] and at once when this process changes a session, and ends
/// each one whose session ends, whose rule stops allowing it, whose last
/// allowing verdict is [staleAfter] old or whose process loses its key
/// verdict (D15, D29).
final class SessionWatch {
  /// A watch over [store] on [time].
  SessionWatch({
    required this.store,
    required this.rules,
    required this.time,
    int limit = defaultStreamLimit,
    this.check = const RuleAccessCheck(),
    this.keyCheck,
    this.keyValidUntil,
    this.onOriginMismatch,
    this.afterKeyCheck,
    this.trace,
    this.interval = const Duration(seconds: 10),
    this.staleAfter = const Duration(seconds: 25),
    this.deliverFor = const Duration(seconds: 20),
    this.openLimit = const Duration(seconds: 5),
    this.readLimit = const Duration(seconds: 2),
    this.touchLimit = const Duration(milliseconds: 250),
    this.batchSize = 1000,
  }) : places = StreamPlaces(limit);

  static final _watches = Expando<SessionWatch>('correlia session watch');

  /// The watch of [pod], when its process serves streams.
  static SessionWatch? of(Serverpod pod) => _watches[pod];

  /// The stream checks' reads and touches.
  final StreamCheckStore store;

  /// The rule in force for a method.
  final AccessRule? Function(String method) rules;

  /// The process clock and its timers.
  final WatchTime time;

  /// The check each re-read is judged by, the same one calls use (D9).
  final AccessCheck check;

  /// The key read that runs first in each tick, when this watch drives it.
  final Future<void> Function()? keyCheck;

  /// When the process's key verdict lapses; it returns null while the
  /// process has none. No function means the process has no key to check.
  final Duration? Function()? keyValidUntil;

  /// Told the recorded origin when a batch read finds it differs.
  final void Function(String? recorded)? onOriginMismatch;

  /// Runs in each tick after its key read and before its first batch read
  /// (a test hook).
  final Future<void> Function()? afterKeyCheck;

  /// Logs each batch's outcome (a test hook).
  final void Function(String line)? trace;

  /// How often the open streams are checked.
  final Duration interval;

  /// How long a stream lives without an allowing verdict.
  final Duration staleAfter;

  /// How long an allowing verdict lets events through.
  final Duration deliverFor;

  /// How long after its opening read began a stream may register.
  final Duration openLimit;

  /// The limit of one batch's read, its place included.
  final Duration readLimit;

  /// The limit of one batch's touch transaction.
  final Duration touchLimit;

  /// The sessions one read covers.
  final int batchSize;

  /// This process's open-stream places.
  final StreamPlaces places;

  final _streams = <WatchedStream>{};
  var _sequence = 0;
  Timer? _timer;
  var _ticking = false;
  Future<void>? _recheck;
  var _again = false;
  WatchTimer? _keyTimer;

  /// The process's stream limit.
  int get limit => places.limit;

  /// The streams holding a place now.
  int get openStreams => places.open;

  /// Makes this the watch of [pod] and starts its periodic check.
  void start(Serverpod pod) {
    _watches[pod] = this;
    _timer ??= Timer.periodic(interval, (_) {
      if (_ticking) return;
      _ticking = true;
      unawaited(tick().whenComplete(() => _ticking = false));
    });
  }

  /// Stops checking; open streams end with their transport.
  void stop(Serverpod pod) {
    _timer?.cancel();
    _timer = null;
    _keyTimer?.cancel();
    for (final stream in _streams) {
      stream._close?.cancel();
    }
    if (identical(_watches[pod], this)) _watches[pod] = null;
  }

  /// Takes a place for a stream of [sessionId], or null when the process
  /// or the session holds as many as it may.
  StreamPlace? take(int sessionId) => places.take(sessionId);

  /// Wraps [source], the stream a method returned under [place]: it
  /// registers on listen, and every event passes the delivery gate when it
  /// is handed on. [openedAt] is when the opening session read began.
  Stream<T> guard<T>(
    Stream<T> source, {
    required StreamPlace place,
    required int personId,
    required String method,
    required Duration openedAt,
  }) {
    StreamSubscription<T>? subscription;
    WatchedStream? entry;
    late final StreamController<T> controller;
    controller = StreamController<T>(
      sync: true,
      onListen: () {
        final stream = entry = WatchedStream._(
          (reason) {
            if (controller.isClosed) return;
            controller.addError(reason);
            unawaited(controller.close());
            unawaited(subscription?.cancel());
          },
          place: place,
          personId: personId,
          method: method,
          openedAt: openedAt,
        );
        if (!_register(stream)) return;
        subscription = source.listen(
          (event) {
            if (_mayDeliver(stream)) controller.add(event);
          },
          onError: controller.addError,
          onDone: () {
            _forget(stream);
            unawaited(controller.close());
          },
        );
      },
      onPause: () => subscription?.pause(),
      onResume: () => subscription?.resume(),
      onCancel: () {
        switch (entry) {
          case final stream?:
            _forget(stream);
          case null:
            place.release();
        }
        return subscription?.cancel();
      },
    );
    return controller.stream;
  }

  /// One periodic check: the sessions are selected now, the key read runs
  /// first, then each batch is read and touched in turn.
  Future<void> tick() async {
    final selected = _sessionIds();
    if (keyCheck case final check?) await check();
    _armKey();
    if (afterKeyCheck case final hook?) await hook();
    for (final batch in _batches(selected)) {
      await _check(batch);
    }
  }

  /// Checks every open stream now, or once more after a running recheck.
  Future<void> recheck() {
    if (_recheck case final running?) {
      _again = true;
      return running;
    }
    final run = _recheck = () async {
      do {
        _again = false;
        for (final batch in _batches(_sessionIds())) {
          await _check(batch);
        }
      } while (_again);
    }();
    return run.whenComplete(() => _recheck = null);
  }

  /// Ends every open stream with [reason], as when the process stops being
  /// ready for access (D29).
  void endAll(SerializableException reason) {
    for (final stream in _streams.toList()) {
      _end(stream, reason);
    }
  }

  bool _register(WatchedStream stream) {
    if (time.now() - stream.openedAt > openLimit) {
      _end(stream, AccessUnavailable(reason: AccessUnavailableReason.busy));
      return false;
    }
    if (!_keyValid()) {
      _end(stream, AccessUnavailable(reason: AccessUnavailableReason.starting));
      return false;
    }
    stream._applied = _sequence;
    _streams.add(stream);
    _armClose(stream);
    if (_keyTimer == null) _armKey();
    return true;
  }

  List<int> _sessionIds() =>
      {for (final stream in _streams) stream.sessionId}.toList()..sort();

  Iterable<List<int>> _batches(List<int> ids) sync* {
    for (var at = 0; at < ids.length; at += batchSize) {
      yield ids.sublist(
        at,
        at + batchSize < ids.length ? at + batchSize : ids.length,
      );
    }
  }

  Future<void> _check(List<int> ids) async {
    final sequence = ++_sequence;
    final started = time.now();
    final batch = ids.toSet();
    final Map<int, SessionVerdict> verdicts;
    switch (await _within(store.read(ids, readLimit), readLimit)) {
      case TxCommitted(value: StreamVerdicts(verdicts: final found)):
        verdicts = found;
      case TxCommitted(value: StreamOriginDiffers(:final recorded)):
        // A mismatch ends the batch's streams as a lost key verdict does,
        // and the process is not ready until a key read matches (D29).
        for (final stream in _streams.toList()) {
          if (batch.contains(stream.sessionId)) {
            _end(
              stream,
              AccessUnavailable(reason: AccessUnavailableReason.starting),
            );
          }
        }
        trace?.call('stream check batch: origin_mismatch');
        onOriginMismatch?.call(recorded);
        return;
      case TxRolledBack() || TxUnknown():
        trace?.call('stream check batch: failed');
        // The close timers end streams that go without a verdict.
        return;
    }
    final due = <int>{};
    var allowed = 0;
    for (final stream in _streams.toList()) {
      if (!batch.contains(stream.sessionId) || stream._applied >= sequence) {
        continue;
      }
      stream._applied = sequence;
      final verdict = verdicts[stream.sessionId];
      if (_refusal(stream, verdict) case final reason?) {
        _end(stream, AccessRefused(reason: reason));
        continue;
      }
      if (started > stream.allowedAt) {
        stream.allowedAt = started;
        _armClose(stream);
      }
      allowed++;
      if (verdict!.due) due.add(stream.sessionId);
    }
    trace?.call('stream check batch: allowed=$allowed');
    if (due.isNotEmpty) {
      // A failed touch changes no verdict.
      await _within(store.touch(due.toList()..sort(), touchLimit), touchLimit);
    }
  }

  Future<TxResult<T>> _within<T>(Future<TxResult<T>> work, Duration limit) {
    final done = Completer<TxResult<T>>();
    final timer = time.at(time.now() + limit, () {
      if (!done.isCompleted) {
        done.complete(TxRolledBack(TimeoutException('stream check', limit)));
      }
    });
    unawaited(
      work.then(
        (result) {
          timer.cancel();
          if (!done.isCompleted) done.complete(result);
        },
        onError: (Object error) {
          timer.cancel();
          if (!done.isCompleted) done.complete(TxRolledBack(error));
        },
      ),
    );
    return done.future;
  }

  AccessRefusedReason? _refusal(WatchedStream stream, SessionVerdict? row) {
    if (row == null || !row.live) return AccessRefusedReason.signedOut;
    final role = PersonRole.parse(row.role);
    final rule = rules(stream.method);
    if (role == null || rule == null) return AccessRefusedReason.forbidden;
    final caller = PersonCaller(
      personId: stream.personId,
      sessionId: stream.sessionId,
      handle: base64UrlNoPad(Uint8List(0)),
      role: role,
    );
    return switch (check.decide(
      caller,
      AccessAction(stream.method, rule),
      const AccessResource.method(),
    )) {
      Allowed() => null,
      Refused() => AccessRefusedReason.forbidden,
    };
  }

  bool _keyValid() {
    final until = keyValidUntil;
    if (until == null) return true;
    final valid = until();
    return valid != null && time.now() < valid;
  }

  bool _mayDeliver(WatchedStream stream) =>
      !stream._ended &&
      time.now() - stream.allowedAt < deliverFor &&
      _keyValid();

  void _armClose(WatchedStream stream) {
    stream._close?.cancel();
    stream._close = time.at(stream.allowedAt + staleAfter, () {
      // When the key verdict lapses at the same moment, the key wins.
      _end(
        stream,
        AccessUnavailable(
          reason: _keyValid()
              ? AccessUnavailableReason.busy
              : AccessUnavailableReason.starting,
        ),
      );
    });
  }

  void _armKey() {
    final until = keyValidUntil;
    if (until == null) return;
    _keyTimer?.cancel();
    _keyTimer = null;
    final valid = until();
    if (valid == null || time.now() >= valid) {
      endAll(AccessUnavailable(reason: AccessUnavailableReason.starting));
      return;
    }
    _keyTimer = time.at(valid, _armKey);
  }

  void _end(WatchedStream stream, SerializableException reason) {
    if (stream._ended) return;
    _forget(stream);
    stream._end(reason);
  }

  void _forget(WatchedStream stream) {
    stream._ended = true;
    stream._close?.cancel();
    _streams.remove(stream);
    stream.place.release();
  }
}
