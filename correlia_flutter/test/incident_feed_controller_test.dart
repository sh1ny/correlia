import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/console_connection.dart';
import 'package:correlia_flutter/src/console_foundation.dart';
import 'package:correlia_flutter/src/incident_feed_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';
import 'session_fakes.dart';

void main() {
  late FakeIncidentApi api;
  late FakeTimers timers;
  late IncidentFeedController controller;
  late DateTime now;
  setUp(() {
    api = FakeIncidentApi();
    timers = FakeTimers();
    now = testNow;
    controller = IncidentFeedController(
      api: api,
      clock: () => now,
      timerFactory: timers.create,
    );
  });
  tearDown(() async {
    controller.dispose();
    await api.close();
  });
  void fire(Duration delay) =>
      timers.timers.firstWhere((t) => t.isActive && t.duration == delay).fire();

  test('ui25_connection_loss_and_recovery_preserve_the_view', () async {
    api.initial = window([incident('1')], hiddenOpen: 2);
    await controller.start();
    api.details.add(() async => members([member('10')]));
    await controller.open('1');
    final closed = api.streams.single.close();
    await closed;
    expect(controller.phase, ConsolePhase.offline);
    expect(controller.window!.hiddenOpen, 2);
    final next = Completer<ConsoleIncidentSnapshot>();
    api.nextSnapshot = () => next.future;
    fire(const Duration(seconds: 1));
    await flush();
    expect(controller.phase, ConsolePhase.reconnecting);
    api.streams.last.add(FeedWakeUp());
    await flush();
    expect(controller.phase, ConsolePhase.catchingUp);
    expect(controller.window!.hiddenOpen, 2);
    next.complete(
      window([incident('1', version: 3)], hiddenOpen: 1, hiddenResolved: 1),
    );
    await flush();
    expect(controller.window!.hiddenResolved, 1);
    expect(controller.phase, ConsolePhase.live);
    expect(api.feeds, isEmpty);
    expect(api.snapshots, 2);
    expect(api.refreshes.single.ids, ['10']);
    api.nextSnapshot = null;
    api.pages.add(
      () async => throw InvalidCursorException(message: 'bad cursor'),
    );
    await controller.pull();
    expect(api.snapshots, 3);
  });

  test('ui25 a failed retry never claims the connection returned', () async {
    api.initial = window([incident('1')]);
    await controller.start();
    final phases = <ConsolePhase>[];
    controller.addListener(() => phases.add(controller.phase));
    await api.streams.single.close();

    final pending = Completer<ConsoleIncidentSnapshot>();
    api.nextSnapshot = () => pending.future;
    fire(const Duration(seconds: 1));
    expect(controller.phase, ConsolePhase.reconnecting);
    pending.completeError(const ServerpodClientNetworkException('offline'));
    await flush();

    expect(phases, [
      ConsolePhase.offline,
      ConsolePhase.reconnecting,
      ConsolePhase.offline,
    ]);
    expect(controller.window!.rows.single.id, '1');
  });

  test('ui28 server-error retries do not announce a reconnect again', () async {
    api.initial = window([incident('1')]);
    await controller.start();
    await api.streams.single.close();
    api.nextSnapshot = () async => throw ServerpodClientInternalServerError();
    fire(const Duration(seconds: 1));
    await flush();
    expect(controller.phase, ConsolePhase.error);

    final phases = <ConsolePhase>[];
    controller.addListener(() => phases.add(controller.phase));
    final pending = Completer<ConsoleIncidentSnapshot>();
    api.nextSnapshot = () => pending.future;
    fire(const Duration(seconds: 10));
    expect(controller.phase, ConsolePhase.error);
    pending.completeError(ServerpodClientInternalServerError());
    await flush();
    expect(phases, [ConsolePhase.error]);
    expect(controller.window!.rows.single.id, '1');
  });

  test(
    'ui26 held-back incident replies stay live but a stalled read delays',
    () async {
      api.initial = window([incident('1')]);
      await controller.start();
      for (var i = 0; i < 4; i++) {
        now = now.add(const Duration(seconds: 10));
        api.pages.add(() async => changes(api.initial, held: true));
        await controller.pull();
        expect(controller.phase, ConsolePhase.live);
        expect(
          consoleConnectionText(
            controller.phase,
            controller.lastRead,
            controller.retryDelay,
          ),
          isNull,
        );
      }

      final lastGood = now;
      final pending = Completer<ConsoleIncidentFeed>();
      api.pages.add(() => pending.future);
      final reading = controller.pull();
      now = now.add(const Duration(seconds: 30));
      fire(const Duration(seconds: 30));
      expect(
        (controller.phase, controller.lastRead),
        (ConsolePhase.delayed, lastGood),
      );
      expect(
        consoleConnectionText(
          controller.phase,
          controller.lastRead,
          controller.retryDelay,
        ),
        'This list may be out of date. Last update ${consoleClock(lastGood)}.',
      );
      pending.complete(changes(api.initial, held: true));
      await reading;
      expect((controller.phase, controller.lastRead), (ConsolePhase.live, now));
    },
  );

  test('a change during a member refresh revisits earlier slices', () async {
    final initial = window([incident('1', members: 201)]);
    api.initial = initial;
    await controller.start();
    final rows = List.generate(201, (i) => member('${i + 1}'));
    api.details.addAll([
      () async => members(rows.take(50).toList(), total: 201, next: 'more'),
      () async => members(rows.skip(50).toList(), total: 201),
    ]);
    await controller.open('1');
    await controller.loadMore('1');
    final firstSlice = Completer<ConsoleIncidentMemberRefresh>();
    final firstStarted = Completer<void>();
    api.pendingRefreshes.addAll([
      () {
        firstStarted.complete();
        return firstSlice.future;
      },
      () async => ConsoleIncidentMemberRefresh(rows: []),
      () async => ConsoleIncidentMemberRefresh(
        rows: [member('1', active: false, departure: 'cleared')],
      ),
    ]);
    api.pages.add(() async => changes(window([incident('1', version: 2)])));
    final reading = controller.pull();
    await firstStarted.future;
    api.pages.add(() async => changes(window([incident('1', version: 3)])));
    final next = controller.pull();
    firstSlice.complete(ConsoleIncidentMemberRefresh(rows: []));
    await (reading, next).wait;
    expect(api.refreshes.map((r) => (r.ids.first, r.related)), [
      ('1', true),
      ('201', false),
      ('1', true),
      ('201', false),
    ]);
    expect(controller.panel('1')!.rows.first.active, isFalse);
  });

  test(
    'retry refreshes every loaded slice without accepting new joins',
    () async {
      api.initial = window([incident('1', members: 201)]);
      await controller.start();
      final rows = List.generate(201, (i) => member('${i + 1}'));
      api.details.addAll([
        () async => members(
          rows.take(50).toList(),
          accepted: 201,
          through: '21',
          next: 'more',
        ),
        () async => members(rows.skip(50).toList(), through: '21'),
      ]);
      await controller.open('1');
      await controller.loadMore('1');
      final panel = controller.panel('1')!;
      api.initial = window([incident('1', version: 2, members: 202)]);
      api.pendingRefreshes.add(
        () async => throw IncidentConsoleException(code: 'console_read_failed'),
      );
      await controller.pull();
      expect(panel.refreshFailed, isTrue);

      final cleared = rows.last.copyWith(active: false, departure: 'cleared');
      api.details.add(
        () async =>
            members([rows[1], rows.first], through: '21', next: 'rebased'),
      );
      final second = Completer<ConsoleIncidentMemberRefresh>();
      final reachedSecond = Completer<void>();
      api.pendingRefreshes.addAll([
        () async => ConsoleIncidentMemberRefresh(rows: []),
        () {
          reachedSecond.complete();
          return second.future;
        },
      ]);
      final retry = controller.retryMembers('1');
      await reachedSecond.future;
      expect(panel.refreshFailed, isTrue);
      second.complete(ConsoleIncidentMemberRefresh(rows: [cleared]));
      await retry;
      expect(panel.refreshFailed, isFalse);
      expect(
        panel.rows.map((row) => row.alertId),
        rows.map((row) => row.alertId),
      );
      expect(panel.rows.last.active, isFalse);
      expect(panel.arrivals(202), 1);
      expect(api.requests.last.through, '21');
    },
  );

  test('a feed read that fails is followed by a snapshot', () async {
    api.initial = window([incident('1')]);
    await controller.start();
    api.pages.add(
      () async => throw IncidentConsoleException(code: 'console_read_failed'),
    );
    await controller.pull();
    expect((controller.phase, api.snapshots), (ConsolePhase.error, 1));

    // The same old cursor could fail again every time.
    api.initial = window([incident('2')]);
    await controller.pull();
    expect((controller.phase, api.snapshots), (ConsolePhase.live, 2));
    expect(controller.window!.rows.single.id, '2');
  });

  test('ui28_server_errors_do_not_look_like_denied_access', () async {
    api.nextSnapshot = () async => throw ServerpodClientInternalServerError();
    await controller.start();
    expect(
      (controller.phase, controller.window, controller.lastRead),
      (ConsolePhase.error, null, null),
    );
    api.nextSnapshot = null;
    api.initial = window([incident('1')]);
    await controller.pull();
    api.pages.add(
      () async => throw IncidentConsoleException(code: 'console_read_failed'),
    );
    now = now.add(const Duration(seconds: 1));
    await controller.pull();
    expect(
      (
        controller.phase,
        controller.window!.rows.single.id,
        controller.lastRead,
      ),
      (ConsolePhase.error, '1', testNow),
    );
    fire(const Duration(seconds: 10));
    await flush();
    expect(controller.phase, ConsolePhase.live);
  });

  test(
    'ui32_a_first_transport_failure_is_offline_rather_than_a_server_error',
    () async {
      api.nextSnapshot = () async =>
          throw const ServerpodClientNetworkException('no transport');
      await controller.start();
      expect(
        (controller.phase, controller.window, controller.lastRead),
        (ConsolePhase.offline, null, null),
      );
      final first = Completer<ConsoleIncidentSnapshot>();
      api.nextSnapshot = () => first.future;
      fire(const Duration(seconds: 1));
      await flush();
      first.complete(window([incident('1')]));
      await flush();
      expect(api.snapshots, 2);
      expect(api.feeds, isEmpty);
      expect(controller.window!.rows.single.id, '1');
    },
  );

  test('ui33_busy_incident_reads_do_not_clear_a_list', () async {
    api.initial = window([incident('1')]);
    await controller.start();
    final pending = Completer<ConsoleIncidentFeed>();
    api.pages.add(() => pending.future);
    final pull = controller.pull();
    final panel = controller.open('1');
    expect(api.requests, isEmpty);
    pending.completeError(IncidentConsoleException(code: 'console_read_busy'));
    await pull;
    await flush();
    expect(controller.phase, ConsolePhase.live);
    expect(controller.window!.rows.single.id, '1');
    fire(const Duration(milliseconds: 500));
    await panel;
    expect(api.requests.single.incident, '1');
    expect(api.feeds, hasLength(2));
  });

  test('ui34_accept_new_members_in_bounded_pages', () async {
    api.initial = window([incident('1', members: 1)]);
    await controller.start();
    api.details.add(() async => members([member('1')], through: '1'));
    await controller.open('1');
    api.details.add(
      () async => members(
        [for (var n = 2; n <= 201; n++) member('$n')],
        through: '241',
        accepted: 240,
        next: 'accepted-1',
      ),
    );
    await controller.showArrivals('1');
    final panel = controller.panel('1')!;
    expect(panel.rows.length, 201);
    expect(panel.arrivals(242), 1);
    api.details.add(
      () async => throw IncidentConsoleException(code: 'console_read_failed'),
    );
    await controller.loadMore('1');
    expect(panel.rows.length, 201);
    expect(panel.failed, isTrue);
    api.details.add(
      () async => members(
        [for (var n = 202; n <= 241; n++) member('$n')],
        through: '241',
      ),
    );
    await controller.retryMembers('1');
    expect(panel.rows.map((r) => r.alertId), [
      for (var n = 1; n <= 241; n++) '$n',
    ]);
    expect(panel.arrivals(242), 1);
  });

  test('ui35_rebases_and_late_responses_preserve_the_newer_page', () async {
    api.initial = window([incident('1', members: 400)]);
    await controller.start();
    api.details.add(() async => members([member('10')], next: 'first'));
    await controller.open('1');
    Future<ConsoleIncidentMembers> stale() async =>
        throw IncidentConsoleException(code: 'stale_member_page');
    api.details.addAll([
      stale,
      () async => members([member('11')], next: 'again-stale'),
      stale,
    ]);
    await controller.loadMore('1');
    final panel = controller.panel('1')!;
    expect(panel.rows.map((r) => r.alertId), ['10']);
    expect(panel.failed, isTrue);
    api.details.add(() async => members([member('11')]));
    await controller.retryMembers('1');
    expect(api.requests.last.excluded, ['10']);
    expect(api.requests.last.cursor, isNull);
    expect(panel.rows.map((r) => r.alertId), ['10', '11']);

    controller.collapse('1');
    final late = Completer<ConsoleIncidentMembers>();
    api.details.add(() => late.future);
    final old = controller.open('1');
    controller.collapse('1');
    api.details.add(() async => members([member('88')]));
    final fresh = controller.open('1');
    late.complete(members([member('89')]));
    await old;
    await fresh;
    expect(controller.panel('1')!.rows.map((r) => r.alertId), ['88']);
  });

  test('a refusal counts even after its panel was collapsed', () async {
    for (final refreshing in [false, true]) {
      for (final (refusal, stop) in [
        (noSession, ConsoleStop.ended),
        (ServerpodClientForbidden(), ConsoleStop.refused),
      ]) {
        final api = FakeIncidentApi()..initial = window([incident('1')]);
        final access = ValueNotifier<ConsoleStop?>(null);
        final controller = IncidentFeedController(
          api: api,
          clock: () => testNow,
          timerFactory: FakeTimers().create,
          access: access,
        );
        await controller.start();
        final reply = Completer<Never>();
        if (refreshing) {
          api.details.add(() async => members([member('10')]));
          await controller.open('1');
          api
            ..pendingRefreshes.add(() => reply.future)
            ..initial = window([incident('1', version: 2)]);
          unawaited(controller.pull());
        } else {
          api.details.add(() => reply.future);
          unawaited(controller.open('1'));
        }
        await flush();
        expect(api.refreshes, hasLength(refreshing ? 1 : 0));
        controller.collapse('1');
        reply.completeError(refusal);
        await flush();
        expect(access.value, stop, reason: 'refreshing: $refreshing');
        controller.dispose();
        access.dispose();
        await api.close();
      }
    }
  });

  test('TR24 Page ownership', () async {
    api.initial = window([incident('1', members: 900)]);
    await controller.start();
    Future<ConsoleIncidentMembers> stale() async =>
        throw IncidentConsoleException(code: 'stale_member_page');
    // A continuation goes on reading until it has 200 more members.
    List<ConsoleIncidentMember> page(int from) => [
      for (var id = from; id < from + 200; id++) member('$id'),
    ];
    bool shown() => controller.panel('1')!.linkedElsewhere;
    var version = 1;
    Future<void> refresh(
      Future<ConsoleIncidentMemberRefresh> Function() reply,
    ) {
      api
        ..initial = window([incident('1', members: 900, version: ++version)])
        ..pendingRefreshes.add(reply);
      return controller.pull();
    }

    api.details.add(
      () async =>
          members([member('10')], next: 'a', related: [], elsewhere: true),
    );
    await controller.open('1');
    expect(shown(), isTrue);
    api.details.add(() async => members(page(100), next: 'b'));
    await controller.loadMore('1');
    expect(shown(), isTrue);
    api.details.addAll([
      stale,
      () async => members(page(300), next: 'c', related: []),
    ]);
    await controller.loadMore('1');
    expect(shown(), isFalse);
    api.details.addAll([
      stale,
      () async =>
          members([member('14')], next: 'e', related: [], elsewhere: true),
      () async => throw IncidentConsoleException(code: 'console_read_failed'),
    ]);
    await controller.loadMore('1');
    expect(controller.panel('1')!.failed, isTrue);
    expect(shown(), isTrue);

    await refresh(() async => ConsoleIncidentMemberRefresh(rows: []));
    expect(shown(), isTrue);
    await refresh(
      () async => throw IncidentConsoleException(code: 'console_read_failed'),
    );
    expect(controller.panel('1')!.refreshFailed, isTrue);
    expect(shown(), isTrue);
    api.details.add(
      () async => members([member('10')], related: [], elsewhere: true),
    );
    api.pendingRefreshes.add(
      () async => throw IncidentConsoleException(code: 'console_read_failed'),
    );
    await controller.retryMembers('1');
    expect(controller.panel('1')!.refreshFailed, isTrue);
    expect(shown(), isTrue);
    api.details.add(() async => members([member('10')]));
    api.pendingRefreshes.add(
      () async => ConsoleIncidentMemberRefresh(rows: [], related: []),
    );
    await controller.retryMembers('1');
    expect(controller.panel('1')!.refreshFailed, isFalse);
    expect(shown(), isFalse);

    // The panel that asked is gone when each of these replies arrives.
    Future<void> reopen(Future<void> asked, void Function() reply) async {
      await flush();
      controller.collapse('1');
      api.details.add(() async => members([member('10')], related: []));
      final fresh = controller.open('1');
      reply();
      await (asked, fresh).wait;
      expect(controller.panel('1')!.rows, hasLength(1));
      expect(shown(), isFalse);
    }

    final lateRefresh = Completer<ConsoleIncidentMemberRefresh>();
    await reopen(
      refresh(() => lateRefresh.future),
      () => lateRefresh.complete(
        ConsoleIncidentMemberRefresh(
          rows: [],
          related: [],
          linkedElsewhere: true,
        ),
      ),
    );
    controller.collapse('1');
    final latePage = Completer<ConsoleIncidentMembers>();
    api.details.add(() => latePage.future);
    await reopen(
      controller.open('1'),
      () => latePage.complete(members([], related: [], elsewhere: true)),
    );
  });
}
