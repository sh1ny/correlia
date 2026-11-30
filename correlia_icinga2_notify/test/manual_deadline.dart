import 'dart:async';

/// Holds the sender's timer until the test fires it or the sender cancels it.
final class ManualDeadline implements Timer {
  ManualDeadline(this.duration);

  final Duration duration;
  void Function()? _callback;
  bool _captured = false;
  int _tick = 0;

  T hold<T>(T Function() run) => runZoned(
    run,
    zoneSpecification: ZoneSpecification(
      createTimer: (_, parent, zone, delay, callback) {
        if (delay != duration || _captured) {
          return parent.createTimer(zone, delay, callback);
        }
        _captured = true;
        _callback = callback;
        return this;
      },
    ),
  );

  void fire() {
    final callback = _callback!;
    _callback = null;
    _tick = 1;
    callback();
  }

  @override
  bool get isActive => _callback != null;

  @override
  int get tick => _tick;

  @override
  void cancel() => _callback = null;
}
