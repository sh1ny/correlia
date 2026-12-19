import 'dart:async';

import 'package:correlia_server/src/access/access_rules.dart';
import 'package:correlia_server/src/access/key_watch.dart';
import 'package:correlia_server/src/access/session_store.dart';
import 'package:correlia_server/src/access/session_watch.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import 'sign_in_bench.dart';

/// The wake-up stream every bench stream stands for.
const wakeUpMethod = 'alertConsole.wakeUps';

/// Seconds as a [Duration], to the microsecond.
Duration secs(num seconds) =>
    Duration(microseconds: (seconds * Duration.microsecondsPerSecond).round());

/// A step that takes its full limit [limit] and still finishes inside it:
/// the watch's own timer for [limit] fires at the limit.
Duration full(Duration limit) => limit - const Duration(microseconds: 1);

/// A process clock the test moves; timers fire, in order, as it passes
/// them.
final class FakeWatchTime implements WatchTime {
  /// A clock reading [start].
  FakeWatchTime([Duration start = Duration.zero]) : _now = start;

  Duration _now;
  final _timers = <_FakeTimer>[];
  var _order = 0;

  @override
  Duration now() => _now;

  @override
  WatchTimer at(Duration due, void Function() fire) {
    final timer = _FakeTimer(this, due, _order++, fire);
    _timers.add(timer);
    return timer;
  }

  /// Moves the clock to [to], firing each timer due by then at its time.
  void advanceTo(Duration to) {
    while (true) {
      final due = [
        for (final timer in _timers)
          if (timer.due <= to) timer,
      ];
      if (due.isEmpty) break;
      due.sort(
        (a, b) => a.due == b.due
            ? a.order.compareTo(b.order)
            : a.due.compareTo(b.due),
      );
      final next = due.first;
      _timers.remove(next);
      if (next.due > _now) _now = next.due;
      next.fire();
    }
    if (to > _now) _now = to;
  }

  /// Moves the clock on by [step].
  void advance(Duration step) => advanceTo(_now + step);
}

final class _FakeTimer implements WatchTimer {
  _FakeTimer(this._time, this.due, this.order, this.fire);

  final FakeWatchTime _time;
  final Duration due;
  final int order;
  final void Function() fire;

  @override
  void cancel() => _time._timers.remove(this);
}

/// One batch read the store saw: when it started and ended on the process
/// clock, and its sessions.
typedef BatchRead = ({Duration started, Duration ended, List<int> ids});

/// A [StreamCheckStore] over the real one whose reads and touches take
/// scripted time on a [FakeWatchTime], and can fail, hang or be held.
final class ScriptedCheckStore implements StreamCheckStore {
  /// A store over [inner] on [time].
  ScriptedCheckStore(this.inner, this.time);

  /// The database store.
  final StreamCheckStore inner;

  /// The process clock the steps take time on.
  final FakeWatchTime time;

  /// How long each read takes.
  Duration Function(List<int> ids) readTakes = (_) => Duration.zero;

  /// How long each touch takes.
  Duration Function(List<int> ids) touchTakes = (_) => Duration.zero;

  /// Whether reads fail with a database error.
  var failReads = false;

  /// Whether reads never finish, as when every connection is held.
  var hangReads = false;

  /// Whether every session read counts as due for a touch.
  var allDue = false;

  /// Every read, in order.
  final reads = <BatchRead>[];

  /// Every touch's sessions, in order.
  final touches = <List<int>>[];

  Completer<void>? _armed;
  Completer<void>? _hold;
  Completer<void>? _held;

  /// Holds the next read's result until [release]; the returned future
  /// completes once that read has finished in the database.
  Future<void> holdNext() {
    _armed = _hold = Completer<void>();
    return (_held = Completer<void>()).future;
  }

  /// Lets the held read return.
  void release() => _hold!.complete();

