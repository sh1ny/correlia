import 'dart:async';

import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import '../runtime/process_options.dart';
import '../runtime/subsystem.dart';
import 'feed_cursor.dart';

/// Polls for newly readable activity while local stream subscribers exist.
final class FeedWatermarkSubsystem extends Subsystem {
  /// Creates a poller with its own sessions and an injectable interval.
  ///
  /// [elapsed] is a time that only moves forward, by default from a stopwatch.
  FeedWatermarkSubsystem({
    required this.openSession,
    required this.log,
    this.pollInterval = const Duration(milliseconds: 500),
    this.onPoll,
    Duration Function()? elapsed,
  }) : _elapsed = elapsed ?? _runningTime();

  static Duration Function() _runningTime() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  final Duration Function() _elapsed;

  /// Opens an independent database session.
  final Future<Session> Function() openSession;

  /// Receives failure and long-held watermark warnings.
  final void Function(String) log;

  /// The interval between polls.
  final Duration pollInterval;

  /// Called after a successful poll, for deterministic tests.
  final void Function()? onPoll;

  final Set<LiveAccess> _subscribers = {};
  Timer? _timer;
  Future<void>? _inFlight;
  FeedCursor? _last;
  DateTime? _heldSince;
  bool _warned = false;
  bool _failed = false;
  bool _stopped = true;

  @override
  String get name => 'feed-watermark';
  @override
  Set<ProcessRole> get roles => const {ProcessRole.api, ProcessRole.all};

  @override
  Future<void> start() async {
    _stopped = false;
    _schedule(Duration.zero);
  }

  /// Subscribes to coalesced wake-ups for as long as [check] keeps succeeding.
  ///
  /// [check] throws when the caller may no longer listen. The stream then
  /// reports that error and ends. See [LiveAccess] for the time limits.
  Stream<FeedWakeUp> wakeUps({required Future<void> Function() check}) {
    late final LiveAccess subscriber;
    return (subscriber = LiveAccess(
      check: check,
      elapsed: _elapsed,
      onOpen: () => _subscribers.add(subscriber),
      onAdmitted: () => _schedule(Duration.zero),
      onEnd: () {
        _subscribers.remove(subscriber);
        if (!_wanted) {
          _timer?.cancel();
          _timer = null;
          _last = null;
          _heldSince = null;
          _warned = false;
        }
      },
    )).stream;
  }

  /// Whether to read the feed. A caller still being checked is no reason to.
  bool get _wanted => _subscribers.any((subscriber) => subscriber.admitted);

  void _schedule(Duration delay) {
    if (_stopped || !_wanted || _timer != null || _inFlight != null) return;
    _timer = Timer(delay, () {
      _timer = null;
      final running = _poll();
      _inFlight = running;
      unawaited(
        running.whenComplete(() {
          _inFlight = null;
          _schedule(pollInterval);
        }),
      );
    });
  }

  Future<void> _poll() async {
    Session? session;
    try {
      session = await openSession();
      final water = await session.db.unsafeQuery(
        'SELECT pg_snapshot_xmin(pg_current_snapshot())::text',
        timeoutInSeconds: 2,
      );
      final watermark = water.single[0] as String;
      final rows = await session.db.unsafeQuery(
        '''
SELECT (SELECT txid::text FROM activity WHERE txid < CAST(@watermark AS xid8) ORDER BY txid DESC, id DESC LIMIT 1) AS tx,
       (SELECT id::text FROM activity WHERE txid < CAST(@watermark AS xid8) ORDER BY txid DESC, id DESC LIMIT 1) AS id,
       EXISTS(SELECT 1 FROM activity WHERE txid >= CAST(@watermark AS xid8)) AS held
''',
        parameters: QueryParameters.named({'watermark': watermark}),
        timeoutInSeconds: 2,
      );
      final row = rows.single.toColumnMap();
      final tx = row['tx'] as String?;
      final current = tx == null
          ? null
          : FeedCursor(BigInt.parse(tx), BigInt.parse(row['id'] as String));
      final previous = _last;
      if (current != null &&
          (previous == null ||
              current.txid > previous.txid ||
              (current.txid == previous.txid && current.id > previous.id))) {
        _last = current;
        for (final subscriber in _subscribers.toList()) {
          subscriber.wake();
        }
      }
      if (row['held'] as bool) {
        _heldSince ??= DateTime.now();
        if (!_warned &&
            DateTime.now().difference(_heldSince!) >=
                const Duration(seconds: 30)) {
          log('feed watermark held back for more than 30 seconds');
          _warned = true;
        }
      } else {
        _heldSince = null;
        _warned = false;
      }
      _failed = false;
      onPoll?.call();
    } catch (error) {
      if (!_failed) log('feed watermark poll failed: $error');
      _failed = true;
    } finally {
      await session?.close();
    }
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
    await _inFlight;
    for (final subscriber in _subscribers.toList()) {
      subscriber.end();
    }
  }
}

