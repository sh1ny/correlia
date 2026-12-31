import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/alert_feed_controller.dart';
import 'package:correlia_flutter/src/console_connection.dart';
import 'package:correlia_flutter/src/console_foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';

void main() {
  test('ui26_only_stalled_reads_show_delayed', () async {
    final api = FakeConsoleApi();
    final timers = FakeTimers();
    var now = testNow;
    final controller = AlertFeedController(
      api: api,
      clock: () => now,
      timerFactory: timers.create,
    );
    addTearDown(api.close);
    addTearDown(controller.dispose);
    final phases = <ConsolePhase>{};
    controller.addListener(() => phases.add(controller.phase));

    void serverHas(List<AlertView> alerts, {int omitted = 0}) =>
        api.initial = AlertSnapshot(
          accessStamp: 'a',
          alerts: alerts,
          omittedCount: omitted,
          cursor: 'v1.${api.snapshots + 1}.0',
        );
    Future<void> tick() async {
      now = now.add(const Duration(seconds: 10));
      timers.fireSafety();
      await flush();
    }

    List<int> shown() => [for (final alert in controller.alerts) alert.id];
    (int, int) reads() => (api.snapshots, api.cursors.length);
    FeedPage held() => page([], cursor: 'v1.5.0').copyWith(heldBack: true);

    serverHas([alertView(1), alertView(2)]);
    await controller.start();
    expect(reads(), (1, 0));

    // A blocker holds the feed back while the firing set changes silently.
    // Alert 2 only repeats, which moves its last update but not its version.
    final seen = testNow.add(const Duration(seconds: 25));
    serverHas([alertView(2).copyWith(lastObservedAt: seen), alertView(3)]);
    for (var i = 0; i < 2; i++) {
      api.pages.addAll([held(), held()]);
      await tick();
      // Wake-ups between the ticks do not put the replacement off.
      await controller.pull();
    }
    expect(shown(), [1, 2]);
    expect(reads(), (1, 4));
    await tick();
    expect(shown(), [2, 3]);
    expect(controller.alerts.first.lastObservedAt, seen);
    expect(controller.lastRead, now);
    expect(reads(), (2, 4));

    // A tick during a long drain replaces the list before the next page.
    serverHas([alertView(3)]);
    await tick();
    final drain = api.pending = Completer<FeedPage>();
    await tick();
    await tick();
    expect(reads(), (2, 6));
    api.pending = null;
    drain.complete(page([alertView(4)], more: true));
    await flush();
    expect(reads(), (3, 6));
    expect(shown(), [3]);

    // A failed replacement is tried again on the next tick.
    serverHas([alertView(5)]);
    await tick();
    await tick();
    expect(phases, {ConsolePhase.live});
    api.failure = ServerpodClientInternalServerError();
    await tick();
    expect(shown(), [3]);
    expect(controller.phase, ConsolePhase.error);
    expect(reads(), (4, 8));
    api.failure = null;
    await tick();
    expect(shown(), [5]);
    expect(controller.phase, ConsolePhase.live);
    expect(reads(), (5, 8));

    // A partial list still refills on every tick.
    serverHas([alertView(5)], omitted: 1);
    await tick();
    await tick();
    expect(controller.partial, isTrue);
    expect(reads(), (6, 9));
    await tick();
    expect(reads(), (7, 9));
    expect(phases, {ConsolePhase.live, ConsolePhase.error});
    expect(
      timers.timers.where((t) => t.isActive).map((t) => t.duration.inSeconds),
      unorderedEquals([10, 30]),
      reason: 'no extra timer',
    );
  });

  test('ui26 a stalled Alerts read reports the last successful read', () async {
    final api = FakeConsoleApi();
    final timers = FakeTimers();
    var now = testNow;
    final controller = AlertFeedController(
      api: api,
      clock: () => now,
      timerFactory: timers.create,
    );
    addTearDown(api.close);
    addTearDown(controller.dispose);
    await controller.start();
    api.pages.add(page([]).copyWith(heldBack: true));
    await controller.pull();

    final pending = api.pending = Completer<FeedPage>();
    final reading = controller.pull();
    now = now.add(const Duration(seconds: 30));
    timers.timers
        .singleWhere(
          (t) => t.isActive && t.duration == const Duration(seconds: 30),
        )
        .fire();
    expect(
      (controller.phase, controller.lastRead),
      (ConsolePhase.delayed, testNow),
    );
    expect(
      consoleConnectionText(
        controller.phase,
        controller.lastRead,
        controller.retryDelay,
      ),
      'This list may be out of date. Last update ${consoleClock(testNow)}.',
    );
    pending.complete(page([alertView(1)]));
    await reading;
    expect((controller.phase, controller.lastRead), (ConsolePhase.live, now));
  });

  late FakeConsoleApi api;
  late FakeTimers timers;
  late AlertFeedController controller;
  setUp(() {
    api = FakeConsoleApi();
    timers = FakeTimers();
    controller = AlertFeedController(
      api: api,
      clock: () => testNow,
      timerFactory: timers.create,
    );
  });
  tearDown(() async {
    controller.dispose();
    await api.close();
  });

  test('wake_up_stream_silent', () async {
    await controller.start();
    api.pages.add(page([alertView(1)]));
    timers.fireSafety();
    await flush();
    expect(controller.alerts.single.summary, 'Disk full');
  });

  test('plugin_activity_does_not_modify_alert_list', () async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(1)],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await controller.start();
    api.pages.add(
      FeedPage(
        accessStamp: 'a',
        entries: [
          FeedEntry(
            entityKind: 'plugin',
            entityId: 1,
            entityVersion: 99,
            changeKind: 'plugin_degraded',
            occurredAt: testNow,
          ),
        ],
        alerts: [],
        nextCursor: 'v1.2.1',
        more: false,
        heldBack: false,
      ),
    );
    await controller.pull();
    expect(controller.alerts.single.id, 1);
    expect(controller.alerts.single.version, 1);
    expect(controller.cursor, 'v1.2.1');
  });

  test('unknown_firing_times_sort_last_without_using_freshness', () async {
    final known = alertView(1);
    final older = alertView(4).copyWith(
      firingSince: testNow.subtract(const Duration(hours: 2)),
    );
    final unknown = alertView(2).copyWith(firingSince: null);
    final fresherUnknown = alertView(3).copyWith(
      firingSince: null,
      lastObservedAt: testNow.add(const Duration(hours: 1)),
    );
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [fresherUnknown, older, unknown, known],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await controller.start();
    expect(controller.alerts.map((alert) => alert.id), [1, 4, 2, 3]);
  });

  test('older_version_after_newer_one', () async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(1, version: 3, severity: 'critical')],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await controller.start();
    api.pages.add(page([alertView(1, version: 2)]));
    await controller.pull();
    expect(controller.alerts.single.version, 3);
    expect(controller.alerts.single.severity, 'critical');
  });

  test('delayed_older_response_after_resolution', () async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(1, version: 2)],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await controller.start();
    api.pages.add(page([alertView(1, version: 3, status: 'resolved')]));
    await controller.pull();
    api.pages.add(page([alertView(1, version: 2)]));
    await controller.pull();
    expect(controller.alerts, isEmpty);
  });

  test('complete_list_grows_past_limit', () async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [for (var i = 1; i <= 500; i++) alertView(i)],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await controller.start();
    api.pages.add(page([alertView(501)]));
    await controller.pull();
    expect(controller.partial, isTrue);
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [for (var i = 2; i <= 501; i++) alertView(i)],
      omittedCount: 1,
      cursor: 'v1.3.0',
    );
    timers.fireSafety();
    await flush();
    expect(controller.alerts.map((a) => a.id), isNot(contains(1)));
    expect(controller.omittedCount, 1);
    expect(api.snapshots, 2);
  });

  test('partial_list_refills_after_resolution', () async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(1)],
      omittedCount: 1,
      cursor: 'v1.1.0',
    );
    await controller.start();
    api.pages.add(page([alertView(1, version: 2, status: 'resolved')]));
    await controller.pull();
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(2)],
      omittedCount: 0,
      cursor: 'v1.3.0',
    );
    timers.fireSafety();
    await flush();
    expect(controller.alerts.single.id, 2);
    expect(controller.partial, isFalse);
  });

  test('rejected_cursor_takes_new_snapshot', () async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(1)],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await controller.start();
    expect(controller.alerts.single.id, 1);
    // Fail only the next feed, so the recovery snapshot can complete.
    api.failure = InvalidCursorException(message: 'Invalid feed cursor');
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(2)],
      omittedCount: 0,
      cursor: 'v1.3.0',
    );
    final pending = controller.pull();
    api.failure = null;
    await pending;
    expect(controller.alerts.single.id, 2);
    expect(controller.cursor, 'v1.3.0');
  });

  test(
    'wakeups during a read serialize and resume from returned cursor',
    () async {
      await controller.start();
      final pending = Completer<FeedPage>();
      api.pending = pending;
      final pull = controller.pull();
      api.streams.single.add(FeedWakeUp());
      api.streams.single.add(FeedWakeUp());
      await flush();
      expect(api.cursors, ['v1.1.0']);
      api.pending = null;
      api.pages.add(
        page([alertView(1, version: 2, status: 'resolved')], cursor: 'v1.3.2'),
      );
      pending.complete(page([alertView(1)], cursor: 'v1.2.1'));
      await pull;
      expect(api.cursors, ['v1.1.0', 'v1.2.1']);
      expect(controller.alerts, isEmpty);
      expect(controller.cursor, 'v1.3.2');
    },
  );

  test('read failure retains rows and retries with bounded backoff', () async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(1)],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await controller.start();
    api.failure = const ServerpodClientNetworkException('offline');
    await controller.pull();
    expect(controller.disconnected, isTrue);
    expect(controller.alerts.single.id, 1);
    for (final seconds in [1, 2, 4, 10]) {
      final retry = timers.timers.last;
      expect(retry.duration, Duration(seconds: seconds));
      retry.fire();
      await flush();
    }
    api.failure = null;
    api.pages.add(
      page([alertView(1, version: 2, status: 'resolved')], cursor: 'v1.4.2'),
    );
    timers.timers.last.fire();
    await flush();
    expect(controller.disconnected, isFalse);
    expect(controller.alerts, isEmpty);
    expect(api.cursors.last, 'v1.1.0');
  });
  test(
    'ui25 Alerts claims a reconnect only after a wake-up or reply',
    () async {
      api.initial = AlertSnapshot(
        accessStamp: 'a',
        alerts: [alertView(1)],
        omittedCount: 0,
        cursor: 'v1.1.0',
      );
      await controller.start();
      final phases = <ConsolePhase>[];
      controller.addListener(() => phases.add(controller.phase));
      api.streams.single.addError(StateError('socket closed'));
      await flush();

      final failed = api.pending = Completer<FeedPage>();
      timers.timers.last.fire();
      expect(controller.phase, ConsolePhase.reconnecting);
      failed.completeError(const ServerpodClientNetworkException('offline'));
      await flush();
      expect(phases, [
        ConsolePhase.offline,
        ConsolePhase.reconnecting,
        ConsolePhase.offline,
      ]);

      final recovered = api.pending = Completer<FeedPage>();
      timers.timers.last.fire();
      expect(controller.phase, ConsolePhase.reconnecting);
      api.streams.last.add(FeedWakeUp());
      await flush();
      expect(controller.phase, ConsolePhase.catchingUp);
      expect(controller.alerts.single.id, 1);
      api.pending = null;
      api.pages.add(page([alertView(2)], cursor: 'v1.3.0'));
      recovered.complete(
        page([alertView(1, version: 2, status: 'resolved')], cursor: 'v1.2.0'),
      );
      await flush();
      expect(controller.phase, ConsolePhase.live);
      expect(controller.alerts.single.id, 2);
      expect(api.cursors.last, 'v1.2.0');
    },
  );

  test(
    'stream loss retries the stream and pulls from the retained cursor',
    () async {
      api.initial = AlertSnapshot(
        accessStamp: 'a',
        alerts: [alertView(1)],
        omittedCount: 0,
        cursor: 'v1.1.0',
      );
      await controller.start();
      api.streams.single.addError(StateError('socket closed'));
      await flush();
      expect(controller.disconnected, isTrue);
      expect(controller.alerts.single.id, 1);
      api.pages.add(
        page([alertView(1, version: 2, status: 'resolved')], cursor: 'v1.4.1'),
      );
      timers.timers.last.fire();
      await flush();
      expect(api.streams, hasLength(2));
      expect(api.cursors.last, 'v1.1.0');
      expect(controller.alerts, isEmpty);
      expect(controller.disconnected, isFalse);
    },
  );

  test('SR3 A view ends or loses contact', () async {
    await controller.start();
    final late = api.pending = Completer<FeedPage>();
    api.streams.single
      ..add(FeedWakeUp())
      ..add(FeedWakeUp());
    await flush();
    expect(api.cursors, hasLength(1));
    await api.streams.single.close();
    final retry = timers.timers.last;
    api.pending = null;
    late.complete(page([alertView(1)]));
    await flush();
    expect((api.snapshots, api.cursors.length), (1, 1));
    expect(controller.phase, ConsolePhase.offline);

    retry.fire();
    expect(api.cursors, hasLength(2), reason: 'recovery reads at once');
    await flush();
    expect(controller.phase, ConsolePhase.live);
  });
}