  @override
  Future<TxResult<StreamCheckRead>> read(
    List<int> sessionIds,
    Duration limit,
  ) async {
    final started = time.now();
    if (hangReads) return Completer<TxResult<StreamCheckRead>>().future;
    final result = failReads
        ? TxRolledBack<StreamCheckRead>(StateError('stream check failed'))
        : await inner.read(sessionIds, limit);
    if (_armed case final hold?) {
      _armed = null;
      _held!.complete();
      await hold.future;
    }
    time.advance(readTakes(sessionIds));
    reads.add((started: started, ended: time.now(), ids: sessionIds));
    return switch (result) {
      TxCommitted(value: StreamVerdicts(:final verdicts)) when allDue =>
        TxCommitted(
          StreamVerdicts({
            for (final MapEntry(:key, :value) in verdicts.entries)
              key: (live: value.live, role: value.role, due: true),
          }),
        ),
      _ => result,
    };
  }

  @override
  Future<TxResult<int>> touch(List<int> sessionIds, Duration limit) async {
    touches.add(sessionIds);
    final result = await inner.touch(sessionIds, limit);
    time.advance(touchTakes(sessionIds));
    return result;
  }

  /// The reads that covered [sessionId].
  List<BatchRead> readsOf(int sessionId) => [
    for (final read in reads)
      if (read.ids.contains(sessionId)) read,
  ];
}

/// One open stream of the bench: what reached its listener and when.
final class OpenStream {
  OpenStream._(this.sessionId);

  /// The stream's session.
  final int sessionId;

  /// The source the method would return.
  final source = StreamController<int>(sync: true);

  /// The events delivered, in order.
  final events = <int>[];

  /// The error that ended the stream, if any.
  Object? error;

  /// When [error] arrived on the process clock.
  Duration? endedAt;

  /// Whether the stream is done.
  var done = false;

  late final StreamSubscription<int> subscription;

  /// Whether the stream ended with [AccessRefused] for [reason].
  bool refused(AccessRefusedReason reason) =>
      error is AccessRefused && (error! as AccessRefused).reason == reason;

  /// Whether the stream ended with [AccessUnavailable] for [reason].
  bool unavailable(AccessUnavailableReason reason) =>
      error is AccessUnavailable &&
      (error! as AccessUnavailable).reason == reason;
}

/// Takes a place on [watch] for [sessionId] and listens to a guarded
/// wake-up stream whose opening read began at [openedAt] (now by default).
OpenStream openStream(
  SessionWatch watch,
  int personId,
  int sessionId, {
  Duration? openedAt,
}) {
  final open = OpenStream._(sessionId);
  final place = watch.take(sessionId);
  expect(place, isNotNull, reason: 'no place for session $sessionId');
  open.subscription = watch
      .guard(
        open.source.stream,
        place: place!,
        personId: personId,
        method: wakeUpMethod,
        openedAt: openedAt ?? watch.time.now(),
      )
      .listen(
        open.events.add,
        onError: (Object error) {
          open.error = error;
          open.endedAt = watch.time.now();
        },
        onDone: () => open.done = true,
      );
  return open;
}

/// The rules of the access table.
AccessRule? tableRule(String method) => methodAccess[method];

/// Stream-watch helpers over a [SignInBench].
extension StreamWatchBench on SignInBench {
  /// Inserts [count] live sessions of [personId] at the bench clock and
  /// returns their ids in order.
  Future<List<int>> seedSessions(int personId, int count) async {
    final rows = await session.db.unsafeQuery(
      '''
      INSERT INTO person_session ("personId","tokenDigest","handle",
        "createdAt","lastUsedAt","browser")
      SELECT @person, sha256(convert_to('bench-token-' || g, 'UTF8')),
        sha256(convert_to('bench-handle-' || g, 'UTF8')),
        correlia_now() AT TIME ZONE 'UTC', correlia_now() AT TIME ZONE 'UTC',
        'Other on Other'
      FROM generate_series(1, @count) g
      RETURNING id
      ''',
      parameters: QueryParameters.named({'person': personId, 'count': count}),
    );
    return [for (final row in rows) row[0]! as int]..sort();
  }

  /// Ends [sessionId] as another process's sign-out would, with
  /// [reason].
  Future<void> endSessionElsewhere(
    int personId,
    int sessionId, {
    String reason = 'signed out',
  }) async {
    final result = await transact()<List<int>>(
      (tx) => endSessions(
        tx,
        personId: personId,
        sessionId: sessionId,
        reason: reason,
        actor: 'person:$personId',
      ),
    );
    expect(result, isA<TxCommitted<List<int>>>());
  }
}
