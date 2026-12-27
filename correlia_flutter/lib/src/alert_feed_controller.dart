import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart';

import 'console_api.dart';
import 'console_connection.dart';
import 'console_source_ids.dart';

/// Creates a cancellable one-shot timer, injectable for deterministic tests.
typedef TimerFactory = Timer Function(Duration delay, void Function() callback);

/// Follows durable changes with serialized reads and version tombstones.
final class AlertFeedController extends ChangeNotifier {
  AlertFeedController({
    required this._api,
    DateTime Function()? clock,
    TimerFactory? timerFactory,
    ValueNotifier<ConsoleStop?>? access,
    this._recheck,
    this._accepts,
    ConsoleSourceIds? sourceIds,
  }) : clock = clock ?? DateTime.now,
       sourceIds = sourceIds ?? ConsoleSourceIds(),
       _ownsSourceIds = sourceIds == null,
       _timerFactory = timerFactory ?? Timer.new,
       _access = access ?? ValueNotifier(null),
       _ownsAccess = access == null {
    _access.addListener(_accessChanged);
  }

  static const snapshotLimit = 500;
  final ConsoleApi _api;
  final DateTime Function() clock;
  final TimerFactory _timerFactory;
  final _alerts = <int, AlertView>{};
  final _tombstones = <int, int>{};
  StreamSubscription<FeedWakeUp>? _subscription;
  Timer? _safety;
  Timer? _retry;
  Timer? _delay;
  int _streamGeneration = 0;
  final ValueNotifier<ConsoleStop?> _access;

  /// Asks who is signed in before a broken stream is opened again.
  final Future<void> Function()? _recheck;

  /// Whether a reply with this access stamp may change the list.
  final bool Function(String stamp)? _accepts;
  final bool _ownsAccess;
  final bool _ownsSourceIds;

  /// Source presentation shared with the incident list for this page.
  final ConsoleSourceIds sourceIds;

  DateTime? lastRead;
  DateTime? _heldSince;
  Duration? retryDelay;
  ConsolePhase _phase = ConsolePhase.loading;

  /// The current connection state.
  ConsolePhase get phase => _phase;

  /// Whether this alert list has had a quiet held-back episode.
  bool get heldDelay {
    final since = _heldSince;
    final read = lastRead;
    return _phase == ConsolePhase.live &&
        since != null &&
        read != null &&
        read.difference(since) >= const Duration(seconds: 30);
  }

  Future<void>? _flight;
  bool _started = false;
  bool _disposed = false;
  bool _pullAgain = false;
  bool _snapshotRequired = true;
  bool _streamFailed = false;
  bool _disconnected = false;
  int _generation = 0;
  int _retryAttempt = 0;
  int _omittedCount = 0;
  String? _cursor;

  /// The last successfully applied feed position.
  String? get cursor => _cursor;
  bool get disconnected => _disconnected;
  int get omittedCount => _omittedCount;
  bool get partial => _omittedCount > 0 || _alerts.length > snapshotLimit;

  /// The firing alerts by severity and newest firing, with unknown times last.
  List<AlertView> get alerts => _alerts.values.toList()
    ..sort((a, b) {
      final severity = _rank(a.severity).compareTo(_rank(b.severity));
      if (severity != 0) return severity;
      final aTime = a.firingSince;
      final bTime = b.firingSince;
      if (aTime == null) {
        return bTime == null ? a.id.compareTo(b.id) : 1;
      }
      if (bTime == null) return -1;
      final time = bTime.compareTo(aTime);
      return time == 0 ? a.id.compareTo(b.id) : time;
    });

  static int _rank(String severity) => switch (severity) {
    'critical' => 0,
    'error' => 1,
    'warning' => 2,
    'unknown' => 3,
    'info' => 4,
    _ => 3,
  };

  bool get _enabled => !_disposed && _access.value == null;

  /// Starts the snapshot handover and safety pull once.
  Future<void> start() {
    if (_started || _disposed) return _flight ?? Future.value();
    _started = true;
    _openStream();
    _scheduleSafety();
    _armDelay();
    return pull();
  }

  void _scheduleSafety() {
    _safety = _timerFactory(const Duration(seconds: 10), () {
      if (!_enabled) return;
      if (partial) _snapshotRequired = true;
      if (!_disconnected) unawaited(pull());
      _scheduleSafety();
      notifyListeners();
    });
  }

  void _openStream() {
    final generation = ++_streamGeneration;
    bool current() => _enabled && generation == _streamGeneration;
    _streamFailed = false;
    try {
      _subscription = _api.wakeUps().listen(
        (_) {
          if (!current()) return;
          if (_phase == ConsolePhase.reconnecting) {
            _phase = ConsolePhase.catchingUp;
            notifyListeners();
          }
          if (_phase != ConsolePhase.offline) unawaited(pull());
        },
        onError: (Object error, StackTrace stack) {
          if (!current()) return;
          if (!_stopFor(error)) _lostStream();
        },
        onDone: () {
          if (current()) _lostStream();
        },
      );
    } catch (error) {
      if (!_stopFor(error)) _lostStream();
    }
  }

  /// Stops both lists when [error] says that the reader may not go on.
  bool _stopFor(Object error) {
    final stop = consoleStop(error);
    if (stop != null) _access.value = stop;
    return stop != null;
  }

  void _lostStream() {
    if (!_enabled) return;
    _streamFailed = true;
    _generation++;
    _markDisconnected();
  }