/// One wake-up stream that ends when its caller loses access.
///
/// Serverpod ends the stream of a revoked session at once, but that message can
/// get lost and never comes for an expired one. So the access is checked when
/// the stream opens and every [renewAfter] from then on. No wake-up passes
/// before the first success or while a later check is due. The stream ends at
/// the first failure, and at the latest [limit] after the start of the last
/// check that succeeded, even if the next one never answers.
final class LiveAccess {
  /// Calls [onOpen] when someone listens, [onAdmitted] once when the first check
  /// has succeeded, and [onEnd] once when the stream ends.
  LiveAccess({
    required this._check,
    required this._elapsed,
    required this._onOpen,
    required this._onAdmitted,
    required this._onEnd,
  });

  /// The age at which a successful check has to be repeated.
  static const renewAfter = Duration(seconds: 30);

  /// The longest a stream lives on one successful check.
  static const limit = Duration(seconds: 60);

  final Future<void> Function() _check;
  final Duration Function() _elapsed;
  final void Function() _onOpen;
  final void Function() _onAdmitted;
  final void Function() _onEnd;

  late final _controller = StreamController<FeedWakeUp>(
    sync: true,
    onListen: () {
      _provenAt = _elapsed();
      _onOpen();
      _advance();
    },
    onResume: _advance,
    onCancel: _close,
  );

  /// When the last successful check started, or the stream was opened.
  late Duration _provenAt;
  Timer? _timer;
  bool _admitted = false;
  bool _checking = false;
  bool _owed = false;
  bool _ended = false;

  /// Whether a check has succeeded since the stream opened.
  bool get admitted => _admitted;

  /// The wake-ups. Several that could not be delivered arrive as one.
  Stream<FeedWakeUp> get stream => _controller.stream;

  /// Delivers a wake-up as soon as the listener and the access allow it.
  void wake() {
    _owed = true;
    _advance();
  }

  /// Ends the stream, reporting [error] if there is one.
  void end([Object? error, StackTrace? stackTrace]) {
    if (_ended) return;
    _close();
    if (error != null) _controller.addError(error, stackTrace);
    unawaited(_controller.close());
  }

  void _advance() {
    if (_ended) return;
    final age = _elapsed() - _provenAt;
    if (age >= limit) return end();
    final current = _admitted && age < renewAfter;
    _timer?.cancel();
    _timer = Timer((current ? renewAfter : limit) - age, _advance);
    if (!current) {
      if (!_checking) unawaited(_renew());
    } else if (_owed && !_controller.isPaused) {
      _owed = false;
      _controller.add(FeedWakeUp());
    }
  }

  Future<void> _renew() async {
    _checking = true;
    final started = _elapsed();
    try {
      await _check();
    } catch (error, stackTrace) {
      return end(error, stackTrace);
    }
    _checking = false;
    // An answer that comes too late proves nothing about now.
    if (_elapsed() - _provenAt < limit) {
      _provenAt = started;
      if (!_admitted) {
        _admitted = true;
        _onAdmitted();
      }
    }
    _advance();
  }

  void _close() {
    if (_ended) return;
    _ended = true;
    _timer?.cancel();
    _onEnd();
  }
}
