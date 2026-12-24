import 'dart:async';

import 'package:correlia_server/src/feed/feed_watermark_subsystem.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:serverpod/serverpod.dart' show Session;
import 'package:test/test.dart';

/// Time that moves only when a test says so.
final class _Time {
  Duration now = Duration.zero;
  final _timers = <_FakeTimer>{};

  int get running => _timers.length;

  /// Runs [body] with timers that follow [now].
  T run<T>(T Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (_, _, zone, duration, callback) {
        final timer = _FakeTimer(this, now + duration, callback);
        _timers.add(timer);
        return timer;
      },
    ),
  );

  /// Moves [by] on and runs what falls due on the way.
  Future<void> pass(Duration by) async {
    final until = now + by;
    await pumpEventQueue();
    while (true) {
      final due = _timers.where((t) => t.at <= until).toList()
        ..sort((a, b) => a.at.compareTo(b.at));
      if (due.isEmpty) break;
      if (due.first.at > now) now = due.first.at;
      _timers.remove(due.first);
      due.first.callback();
      await pumpEventQueue();
    }
    now = until;
  }
}

final class _FakeTimer implements Timer {
  _FakeTimer(this._time, this.at, this.callback);

  final _Time _time;
  final Duration at;
  final void Function() callback;

  @override
  void cancel() => _time._timers.remove(this);

  @override
  bool get isActive => _time._timers.contains(this);

  @override
  int get tick => 0;
}

/// One open stream whose access checks the test answers.
final class _Caller {
  _Caller() {
    time.run(() {
      access = LiveAccess(
        check: () {
          final answer = Completer<void>();
          checks.add(answer);
          startedAt.add(time.now);
          if (automatic) answer.complete();
          return answer.future;
        },
        elapsed: () => time.now,
        onOpen: () {},
        onAdmitted: () {},
        onEnd: () => ends++,
      );
      subscription = access.stream.listen(
        (_) => wakes++,
        onError: errors.add,
        onDone: () => done = true,
      );
    });
  }

  final time = _Time();
  final checks = <Completer<void>>[];
  final startedAt = <Duration>[];
  final errors = <Object>[];
  late final LiveAccess access;
  late final StreamSubscription<FeedWakeUp> subscription;

  /// Whether a check succeeds at once.
  bool automatic = false;
  int wakes = 0;
  int ends = 0;
  bool done = false;

  /// Announces something new in the feed.
  void wake() => time.run(access.wake);

  /// Listens again after a pause.
  void resume() => time.run(subscription.resume);

  /// Answers the last check with success and waits until it has arrived.
  Future<void> admit() async {
    checks.last.complete();
    await pumpEventQueue();
  }

  /// Expects the stream to be over, with nothing left running.
  Future<void> expectOver({required int wakesSoFar}) async {
    final asked = checks.length;
    wake();
    await time.pass(const Duration(minutes: 5));
    expect(wakes, wakesSoFar);
    expect(checks, hasLength(asked), reason: 'no query after the end');
    expect(ends, 1);
    expect(time.running, 0);
  }
}

const _second = Duration(seconds: 1);

