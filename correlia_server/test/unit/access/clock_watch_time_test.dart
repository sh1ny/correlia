import 'dart:async';

import 'package:correlia_server/src/access/session_watch.dart'
    show ClockWatchTime;
import 'package:test/test.dart';

/// A timer the test fires by hand.
final class _Timer implements Timer {
  _Timer(this.duration, this.callback);

  final Duration duration;
  final void Function() callback;
  var cancelled = false;

  @override
  void cancel() => cancelled = true;

  @override
  bool get isActive => !cancelled;

  @override
  int get tick => 0;
}

/// The one-shot timers made inside [run], which the test fires by hand.
final class _Timers {
  final pending = <_Timer>[];

  /// Runs [body] in a zone whose one-shot timers land in [pending].
  R run<R>(R Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, callback) {
        final timer = _Timer(duration, () => zone.run(callback));
        pending.add(timer);
        return timer;
      },
    ),
  );

  /// Fires the oldest pending timer, as if its real wait had passed.
  void fireNext() => pending.removeAt(0).callback();
}

void main() {
  group('ClockWatchTime', () {
    test('a timer fires after its real wait by default', () {
      final timers = _Timers();
      const clock = Duration.zero;
      final time = ClockWatchTime(() => clock);
      var fired = 0;
      timers.run(() => time.at(const Duration(seconds: 2), () => fired++));
      expect(timers.pending.single.duration, const Duration(seconds: 2));

      timers.fireNext();

      expect(fired, 1);
      expect(timers.pending, isEmpty);
    });

    test('a timer that follows a stopped clock waits until it reaches due', () {
      final timers = _Timers();
      var clock = Duration.zero;
      final time = ClockWatchTime(() => clock, followsClock: true);
      var fired = 0;
      timers.run(() => time.at(const Duration(seconds: 2), () => fired++));

      // The real wait passes while the clock stands still.
      timers.fireNext();
      expect(fired, 0);
      expect(timers.pending.single.duration, const Duration(seconds: 2));

      clock = const Duration(seconds: 1);
      timers.fireNext();
      expect(fired, 0);
      expect(timers.pending.single.duration, const Duration(seconds: 1));

      clock = const Duration(seconds: 2);
      timers.fireNext();
      expect(fired, 1);
      expect(timers.pending, isEmpty);
    });

    test('a cancelled timer that follows the clock does not fire', () {
      final timers = _Timers();
      const clock = Duration.zero;
      final time = ClockWatchTime(() => clock, followsClock: true);
      var fired = 0;
      final timer = timers.run(
        () => time.at(const Duration(seconds: 2), () => fired++),
      );
      timers.fireNext();

      timer.cancel();

      expect(timers.pending.single.cancelled, isTrue);
      expect(fired, 0);
    });
  });
}
