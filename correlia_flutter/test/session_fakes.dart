import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/console_session.dart';

/// Browser storage shared by the tabs of one origin.
///
/// Each tab gets its own [FakeTabStorage]; a write in one tab reaches the
/// others as a change event, as the browser's storage event does.
final class FakeOrigin {
  final values = <String, String>{};
  final tabs = <FakeTabStorage>[];

  /// Every write and removal, as `write:<key>` or `remove:<key>`.
  final changes = <String>[];

  /// When true, every read and write throws.
  bool blocked = false;

  /// When true, writes throw but reads work.
  bool refuseWrites = false;

  FakeTabStorage tab() {
    final tab = FakeTabStorage._(this);
    tabs.add(tab);
    return tab;
  }

  void _changed(FakeTabStorage from, String key) {
    for (final tab in tabs) {
      if (tab != from && !tab.dropEvents) tab._events.add(key);
    }
  }
}

final class FakeTabStorage implements ConsoleStorage {
  FakeTabStorage._(this.origin);
  final FakeOrigin origin;
  final _events = StreamController<String?>.broadcast(sync: true);

  /// When true, this tab misses the storage events of other tabs.
  bool dropEvents = false;

  void _check() {
    if (origin.blocked) throw StateError('storage blocked');
  }

  @override
  String? read(String key) {
    _check();
    return origin.values[key];
  }

  @override
  void write(String key, String value) {
    _check();
    if (origin.refuseWrites) throw StateError('quota');
    origin.values[key] = value;
    origin.changes.add('write:$key');
    origin._changed(this, key);
  }

  @override
  void remove(String key) {
    _check();
    if (origin.refuseWrites) throw StateError('quota');
    // As in a browser, removing an absent key changes nothing and fires no
    // storage event.
    if (origin.values.remove(key) == null) return;
    origin.changes.add('remove:$key');
    origin._changed(this, key);
  }

  @override
  List<String> keys() {
    _check();
    return origin.values.keys.toList();
  }

  @override
  Stream<String?> get changes => _events.stream;

  /// Delivers the storage event for [key] now, as a late browser event.
  void deliver(String key) => _events.add(key);
}

/// One sign-out request the fake received.
final class SignOutCall {
  SignOutCall(this.handle, this.installation, this.abort);
  final String handle;
  final String installation;
  final Future<void> abort;
  final reply = Completer<SignOutOutcome>();
  bool aborted = false;
}

final class FakeSessionApi implements SessionApi {
  final whoAmICalls = <Completer<SignedInPerson>>[];
  final signOuts = <SignOutCall>[];
  final addressFetches = <({Completer<void> reply, Future<void> abort})>[];
  int closedStreams = 0;

  /// The order of requests, for order assertions.
  final log = <String>[];

  /// Runs as each sign-out request enters the API, before it is recorded:
  /// what storage holds then is what the request was sent after.
  void Function(String handle)? onSignOut;

  @override
  Future<SignedInPerson> whoAmI() {
    log.add('whoAmI');
    final call = Completer<SignedInPerson>();
    whoAmICalls.add(call);
    return call.future;
  }

  @override
  Future<SignOutOutcome> signOut(
    String handle,
    String installation, {
    required Future<void> abort,
  }) {
    onSignOut?.call(handle);
    log.add('signOut:$handle');
    final call = SignOutCall(handle, installation, abort);
    signOuts.add(call);
    unawaited(abort.then((_) => call.aborted = true));
    return call.reply.future;
  }

  @override
  Future<void> closeStreams() async {
    closedStreams++;
    log.add('closeStreams');
  }

  @override
  Future<void> refreshAddress({required Future<void> abort}) {
    log.add('refreshAddress');
    final reply = Completer<void>();
    addressFetches.add((reply: reply, abort: abort));
    return reply.future;
  }

  /// Answers the oldest open whoAmI with [person].
  void answerWho(SignedInPerson person) =>
      whoAmICalls.firstWhere((call) => !call.isCompleted).complete(person);

  /// Fails the oldest open whoAmI with [error].
  void failWho(Object error) =>
      whoAmICalls.firstWhere((call) => !call.isCompleted).completeError(error);

  int get openWho => whoAmICalls.where((call) => !call.isCompleted).length;

  Iterable<SignOutCall> get openSignOuts =>
      signOuts.where((call) => !call.reply.isCompleted && !call.aborted);
}

SignedInPerson personWith(String handle, {int id = 7, String role = 'admin'}) =>
    SignedInPerson(
      personId: id,
      email: 'ada@example.org',
      role: role,
      sessionHandle: handle,
      installationId: '0123456789abcdef0123456789abcdef',
    );

/// A clock whose timers fire only when the test moves time forward.
final class FakeClock {
  FakeClock(this.now);
  DateTime now;
  final _timers = <_ClockTimer>[];

  DateTime call() => now;

  Timer timer(Duration delay, void Function() callback) {
    final timer = _ClockTimer(now.add(delay), callback);
    _timers.add(timer);
    return timer;
  }

  /// Active timers, by delay from now.
  List<Duration> get pending => [
    for (final timer in _timers)
      if (timer.isActive) timer.due.difference(now),
  ];

  /// Moves time forward by [step], firing due timers in due order. After
  /// each timer it lets queued work run: [settle] in a widget test is the
  /// tester's pump.
  Future<void> advance(
    Duration step, {
    Future<void> Function() settle = _queued,
  }) async {
    final end = now.add(step);
    while (true) {
      final due =
          _timers.where((t) => t.isActive && !t.due.isAfter(end)).toList()
            ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final next = due.first;
      if (next.due.isAfter(now)) now = next.due;
      next.fire();
      await settle();
    }
    now = end;
    await settle();
  }

  static Future<void> _queued() => Future<void>(() {});
}

final class _ClockTimer implements Timer {
  _ClockTimer(this.due, this.callback);
  final DateTime due;
  final void Function() callback;
  bool _active = true;
  int _tick = 0;
  @override
  bool get isActive => _active;
  @override
  int get tick => _tick;
  @override
  void cancel() => _active = false;
  void fire() {
    if (!_active) return;
    _active = false;
    _tick++;
    callback();
  }
}