void main() {
  test('nothing is sent before the first check succeeds', () async {
    final caller = _Caller();
    caller
      ..wake()
      ..wake();
    await caller.time.pass(_second * 29);
    expect((caller.wakes, caller.checks.length), (0, 1));
    await caller.admit();
    expect(caller.wakes, 1, reason: 'wake-ups held back arrive as one');
  });

  test('an opening check that never answers ends the stream', () async {
    final caller = _Caller();
    await caller.time.pass(_second * 60);
    expect(caller.done, isTrue);
    expect(caller.errors, isEmpty);
    caller.checks.single.complete();
    await caller.expectOver(wakesSoFar: 0);
  });

  test('a refused opening reports why and sends nothing', () async {
    final caller = _Caller()..wake();
    final refusal = StateError('refused');
    caller.checks.single.completeError(refusal);
    await pumpEventQueue();
    expect(caller.done, isTrue);
    expect(caller.errors, [refusal]);
    await caller.expectOver(wakesSoFar: 0);
  });

  test('healthy quiet and busy streams continue', () async {
    for (final busy in [false, true]) {
      final caller = _Caller()..automatic = true;
      await caller.admit();
      for (var second = 1; second <= 600; second++) {
        await caller.time.pass(_second);
        if (busy) caller.wake();
      }
      await pumpEventQueue();
      expect(caller.done, isFalse);
      expect(caller.wakes, busy ? 600 : 0);
      expect(caller.startedAt, [
        for (var at = 0; at <= 600; at += 30) _second * at,
      ], reason: 'events cause no checks');
    }
  });

  test('quiet, blocked and paused streams expire', () async {
    // The person loses access right after the opening check began. The next
    // check fails, never answers, or fails while the listener is paused.
    for (final (answers, paused) in [
      (true, false),
      (false, false),
      (true, true),
      (false, true),
    ]) {
      final caller = _Caller();
      await caller.admit();
      if (paused) caller.subscription.pause();
      await caller.time.pass(_second * 30);
      expect(caller.checks, hasLength(2));
      caller.wake();
      if (answers) {
        caller.checks.last.completeError(StateError('gone'));
        await pumpEventQueue();
      } else {
        await caller.time.pass(_second * 29);
        expect(caller.ends, 0);
        await caller.time.pass(_second);
      }
      expect(caller.ends, 1);
      if (paused) caller.resume();
      await pumpEventQueue();
      expect(caller.done, isTrue);
      await caller.expectOver(wakesSoFar: 0);
    }
  });

  test('a due check holds wake-ups back until it succeeds', () async {
    final caller = _Caller();
    await caller.admit();
    await caller.time.pass(_second * 30);
    caller
      ..wake()
      ..wake();
    await caller.time.pass(_second * 20);
    expect(caller.wakes, 0);
    await caller.admit();
    expect(caller.wakes, 1);
    // The next check is due 30 seconds after this one began, not after it
    // answered.
    await caller.time.pass(_second * 10);
    expect(caller.startedAt, [Duration.zero, _second * 30, _second * 60]);
  });

  test('a slow success moves the end no further than its own start', () async {
    final caller = _Caller();
    await caller.time.pass(_second * 55);
    await caller.admit();
    expect(caller.checks, hasLength(2), reason: 'already due again');
    await caller.time.pass(_second * 5);
    expect(caller.ends, 1, reason: '60 seconds after the first check began');
    await caller.expectOver(wakesSoFar: 0);
  });

  test('nothing passes when the process slept past the limits', () async {
    for (final (slept, over) in [(45, false), (75, true)]) {
      final caller = _Caller();
      await caller.admit();
      // Time moved, but no timer has run yet.
      caller.time.now += _second * slept;
      caller.wake();
      await pumpEventQueue();
      expect((caller.wakes, caller.done), (0, over));
      expect(caller.checks, hasLength(over ? 1 : 2));
    }

    final late = _Caller();
    late.time.now += _second * 61;
    await late.admit();
    expect((late.wakes, late.done), (0, true));
  });

  test('resuming delivers one wake-up, or none after the end', () async {
    final caller = _Caller()..automatic = true;
    await caller.admit();
    caller.subscription.pause();
    caller
      ..wake()
      ..wake();
    await caller.time.pass(_second * 40);
    expect(caller.wakes, 0);
    caller.resume();
    await pumpEventQueue();
    expect(caller.wakes, 1);
  });

  test('cancelling during a check leaves nothing behind', () async {
    for (final paused in [false, true]) {
      final caller = _Caller();
      await caller.admit();
      if (paused) caller.subscription.pause();
      await caller.time.pass(_second * 30);
      await caller.subscription.cancel();
      expect((caller.ends, caller.time.running), (1, 0));
      caller.checks.last.completeError(StateError('late'));
      await caller.expectOver(wakesSoFar: 0);
    }
  });

  test('a stalled poll and another caller hold nobody up', () async {
    final time = _Time();
    final stalled = Completer<Session>();
    final feed = FeedWatermarkSubsystem(
      openSession: () => stalled.future,
      log: (_) {},
      elapsed: () => time.now,
    );
    final over = <String>[];
    void open(String name, Future<void> Function() check) => feed
        .wakeUps(check: check)
        .listen((_) {}, onError: (_) {}, onDone: () => over.add(name));
    var fails = false;
    await time.run(() async {
      await feed.start();
      open('blocked', () => Completer<void>().future);
      open('removed', () async => fails ? throw StateError('gone') : null);
      open('healthy', () async {});
    });
    await time.pass(_second * 29);
    fails = true;
    await time.pass(_second);
    expect(over, ['removed']);
    await time.pass(_second * 30);
    expect(over, ['removed', 'blocked']);

    // Shutdown ends the rest.
    final stopped = feed.stop();
    stalled.completeError(StateError('closed'));
    await stopped;
    await pumpEventQueue();
    expect(over, ['removed', 'blocked', 'healthy']);
    expect(time.running, 0);
  });

  test('the feed is read only for a caller who was let in', () async {
    final time = _Time();
    var reads = 0;
    final feed = FeedWatermarkSubsystem(
      openSession: () async {
        reads++;
        throw StateError('no database in this test');
      },
      log: (_) {},
      elapsed: () => time.now,
    );
    final refused = Completer<void>();
    final allowed = Completer<void>();
    final subscriptions = <StreamSubscription<FeedWakeUp>>[];
    await time.run(() async {
      await feed.start();
      for (final answer in [refused, allowed]) {
        subscriptions.add(
          feed
              .wakeUps(check: () => answer.future)
              .listen((_) {}, onError: (_) {}),
        );
      }
    });
    await time.pass(_second * 10);
    expect(reads, 0, reason: 'both opening checks are still out');
    refused.completeError(StateError('refused'));
    await time.pass(_second * 10);
    expect(reads, 0);
    allowed.complete();
    await time.pass(_second);
    expect(reads, greaterThan(0));

    // The last caller let in leaves while another still waits for its check.
    time.run(
      () => feed
          .wakeUps(check: () => Completer<void>().future)
          .listen((_) {}, onError: (_) {}),
    );
    await time.run(subscriptions.last.cancel);
    final before = reads;
    await time.pass(_second * 10);
    expect(reads, before);
    await feed.stop();
    await pumpEventQueue();
    expect(time.running, 0);
  });
}