  void _markDisconnected() {
    if (!_enabled) return;
    _disconnected = true;
    _phase = ConsolePhase.offline;
    _heldSince = null;
    _delay?.cancel();
    if (_retry?.isActive ?? false) {
      notifyListeners();
      return;
    }
    final delay = retryDelay = consoleBackoff(_retryAttempt++);
    notifyListeners();
    _retry = _timerFactory(delay, () async {
      if (!_enabled) return;
      _phase = ConsolePhase.reconnecting;
      notifyListeners();
      if (_streamFailed) {
        if (_recheck case final recheck?) {
          try {
            await recheck();
          } catch (error) {
            if (!_enabled) return;
            if (!_stopFor(error)) _lostStream();
            return;
          }
          if (!_enabled) return;
        }
        final old = _subscription;
        _subscription = null;
        if (old != null) unawaited(old.cancel());
        _openStream();
        if (!_enabled || _phase == ConsolePhase.offline) return;
      }
      unawaited(pull());
    });
  }

  void _armDelay() {
    _delay?.cancel();
    _delay = _timerFactory(const Duration(seconds: 30), () {
      if (!_enabled || _disconnected || _phase == ConsolePhase.error) {
        return;
      }
      if (lastRead != null) {
        _phase = ConsolePhase.delayed;
        notifyListeners();
      }
    });
  }

  void _accessChanged() {
    if (_enabled || _disposed) return;
    _generation++;
    _streamGeneration++;
    _alerts.clear();
    _tombstones.clear();
    sourceIds.clearSeen();
    _cursor = null;
    _omittedCount = 0;
    lastRead = null;
    _heldSince = null;
    _retryAttempt = 0;
    retryDelay = null;
    _disconnected = false;
    _snapshotRequired = true;
    _pullAgain = false;
    _phase = ConsolePhase.denied;
    _safety?.cancel();
    _retry?.cancel();
    _delay?.cancel();
    final old = _subscription;
    _subscription = null;
    if (old != null) unawaited(old.cancel());
    notifyListeners();
  }

  /// Coalesces wake-ups while keeping at most one snapshot or feed in flight.
  Future<void> pull() {
    if (!_enabled) return Future.value();
    _pullAgain = true;
    return _flight ??= _drain().whenComplete(() {
      _flight = null;
      if (_pullAgain && _enabled) unawaited(pull());
    });
  }

  Future<void> _drain() async {
    while (_pullAgain && _enabled) {
      _pullAgain = false;
      final generation = _generation;
      final snapshotNeeded = _snapshotRequired;
      try {
        if (snapshotNeeded) {
          final snapshot = await _api.snapshot();
          if (_disposed || generation != _generation) return;
          if (!_accepted(snapshot.accessStamp)) return;
          _alerts.clear();
          _tombstones.clear();
          for (final alert in snapshot.alerts) {
            _apply(alert);
          }
          _cursor = snapshot.cursor;
          _omittedCount = snapshot.omittedCount;
          _snapshotRequired = false;
          _heldSince = null;
        } else {
          final response = await _api.feed(_cursor!, 200);
          if (_disposed || generation != _generation) return;
          if (!_accepted(response.accessStamp)) return;
          var changed = false;
          for (final alert in response.alerts) {
            if (_apply(alert)) changed = true;
          }
          if (response.heldBack && !changed) {
            _heldSince ??= clock();
          } else {
            _heldSince = null;
          }
          _cursor = response.nextCursor;
          _pullAgain |= response.more;
        }
        if (!_streamFailed) {
          _disconnected = false;
          _retryAttempt = 0;
          _retry?.cancel();
          retryDelay = null;
          final recovering =
              _phase == ConsolePhase.reconnecting ||
              _phase == ConsolePhase.catchingUp;
          _phase = recovering && _pullAgain
              ? ConsolePhase.catchingUp
              : ConsolePhase.live;
        }
        lastRead = clock();
        _armDelay();
        notifyListeners();
      } catch (error) {
        if (!_enabled || generation != _generation) return;
        _pullAgain = false;
        if (error is InvalidCursorException && !snapshotNeeded) {
          _snapshotRequired = true;
          _pullAgain = true;
          if (_phase == ConsolePhase.reconnecting) {
            _phase = ConsolePhase.catchingUp;
            notifyListeners();
          }
        } else if (_stopFor(error)) {
          return;
        } else if (consoleOffline(error)) {
          _markDisconnected();
        } else {
          _phase = ConsolePhase.error;
          _disconnected = false;
          _delay?.cancel();
          _heldSince = null;
          retryDelay = const Duration(seconds: 10);
          notifyListeners();
        }
      }
    }
  }

  bool _accepted(String stamp) => _accepts?.call(stamp) ?? true;

  bool _apply(AlertView alert) {
    final previous = _alerts[alert.id];
    final known = previous?.version ?? _tombstones[alert.id] ?? -1;
    if (alert.version <= known) return false;
    sourceIds.remember(alert.sourceInstance);
    if (alert.status == 'resolved') {
      _alerts.remove(alert.id);
      _tombstones.remove(alert.id);
      _tombstones[alert.id] = alert.version;
      if (_tombstones.length > 10000) {
        _tombstones.remove(_tombstones.keys.first);
      }
    } else {
      _tombstones.remove(alert.id);
      _alerts[alert.id] = alert;
    }
    return previous != null || alert.status != 'resolved';
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _safety?.cancel();
    _retry?.cancel();
    _delay?.cancel();
    _access.removeListener(_accessChanged);
    if (_ownsAccess) _access.dispose();
    if (_ownsSourceIds) sourceIds.dispose();
    final subscription = _subscription;
    if (subscription != null) unawaited(subscription.cancel());
    super.dispose();
  }
}
