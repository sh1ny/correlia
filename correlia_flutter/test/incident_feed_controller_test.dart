import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/console_connection.dart';
import 'package:correlia_flutter/src/console_foundation.dart';
import 'package:correlia_flutter/src/incident_feed_controller.dart';
import 'package:correlia_flutter/src/incident_name_lookup.dart';
import 'package:correlia_flutter/src/incident_query.dart';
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

  /// The next random waits in milliseconds, and how many were drawn.
  final waits = <int>[];
  late int drawn;
  int draw(int max) {
    expect(max, 1001);
    drawn++;
    return waits.isEmpty ? 500 : waits.removeAt(0);
  }

  setUp(() {
    api = FakeIncidentApi();
    timers = FakeTimers();
    now = testNow;
    waits.clear();
    drawn = 0;
    controller = IncidentFeedController(
      api: api,
      clock: () => now,
      timerFactory: timers.create,
      nextInt: draw,
    );
  });
  tearDown(() async {
    controller.dispose();
    await api.close();
  });
  void fire(Duration delay) =>
      timers.timers.firstWhere((t) => t.isActive && t.duration == delay).fire();

  /// Sends [times] wake-ups and returns the timer registered last.
  Future<FakeTimer> signal([int times = 1]) async {
    for (var i = 0; i < times; i++) {
      api.streams.last.add(FeedWakeUp());
    }
    await flush();
    return timers.timers.last;
  }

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

  final open = defaultIncidentQuery.copyWith(status: .open);
  final critical = defaultIncidentQuery.copyWith(severity: .critical);
  ConsoleIncidentSnapshot matches(
    List<ConsoleIncidentView> rows, {
    int open = 4,
    String stamp = 'a',
    Map<String, bool>? reasons,
    Map<String, int>? groups,
    List<ConsoleNameChoice>? names,
  }) => window(
    rows,
    open: open,
    matchedOpen: rows.length,
    matchedEnded: 0,
    reasons: reasons,
    groupCounts: groups,
    names: names,
    stamp: stamp,
  );
  String? shown() => controller.window?.rows.map((r) => r.id).join(' ');

  test('IQ15 Late answer and loss of access', () async {
    api.initial = window([incident('1', members: 900)], open: 4);
    await controller.start();
    expect(controller.openTotal, 4);

    // An old answer names a source with the same ending as this one.
    const other = 'eeeeeeee-1111-4111-8111-111111111111';
    controller.sourceIds.remember(other);

    // Every kind of read is overtaken once, by A, then B, then A again.
    final late = <(String, void Function(Object?))>[];
    Future<T> Function() hold<T extends Object>(String kind, T answer) {
      final reply = Completer<T>();
      late.add((
        kind,
        (error) =>
            error == null ? reply.complete(answer) : reply.completeError(error),
      ));
      return () => reply.future;
    }

    final old = window([
      incident('99')..namespace = 'ffffffff-1111-4111-8111-111111111111',
    ], open: 77);
    final reads = <String, Future<void> Function()>{
      'snapshot': () async {
        api.nextSnapshot = hold('snapshot', old);
        controller.show(critical);
        await flush();
      },
      'feed': () async {
        api.pages.add(
          hold('feed', changes(old, more: true, updates: old.rows)),
        );
        unawaited(controller.pull());
        await flush();
      },
      'first members': () async {
        api.details.add(hold('first members', members([member('9')])));
        unawaited(controller.open('1'));
        await flush();
      },
      'more members': () async {
        api.details
          ..add(() async => members([member('10')], next: 'more'))
          ..add(hold('more members', members([member('9')])));
        await controller.open('1');
        unawaited(controller.loadMore('1'));
        await flush();
      },
      'refresh': () async {
        api.details.add(() async => members([member('10')]));
        await controller.open('1');
        api
          ..pages.add(
            () async => changes(window([incident('1', version: 2)], open: 4)),
          )
          ..pendingRefreshes.add(
            hold('refresh', ConsoleIncidentMemberRefresh(rows: [member('9')])),
          );
        unawaited(controller.pull());
        await flush();
      },
    };
    for (final MapEntry(key: kind, value: begin) in reads.entries) {
      for (final error in [
        null,
        noSession,
        ServerpodClientForbidden(),
        IncidentConsoleException(code: 'console_read_busy'),
        const ServerpodClientNetworkException('gone'),
        InvalidCursorException(message: 'old'),
      ]) {
        final reason = '$kind $error';
        api
          ..nextSnapshot = null
          ..initial = window([incident('1', members: 900)], open: 4);
        controller.show(defaultIncidentQuery);
        await controller.pull();
        expect(shown(), '1', reason: reason);
        late.clear();
        await begin();
        expect(late.single.$1, kind, reason: reason);
        final reading = controller.query;
        final snapshots = api.snapshots;

        controller
          ..show(open)
          ..show(reading == critical ? defaultIncidentQuery : critical)
          ..show(open);
        void cleared() => expect(
          (
            shown(),
            controller.lastRead,
            controller.hasOpenPanels,
            controller.openTotal,
            controller.phase,
          ),
          (null, null, false, 4, ConsolePhase.live),
          reason: reason,
        );
        cleared();
        // The one running read finishes before the next one starts.
        expect(api.snapshots, snapshots, reason: reason);
        final answer = Completer<ConsoleIncidentSnapshot>();
        api.nextSnapshot = () => answer.future;
        late.single.$2(error);
        await flush();
        cleared();
        expect(api.snapshots, snapshots + 1, reason: reason);
        expect(api.queries.last, open);
        expect(controller.sourceIds.isWhole(other), isFalse);
        answer.complete(matches([incident('2')], open: 0));
        await flush();
        expect((shown(), controller.openTotal), ('2', 0), reason: reason);
        expect(controller.phase, ConsolePhase.live);
      }
    }
    expect(api.streams, hasLength(1));
    expect(
      timers.timers.where(
        (t) => t.isActive && t.duration == const Duration(seconds: 10),
      ),
      hasLength(1),
    );

    // Zero is a known count. A failed choice keeps it, a bad address does not.
    api.nextSnapshot = () async => throw ServerpodClientInternalServerError();
    controller.show(critical);
    await flush();
    expect(
      (controller.phase, controller.window, controller.openTotal),
      (ConsolePhase.error, null, 0),
    );
    final snapshots = api.snapshots;
    controller.show(null);
    expect((controller.query, controller.openTotal), (null, null));
    await signal();
    expect(drawn, 0);
    fire(const Duration(seconds: 10));
    await controller.pull();
    expect(api.snapshots, snapshots);
    controller.show(critical);
    expect(controller.openTotal, isNull);
  });

  test('IQ15 the phase while a new choice loads', () async {
    controller.dispose();
    for (final (phase, prepare, after)
        in <
          (
            ConsolePhase,
            Future<void> Function(),
            ConsolePhase,
          )
        >[
          (.loading, () async {}, .loading),
          (.live, () async {}, .live),
          (
            .delayed,
            () async => fire(const Duration(seconds: 30)),
            .live,
          ),
          (
            .error,
            () async {
              api.pages.add(
                () async => throw ServerpodClientInternalServerError(),
              );
              await controller.pull();
            },
            .live,
          ),
          (
            .offline,
            () async {
              await api.streams.last.close();
            },
            .offline,
          ),
          (
            .reconnecting,
            () async {
              await api.streams.last.close();
              fire(const Duration(seconds: 1));
            },
            .reconnecting,
          ),
          (
            .catchingUp,
            () async {
              await api.streams.last.close();
              fire(const Duration(seconds: 1));
              api.streams.last.add(FeedWakeUp());
              await flush();
            },
            .catchingUp,
          ),
        ]) {
      timers = FakeTimers();
      api = FakeIncidentApi()..initial = window([incident('1')]);
      controller = IncidentFeedController(
        api: api,
        clock: () => now,
        timerFactory: timers.create,
      );
      final first = Completer<ConsoleIncidentSnapshot>();
      if (phase == .loading) api.nextSnapshot = () => first.future;
      final started = controller.start();
      if (phase == .loading) {
        await flush();
      } else {
        await started;
      }
      final answer = Completer<ConsoleIncidentSnapshot>();
      if (phase != .loading) api.nextSnapshot = () => answer.future;
      await prepare();
      expect(controller.phase, phase);
      controller.show(open);
      expect(controller.phase, after, reason: '$phase');
      expect(controller.window, isNull);
      if (phase != .offline) {
        api.nextSnapshot = () async => matches([incident('2')]);
        if (!first.isCompleted) first.complete(window([]));
        answer.complete(matches([incident('2')]));
        await flush();
        expect((controller.phase, shown()), (ConsolePhase.live, '2'));
      }
      if (phase != .catchingUp) {
        controller.dispose();
        await api.close();
      }
    }
  });

  test('IQ17 Offline with a filter', () async {
    for (final edited in [false, true]) {
      api
        ..initial = matches([incident('1')])
        ..nextSnapshot = null;
      controller.show(open);
      await (edited ? controller.pull() : controller.start());
      api.details.add(() async => members([member('10')]));
      await controller.open('1');
      final read = controller.lastRead;
      await api.streams.last.close();
      final (snapshots, feeds) = (api.snapshots, api.feeds.length);
      now = now.add(const Duration(minutes: 1));
      if (edited) {
        controller
          ..show(defaultIncidentQuery)
          ..show(critical);
      }
      expect(controller.phase, ConsolePhase.offline);
      expect(
        (shown(), controller.lastRead, controller.hasOpenPanels),
        edited ? (null, null, false) : ('1', read, true),
      );
      expect(controller.openTotal, 4);
      expect(api.snapshots, snapshots);

      final refreshes = api.refreshes.length;
      api.initial = matches([incident('1', version: 2)], open: 6);
      fire(const Duration(seconds: 1));
      await flush();
      expect(
        (controller.phase, controller.openTotal, controller.lastRead),
        (ConsolePhase.live, 6, now),
      );
      expect(api.queries.last, edited ? critical : open);
      // One snapshot covers the outage. The missed pages are not replayed.
      expect((api.snapshots, api.feeds.length), (snapshots + 1, feeds));
      expect(api.refreshes.length, refreshes + (edited ? 0 : 1));
    }
  });

  test('IQ17 a choice waits for the check after an outage', () async {
    final check = Completer<void>();
    controller = IncidentFeedController(
      api: api..initial = matches([incident('1')]),
      clock: () => now,
      timerFactory: timers.create,
      recheck: () => check.future,
    );
    await controller.start();
    await api.streams.last.close();
    fire(const Duration(seconds: 1));
    controller.show(critical);
    fire(const Duration(seconds: 10));
    await flush();
    expect(controller.phase, ConsolePhase.reconnecting);
    expect((api.snapshots, api.feeds.length, shown()), (1, 0, null));

    check.complete();
    await flush();
    expect((controller.phase, shown()), (ConsolePhase.live, '1'));
    expect((api.snapshots, api.queries.last), (2, critical));
  });

  test('IQ8 Mixed versions and invalid input', () async {
    // An older server ignores the query and has no match counts.
    final old = window([incident('1')]);
    api.initial = old;
    await controller.start();
    api.pages.add(() async => changes(old));
    await controller.pull();
    expect((controller.phase, shown()), (ConsolePhase.live, '1'));

    for (final query in [
      open,
      critical,
      defaultIncidentQuery.copyWith(sort: .newest),
    ]) {
      api.nextSnapshot = null;
      controller.show(query);
      await controller.pull();
      expect(
        (controller.phase, shown(), controller.openTotal),
        (ConsolePhase.error, null, 1),
      );
      api.nextSnapshot = () async => matches([incident('2')]);
      await controller.pull();
      expect((controller.phase, shown()), (ConsolePhase.live, '2'));

      // The next page comes from the older server.
      const source = 'aaaaaaaa-1111-4111-8111-222222222222';
      final other = incident('3')..namespace = source;
      api.pages.add(() async => changes(old, updates: [other], more: true));
      now = now.add(const Duration(seconds: 1));
      final read = controller.lastRead;
      await controller.pull();
      expect(
        (controller.phase, shown(), controller.openTotal, controller.lastRead),
        (ConsolePhase.error, '2', 4, read),
      );
      expect(controller.updatedRow('3'), isNull);
      controller.show(defaultIncidentQuery);
      await controller.pull();
    }
  });

  Never refuse() => throw IncidentConsoleException(code: 'console_read_busy');

  final disk = defaultIncidentQuery.copyWith(q: 'disk');

  test('SG10 Mixed clients and servers', () async {
    var accept = true;
    controller.dispose();
    controller = IncidentFeedController(
      api: api,
      clock: () => now,
      timerFactory: timers.create,
      nextInt: draw,
      accepts: (_) => accept,
    );
    // It ignores the new fields, but it does count its own matches.
    final old = matches([incident('1')], open: 1);
    final fresh = matches([incident('2')], reasons: {});
    api.initial = old;
    await controller.start();
    expect((controller.phase, shown()), (ConsolePhase.live, '1'));
    const instant = '2026-12-30T13:10:00Z';
    for (final query in [
      disk,
      defaultIncidentQuery.copyWith(from: instant),
      defaultIncidentQuery.copyWith(until: instant),
      disk.copyWith(status: .ended, from: instant),
    ]) {
      for (final answer in [old, matches([], open: 1)]) {
        api.nextSnapshot = () async => answer;
        controller.show(query);
        await flush();
        expect(
          (controller.phase, shown(), controller.openTotal),
          (ConsolePhase.error, null, 1),
        );
        // A change of access comes before the missing evidence.
        accept = false;
        controller.show(defaultIncidentQuery);
        controller.show(query);
        await flush();
        expect((controller.phase, shown()), (ConsolePhase.live, null));
        accept = true;
        controller.show(defaultIncidentQuery);
      }

      api.nextSnapshot = () async => fresh;
      controller.show(query);
      await flush();
      expect((controller.phase, shown()), (ConsolePhase.live, '2'));
      final read = controller.lastRead;
      now = now.add(const Duration(seconds: 1));
      api.pages.add(() async => changes(old, updates: [incident('3')]));
      await controller.pull();
      expect(
        (controller.phase, shown(), controller.openTotal, controller.lastRead),
        (ConsolePhase.error, '2', 4, read),
      );
      expect(controller.updatedRow('3'), isNull);
      timers.fireSafety();
      await flush();
      expect((controller.phase, shown()), (ConsolePhase.live, '2'));
      expect(api.queries.reversed.take(3).toSet(), {query});
      api.nextSnapshot = () async => old;
      controller.show(defaultIncidentQuery);
      await flush();
    }
  });

  test('SG10-G Mixed responses', () async {
    var accept = true;
    controller.dispose();
    controller = IncidentFeedController(
      api: api,
      clock: () => now,
      timerFactory: timers.create,
      nextInt: draw,
      accepts: (_) => accept,
    );
    // It ignores the group but knows everything that came before it.
    final old = matches([incident('1')], open: 1, reasons: {});
    final fresh = matches([incident('2')], reasons: {}, groups: {'team': 1});
    api.initial = old;
    await controller.start();
    for (final query in [
      defaultIncidentQuery.copyWith(group: .team),
      disk.copyWith(group: .rule),
      disk.copyWith(status: .ended, group: .owner),
    ]) {
      for (final answer in [old, matches([], open: 1, reasons: {})]) {
        api.nextSnapshot = () async => answer;
        controller.show(query);
        await flush();
        expect(
          (controller.phase, shown(), controller.openTotal),
          (ConsolePhase.error, null, 1),
        );
        // A change of access comes before the missing evidence.
        accept = false;
        controller.show(defaultIncidentQuery);
        controller.show(query);
        await flush();
        expect((controller.phase, shown()), (ConsolePhase.live, null));
        accept = true;
        controller.show(defaultIncidentQuery);
      }

      // An empty map is an answer: the list has no open incident.
      api.nextSnapshot = () async => matches([], reasons: {}, groups: {});
      controller.show(query);
      await flush();
      expect((controller.phase, shown()), (ConsolePhase.live, ''));

      controller.show(defaultIncidentQuery);
      api.nextSnapshot = () async => fresh;
      controller.show(query);
      await flush();
      expect((controller.phase, shown()), (ConsolePhase.live, '2'));
      final read = controller.lastRead;
      now = now.add(const Duration(seconds: 1));
      api.pages.add(() async => changes(old, updates: [incident('3')]));
      await controller.pull();
      expect(
        (controller.phase, shown(), controller.openTotal, controller.lastRead),
        (ConsolePhase.error, '2', 4, read),
      );
      expect(controller.updatedRow('3'), isNull);
      timers.fireSafety();
      await flush();
      expect((controller.phase, shown()), (ConsolePhase.live, '2'));
      expect(api.queries.reversed.take(3).toSet(), {query});
      api.nextSnapshot = () async => old;
      controller.show(defaultIncidentQuery);
      await flush();
      expect((controller.phase, shown()), (ConsolePhase.live, '1'));
    }
  });

  test('NF13 Mixed server answers', () async {
    var accept = true;
    controller.dispose();
    controller = IncidentFeedController(
      api: api,
      clock: () => now,
      timerFactory: timers.create,
      nextInt: draw,
      accepts: (_) => accept,
    );
    // It ignores the names but knows everything that came before them.
    ConsoleIncidentSnapshot old([List<ConsoleIncidentView>? rows]) => matches(
      rows ?? [incident('1')],
      open: 1,
      reasons: {},
      groups: {'1': 1},
    );
    final fresh = matches(
      [incident('2')],
      reasons: {},
      groups: {'2': 1},
      names: [],
    );
    api.initial = old();
    await controller.start();
    for (final query in [
      defaultIncidentQuery.copyWith(team: 'mine'),
      defaultIncidentQuery.copyWith(owner: 'free'),
      defaultIncidentQuery.copyWith(rule: 'disk', status: .ended),
      disk.copyWith(source: testSource, group: .rule),
    ]) {
      for (final answer in [old(), old([])]) {
        api.nextSnapshot = () async => answer;
        controller.show(query);
        await flush();
        expect(
          (controller.phase, shown(), controller.openTotal),
          (ConsolePhase.error, null, 1),
          reason: '$query',
        );
        // A change of access comes before the missing evidence.
        accept = false;
        controller.show(defaultIncidentQuery);
        controller.show(query);
        await flush();
        expect((controller.phase, shown()), (ConsolePhase.live, null));
        accept = true;
        controller.show(defaultIncidentQuery);
      }

      api.nextSnapshot = () async => fresh;
      controller.show(query);
      await flush();
      expect((controller.phase, shown()), (ConsolePhase.live, '2'));
      final read = controller.lastRead;
      now = now.add(const Duration(seconds: 1));
      api.pages.add(
        () async => changes(old(), updates: [incident('3')], more: true),
      );
      await controller.pull();
      expect(
        (controller.phase, shown(), controller.openTotal, controller.lastRead),
        (ConsolePhase.error, '2', 4, read),
      );
      expect(controller.window?.selectedNames, isEmpty);
      expect(controller.updatedRow('3'), isNull);
      final snapshots = api.snapshots;
      timers.fireSafety();
      await flush();
      expect((controller.phase, shown()), (ConsolePhase.live, '2'));
      expect((api.snapshots, api.queries.last), (snapshots + 1, query));
      api.nextSnapshot = () async => old();
      controller.show(defaultIncidentQuery);
      await flush();
    }
  });

  group('PV19 One outstanding write', () {
    final night = view('Night', '/incidents?q=night');

    test('PV19 One outstanding write', () async {
      api.initial = window([incident('1')], views: [night]);
      await controller.start();
      final list = controller.window;
      final gates = <Completer<void>>[];
      api.onViewChange = () => (gates..add(Completer())).last.future;
      IncidentConsoleException refusal(String code) =>
          IncidentConsoleException(code: code);
      for (final (error, answer, reads) in [
        (null, ViewAnswer.done, 1),
        (refusal('view_limit'), ViewAnswer.full, 1),
        (refusal('duplicate_view_name'), ViewAnswer.duplicate, 0),
        (refusal('invalid_view_name'), ViewAnswer.invalid, 0),
        (refusal('invalid_view_description'), ViewAnswer.invalid, 0),
        (refusal('console_read_failed'), ViewAnswer.unknown, 1),
        (const ServerpodClientNetworkException('x'), ViewAnswer.unknown, 1),
        (StateError('no answer'), ViewAnswer.unknown, 1),
      ]) {
        for (final change in [
          () => controller.saveView('Disks'),
          () => controller.removeView('id-Night'),
        ]) {
          final (sent, read) = (api.viewChanges.length, api.queries.length);
          final pending = change();
          expect(controller.changingViews, isTrue);
          expect(await controller.saveView('Second'), isNull);
          expect(await controller.removeView('second'), isNull);
          expect(
            (api.viewChanges.length, api.queries.length),
            (
              sent + 1,
              read,
            ),
          );
          error == null
              ? gates.last.complete()
              : gates.last.completeError(error);
          expect(await pending, answer, reason: '$error');
          await flush();
          expect(controller.changingViews, isFalse);
          expect(
            (api.viewChanges.length, api.queries.length),
            (
              sent + 1,
              read + reads,
            ),
          );
          expect(controller.phase, ConsolePhase.live);
        }
      }
      expect(api.viewChanges.take(2), [
        ['Disks', '/incidents'],
        ['id-Night'],
      ]);
      expect(controller.window?.rows, list?.rows);

      // A list that was asked for before the change cannot show it.
      final early = Completer<ConsoleIncidentFeed>();
      api.pages.add(() => early.future);
      unawaited(controller.pull());
      await flush();
      final saving = controller.saveView('Disks');
      gates.last.complete();
      expect(await saving, ViewAnswer.done);
      final both = [view('Disks', '/incidents'), night];
      api.initial = window([incident('1')], views: both);
      early.complete(changes(window([incident('1')], views: [night])));
      await flush();
      expect(controller.savedViews, both);
    });

    test('PV19 another choice while it waits', () async {
      api.initial = window([], matchedOpen: 0, matchedEnded: 0, views: []);
      await controller.start();
      controller.show(defaultIncidentQuery.copyWith(status: .open));
      await flush();
      final gate = Completer<void>();
      api.onViewChange = () => gate.future;
      final saving = controller.saveView('Open');
      controller.show(defaultIncidentQuery.copyWith(severity: .error));
      await flush();
      final reads = api.queries.length;
      gate.complete();
      expect(await saving, ViewAnswer.done);
      await flush();
      expect(api.viewChanges.single, ['Open', '/incidents?st=open']);
      expect(api.queries.skip(reads), [
        defaultIncidentQuery.copyWith(severity: .error),
      ]);
    });
  });

  test('PV20 Session and version', () async {
    final night = view('Night', '/incidents?q=night');
    var accept = true;
    controller.dispose();
    IncidentFeedController start() => controller = IncidentFeedController(
      api: api,
      clock: () => now,
      timerFactory: timers.create,
      nextInt: draw,
      accepts: (_) => accept,
    );
    (bool, List<String>?, bool) views() => (
      controller.viewsKnown,
      controller.savedViews?.map((view) => view.name).toList(),
      controller.canChangeViews,
    );
    const nothing = (false, null, false);
    start();
    expect(views(), nothing);
    expect(await controller.saveView('Early'), isNull);

    // Other rights count before anything else in the answer.
    accept = false;
    api.initial = window([incident('1')], views: [night]);
    await controller.start();
    expect(views(), nothing);
    accept = true;
    await controller.pull();
    expect(
      (views().$1, views().$2?.join(), views().$3),
      (true, 'Night', true),
    );

    // They stay while another choice loads and when it fails.
    final next = Completer<ConsoleIncidentSnapshot>();
    api.nextSnapshot = () => next.future;
    controller.show(defaultIncidentQuery.copyWith(status: .ended));
    await flush();
    expect((controller.window, views().$2?.join()), (null, 'Night'));
    next.completeError(StateError('failed'));
    await flush();
    expect(controller.phase, ConsolePhase.error);
    expect((views().$2?.join(), views().$3), ('Night', true));

    // A server without them says so, whether or not its list can be used.
    for (final query in [
      defaultIncidentQuery,
      defaultIncidentQuery.copyWith(status: .open),
    ]) {
      api.nextSnapshot = () async => window([incident('1')], views: [night]);
      controller.show(defaultIncidentQuery.copyWith(severity: .error));
      await flush();
      expect(views().$2?.join(), 'Night');
      api.nextSnapshot = () async => window([incident('1')]);
      controller.show(query);
      await flush();
      expect(views(), (true, null, false), reason: '$query');
      expect(
        controller.window?.rows.length,
        query == defaultIncidentQuery ? 1 : null,
      );
      expect(await controller.saveView('Old'), isNull);
    }
    expect(api.viewChanges, isEmpty);

    // Only a live connection can change them.
    api.nextSnapshot = null;
    controller.show(defaultIncidentQuery.copyWith(group: .team));
    controller.show(defaultIncidentQuery);
    await flush();
    await api.streams.last.close();
    expect((views().$2?.join(), views().$3), ('Night', false));
    expect(await controller.removeView(night.id), isNull);
    fire(const Duration(seconds: 1));
    expect((controller.phase, views().$3), (ConsolePhase.reconnecting, false));
    await flush();
    expect(views().$3, isTrue);

    // A refusal and a late answer after it leave nothing behind.
    for (final refused in [true, false]) {
      if (!refused) {
        controller.dispose();
        start();
        await controller.start();
      }
      final gate = Completer<void>();
      api.onViewChange = () => gate.future;
      final late = controller.saveView('Late');
      if (refused) {
        gate.completeError(ServerpodClientUnauthorized());
      } else {
        api.pages.add(
          () async => throw ServerpodClientUnauthorized(),
        );
        await controller.pull();
      }
      await flush();
      expect(controller.phase, ConsolePhase.denied);
      expect((views(), controller.changingViews), (nothing, false));
      final reads = api.queries.length;
      if (!refused) gate.complete();
      expect(await late, isNull);
      await flush();
      expect((views(), api.queries.length), (nothing, reads));
    }
    expect(api.viewChanges, hasLength(2));
  });

  group('NF19 Ignore obsolete lookups', () {
    /// The menu requests that are not answered yet, oldest first.
    final asked = <Completer<ConsoleNameResult>>[];
    late IncidentNameLookup menu;
    var open = false;
    void close() {
      if (open) menu.dispose();
      open = false;
    }

    void openMenu([ConsoleChoiceKind kind = .team]) {
      close();
      menu = controller.lookUp(kind);
      open = true;
    }

    setUp(() async {
      asked.clear();
      api
        ..initial = window([incident('1')])
        ..names = (_, _) {
          final answer = Completer<ConsoleNameResult>();
          asked.add(answer);
          return answer.future;
        };
      await controller.start();
    });
    tearDown(close);

    Future<void> answer(
      Map<String, String> names, {
      bool more = false,
      ConsoleChoiceKind kind = .team,
      String stamp = 'a',
    }) async {
      asked
          .removeAt(0)
          .complete(nameResult(kind, names, more: more, stamp: stamp));
      await flush();
    }

    Future<void> fail(Object error) async {
      asked.removeAt(0).completeError(error);
      await flush();
    }

    /// Ends the pause after the last key. No other timer may be waiting.
    void pause() {
      final waiting = timers.timers.where(
        (t) => t.isActive && t.duration == const Duration(milliseconds: 300),
      );
      waiting.single.fire();
    }

    List<String> texts() => [for (final (_, text) in api.lookups) text];
    (String, NameStatus) says() =>
        (menu.names.map((name) => name.id).join(' '), menu.status);

    test('NF19 Ignore obsolete lookups', () async {
      // Typed while the first request runs: no second one, no unfiltered name.
      openMenu();
      expect(says(), ('', NameStatus.loading));
      menu
        ..type('s')
        ..type('su');
      pause();
      expect(says(), ('', NameStatus.loading));
      expect(texts(), ['']);
      final seen = <String>[];
      menu.addListener(() => seen.add(says().$1));
      await answer({'net': 'Network', 'sup': 'Support', 'k': 'Su'});
      expect(says(), ('sup k', NameStatus.ready));
      expect(seen.toSet(), {'sup k'});
      expect(texts(), ['']);

      // A complete first answer serves every later text after the pause.
      menu.type('sup');
      expect(says(), ('sup', NameStatus.narrowing));
      pause();
      expect(says(), ('sup', NameStatus.ready));
      menu.type('n');
      expect(says(), ('', NameStatus.narrowing));
      pause();
      expect(says(), ('net', NameStatus.ready));
      menu.type('');
      expect(says(), ('net sup k', NameStatus.ready));
      expect(timers.timers.last.isActive, isFalse);
      expect(texts(), ['']);

      // Of more than 50 only the server knows the rest, one text at a time.
      openMenu();
      await answer({'a1': 'Alpha', 'b1': 'Beta'}, more: true);
      expect(menu.more, isTrue);
      menu.type('a');
      expect((says(), menu.more), (('a1', NameStatus.narrowing), false));
      pause();
      expect(texts().skip(1), ['', 'a']);
      menu.type('b');
      pause();
      menu.type('a');
      expect(texts().skip(1), ['', 'a'], reason: 'one at a time');
      await answer({'old': 'A from the first time'});
      expect(says(), ('', NameStatus.narrowing));
      pause();
      expect(texts().skip(1), ['', 'a', 'a']);
      menu.type('ab');
      pause();
      menu.type('abc');
      pause();
      await fail(IncidentConsoleException(code: 'console_read_busy'));
      expect(says(), ('', NameStatus.narrowing));
      expect(texts().skip(1), ['', 'a', 'a', 'abc'], reason: 'newest only');
      await answer({'abc': 'Abc'}, more: true);
      expect((says(), menu.more), (('abc', NameStatus.ready), true));
      menu.type('');
      expect((says(), menu.more), (('a1 b1', NameStatus.ready), true));
      expect(timers.timers.last.isActive, isFalse);
    });

    test('NF19 both sides compare alike', () async {
      final cases =
          jsonDecode(
                File(
                  '../correlia_server/test/fixtures/incident_names.json',
                ).readAsStringSync(),
              )
              as Map<String, Object?>;
      Iterable<Map<String, Object?>> rows(String name) =>
          (cases[name]! as List<Object?>).cast();
      Map<String, String> names(String name) => {
        for (final row in rows(name)) '${row['id']}': '${row['label']}',
      };
      final teams = names('teams');
      final all = {
        for (final id in cases['opening']! as List<Object?>) '$id': teams[id]!,
      };
      openMenu();
      await answer(all);
      for (final row in rows('ascii')) {
        menu.type('${row['prefix']}');
        pause();
        final ids = (row['ids']! as List<Object?>).join(' ');
        expect(says(), (ids, NameStatus.ready), reason: '$row');
      }
      expect(texts(), ['']);

      // For any other letter the server compares, even in a short list.
      menu.type('\u00e9');
      pause();
      expect(says(), ('', NameStatus.narrowing));
      await answer({'s1': ' lead'});
      expect(says(), ('s1', NameStatus.ready));
      openMenu();
      await answer({...all, ...names('accented')});
      menu.type('st');
      expect(says().$2, NameStatus.narrowing);
      pause();
      await answer({'storage': 'Storage'});
      expect(texts(), ['', '\u00e9', '', 'st']);

      // A person's ID is not something to type, and a source's ID is.
      for (final (kind, found) in [
        (ConsoleChoiceKind.owner, ''),
        (ConsoleChoiceKind.source, testSource),
      ]) {
        openMenu(kind);
        await answer({testSource: 'west@example.test'}, kind: kind);
        menu.type(testSource.substring(0, 5).toUpperCase());
        pause();
        expect(says(), (found, NameStatus.ready), reason: kind.name);
      }
    });

    test('NF19 a new visit owes nothing to the last', () async {
      final read = controller.lastRead;
      openMenu();
      menu.type('a');
      openMenu();
      expect(timers.timers.last.isActive, isFalse);
      expect(texts(), ['', ''], reason: 'the server may still be busy');
      var notified = 0;
      menu.addListener(() => notified++);
      await fail(noSession);
      expect((notified, controller.phase), (0, ConsolePhase.live));
      await answer({'b': 'B'});
      expect(says(), ('b', NameStatus.ready));

      // Another choice, or the same through history, ends what was asked.
      for (final error in [null, noSession]) {
        openMenu();
        controller
          ..show(disk)
          ..show(defaultIncidentQuery);
        error == null
            ? await answer({'late': 'Late'}, stamp: 'other')
            : await fail(error);
        expect(says(), ('', NameStatus.loading));
        expect(controller.phase, ConsolePhase.live);
      }
      close();
      await flush();

      // Offline it keeps the text and asks again once the list is back.
      openMenu();
      await answer({'a': 'A', 'b': 'B'});
      menu.type('b');
      await api.streams.last.close();
      expect(says(), ('', NameStatus.offline));
      menu.type('a');
      expect(says(), ('', NameStatus.offline));
      final asks = texts().length;
      timers.timers.lastWhere((t) => t.isActive).fire();
      await flush();
      expect(controller.phase, ConsolePhase.live);
      expect(texts().skip(asks), ['']);
      await answer({'a': 'A', 'b': 'B'});
      expect(says(), ('a', NameStatus.ready));
      expect(controller.lastRead, read);
    });

    test('NF19 a lookup leaves the list alone', () async {
      // A busy menu waits for the reader and not with the list.
      unawaited(signal());
      await flush();
      final wake = timers.timers.last;
      final draws = drawn;
      openMenu();
      for (final (error, status) in [
        (IncidentConsoleException(code: 'console_read_busy'), NameStatus.busy),
        (
          IncidentConsoleException(code: 'console_read_failed'),
          NameStatus.failed,
        ),
        (ServerpodClientNotFound(), NameStatus.failed),
        (const ServerpodClientNetworkException('offline'), NameStatus.failed),
      ]) {
        final asks = texts().length;
        await fail(error);
        expect(says(), ('', status), reason: '$error');
        expect((wake.isActive, drawn), (true, draws));
        expect(controller.phase, ConsolePhase.live);
        expect(texts(), hasLength(asks));
        menu.retry();
        menu.retry();
        expect(menu.status, NameStatus.loading);
        expect(texts(), hasLength(asks + 1));
      }
      menu.type('x');
      await fail(IncidentConsoleException(code: 'console_read_busy'));
      expect(menu.status, NameStatus.loading);
      pause();
      expect(texts().last, 'x', reason: 'a failed first request is no list');
      await fail(IncidentConsoleException(code: 'console_read_busy'));
      menu.retry();
      expect(texts().last, 'x');
      await answer({'x': 'X'});
      expect(says(), ('x', NameStatus.ready));

      // A text that the server refuses is not sent.
      for (final wrong in ['x' * 255, 'a\n', 'a\ud800']) {
        final asks = texts().length;
        menu.type('y');
        menu.type(wrong);
        expect(timers.timers.last.isActive, isFalse);
        expect(says(), ('', NameStatus.invalid));
        expect(texts(), hasLength(asks));
      }
      menu.type('\u{1d4d0}' * 254);
      expect(menu.status, NameStatus.narrowing);

      // Nothing follows a menu that closed or a list that ended.
      final asks = texts().length;
      pause();
      menu.type('z');
      final timer = timers.timers.last;
      close();
      expect(timer.isActive, isFalse);
      await answer({'z': 'Z'});
      expect(texts(), hasLength(asks + 1));
      expect((wake.isActive, api.queries.length), (true, 1));
      wake.fire();
      await flush();
      expect(api.queries, hasLength(2));
    });

    test('NF19 current rights come before names', () async {
      final stamps = <String>[];
      controller.dispose();
      controller = IncidentFeedController(
        api: api,
        timerFactory: timers.create,
        nextInt: draw,
        accepts: (stamp) {
          stamps.add(stamp);
          return stamp == 'a';
        },
      );
      await controller.start();
      openMenu();
      menu.type('b');
      await answer({'b': 'B'}, stamp: 'b');
      expect(stamps, ['a', 'b']);
      expect(says(), ('', NameStatus.loading));
      openMenu();
      await fail(noSession);
      expect(controller.phase, ConsolePhase.denied);
      expect(says(), ('', NameStatus.loading));
    });
  });

  for (final (name, query) in [
    ('SG11 Quiet and saturated searches', disk),
    ('SG11-G Quiet and busy grouped reads', disk.copyWith(group: .owner)),
  ]) {
    test(name, () async {
      api.initial = matches(
        [incident('1')],
        reasons: {'1': true},
        groups: query.group == null ? null : {'': 1},
      );
      controller.show(query);
      await controller.start();
      int active() => timers.timers.where((t) => t.isActive).length;
      final waiting = active();
      for (var check = 1; check <= 2; check++) {
        timers.fireSafety();
        await flush();
        expect((api.feeds.length, active()), (check, waiting));
      }

      // Two refused checks keep the rows, the query and one retry.
      api.pages.addAll([() async => refuse(), () async => refuse()]);
      timers.fireSafety();
      await flush();
      timers.fireLatest();
      await flush();
      expect((controller.phase, shown()), (ConsolePhase.live, '1'));
      expect((api.feeds.length, active()), (4, waiting + 1));
      timers.fireLatest();
      await flush();
      expect((api.feeds.length, active()), (5, waiting));
      expect(api.queries.toSet(), {query});
      expect((api.streams.length, api.snapshots), (1, 1));
    });
  }

  test('SG18 Busy, offline and lost access', () async {
    api.initial = matches([incident('1')], reasons: {});
    controller.show(disk);
    await controller.start();
    final later = disk.copyWith(until: '2026-12-30T13:10:00Z');
    for (final code in ['invalid_until', 'console_read_failed']) {
      controller.show(disk);
      await flush();
      expect(shown(), '1', reason: code);
      final (reads, draws) = (api.queries.length, drawn);
      api.nextSnapshot = () async => throw IncidentConsoleException(code: code);
      controller.show(later);
      await flush();
      void failed(int times) {
        expect(
          (controller.phase, controller.window, controller.openTotal),
          (ConsolePhase.error, null, 4),
          reason: code,
        );
        expect(controller.retryDelay, const Duration(seconds: 10));
        expect(api.queries.skip(reads), List.filled(times, later));
      }

      failed(1);
      await controller.pull();
      failed(2);
      timers.fireSafety();
      await flush();
      failed(3);
      expect(drawn, draws, reason: 'no wait of its own');
      api.nextSnapshot = null;
      timers.fireSafety();
      await flush();
      expect((controller.phase, shown()), (ConsolePhase.live, '1'));
    }

    // A search is one more choice, so an old answer or error does nothing.
    for (final error in [null, 'invalid_q', 'console_read_busy']) {
      final late = Completer<ConsoleIncidentFeed>();
      api.pages.add(() => late.future);
      controller.show(later);
      await flush();
      unawaited(controller.pull());
      await flush();
      controller
        ..show(disk)
        ..show(later)
        ..show(disk);
      error == null
          ? late.complete(changes(matches([incident('9')], open: 9)))
          : late.completeError(IncidentConsoleException(code: error));
      await flush();
      expect((controller.phase, shown()), (ConsolePhase.live, '1'));
      expect((controller.openTotal, api.queries.last), (4, disk));
    }
  });

  test('SG18-G Recovery and replacement', () async {
    final grouped = disk.copyWith(group: .team);
    final answer = matches([incident('1')], reasons: {}, groups: {'team': 1});
    api.initial = answer;
    controller.show(grouped);
    await controller.start();
    for (final other in <ConsoleIncidentGroup?>[null, .rule, .owner]) {
      for (final error in [null, 'invalid_q', 'console_read_busy']) {
        final reason = '$other $error';
        final late = Completer<ConsoleIncidentFeed>();
        api.pages.add(() => late.future);
        unawaited(controller.pull());
        await flush();
        controller
          ..show(grouped.copyWith(group: other))
          ..show(grouped);
        error == null
            ? late.complete(
                changes(
                  matches(
                    [incident('9')],
                    open: 9,
                    reasons: {},
                    groups: {'team': 9},
                  ),
                ),
              )
            : late.completeError(IncidentConsoleException(code: error));
        await flush();
        expect(
          (controller.phase, shown(), controller.openTotal),
          (ConsolePhase.live, '1', 4),
          reason: reason,
        );
        expect(controller.window?.groupCounts, {'team': 1}, reason: reason);
        expect(api.queries.last, grouped, reason: reason);
      }
    }

    // Offline, only the last choice counts, and its first answer replaces all.
    final reads = api.queries.length;
    api.nextSnapshot = () async => throw lostReply;
    controller.show(grouped.copyWith(group: .rule));
    await flush();
    expect((controller.phase, shown()), (ConsolePhase.offline, null));
    controller.show(grouped.copyWith(group: .owner));
    api.nextSnapshot = () async =>
        matches([incident('2')], reasons: {}, groups: {'': 1});
    timers.fireLatest();
    await flush();
    expect((controller.phase, shown()), (ConsolePhase.live, '2'));
    expect(api.queries.skip(reads).toSet(), {
      grouped.copyWith(group: .rule),
      grouped.copyWith(group: .owner),
    });
  });

  test('SR5 Signals during a busy member read', () async {
    api.initial = window([incident('1')]);
    await controller.start();
    api.details.add(() async => refuse());
    unawaited(controller.open('1'));
    await flush();
    final retry = timers.timers.last;
    final feeds = api.feeds.length;
    await signal(3);
    expect((api.feeds.length, retry.isActive), (feeds, true));
    retry.fire();
    await flush();
    expect(api.feeds.length, feeds + 1);
  });

  test('SR1 Signals keep coming', () async {
    await controller.start();
    expect(drawn, 0);
    for (final wait in [0, 1000]) {
      waits.addAll([wait, wait, wait]);
      final draws = drawn;
      final reads = api.feeds.length;
      final idle = await signal(3);
      await signal();
      // Even a wait of zero is a timer and not a direct read.
      expect(
        (idle.duration.inMilliseconds, drawn, api.feeds.length),
        (wait, draws + 1, reads),
      );
      idle.fire();
      await flush();
      expect(api.feeds.length, reads + 1);

      for (final expiresFirst in [true, false]) {
        final reason = '$wait ms, expires first: $expiresFirst';
        final reply = Completer<ConsoleIncidentFeed>();
        api.pages.add(() => reply.future);
        final running = controller.pull();
        final during = await signal(3);
        final reads = api.feeds.length;
        final draws = drawn;
        final cursor = 'v1.$wait.$expiresFirst';
        if (expiresFirst) during.fire();
        await flush();
        expect(api.feeds.length, reads, reason: 'no overlap, $reason');
        reply.complete(changes(window([], cursor: cursor)));
        await running;
        if (!expiresFirst) {
          await signal(3);
          expect((api.feeds.length, drawn), (reads, draws), reason: reason);
          expect(during.isActive, isTrue, reason: reason);
          during.fire();
        }
        await flush();
        expect(api.feeds.length, reads + 1, reason: reason);
        expect(api.feeds.last, cursor, reason: reason);
      }
    }
  });

  test('SR2 Earlier work wins', () async {
    final first = controller.start();
    expect((api.snapshots, drawn), (1, 0));
    await first;
    FakeTimer safety() => timers.timers.singleWhere(
      (t) => t.isActive && t.duration == const Duration(seconds: 10),
    );
    for (final tick in [false, true]) {
      final wake = await signal();
      final reads = api.feeds.length;
      final next = safety();
      tick ? next.fire() : unawaited(controller.pull());
      expect(api.feeds.length, reads + 1, reason: 'reads at once');
      await flush();
      expect(wake.isActive, isFalse);
      expect(identical(safety(), next), !tick);

      // The consumed wait does not hold back the next one.
      (await signal()).fire();
      await flush();
      expect(api.feeds.length, reads + 2);
    }
    expect(drawn, 4);
  });

  test('SR3 A view ends or loses contact', () async {
    final ends = <String, void Function(IncidentFeedController)>{
      'sign-out': (_) => api.streams.last.addError(noSession),
      'denial': (_) => api.streams.last.addError(ServerpodClientForbidden()),
      'disposal': (view) => view.dispose(),
      'lost contact': (_) => unawaited(api.streams.last.close()),
    };
    for (final MapEntry(key: name, value: end) in ends.entries) {
      for (final busy in [false, true]) {
        final reason = '$name, busy: $busy';
        api = FakeIncidentApi();
        timers = FakeTimers();
        final view = IncidentFeedController(
          api: api,
          timerFactory: timers.create,
          nextInt: draw,
        );
        await view.start();
        final late = Completer<ConsoleIncidentFeed>();
        api.pages.add(busy ? () async => refuse() : () => late.future);
        unawaited(view.pull());
        await flush();
        final waiting = busy ? timers.timers.last : await signal();
        final draws = drawn;
        final calls = api.queries.length;
        end(view);
        await flush();
        expect(waiting.isActive, isFalse, reason: reason);
        late.complete(changes(window([])));
        await flush();
        expect(api.queries.length, calls, reason: reason);
        if (name == 'lost contact') {
          fire(const Duration(seconds: 1));
          expect((api.snapshots, drawn), (2, draws), reason: reason);
          await flush();
          (await signal()).fire();
          await flush();
          expect(api.queries.length, calls + 2, reason: reason);
        } else {
          expect(timers.timers.where((t) => t.isActive), isEmpty);
        }
        if (name != 'disposal') view.dispose();
        await api.close();
      }
    }
  });

  test('SR4 Another choice', () async {
    api.initial = matches([incident('1')]);
    await controller.start();
    final newest = defaultIncidentQuery.copyWith(sort: .newest);
    for (final busy in [false, true]) {
      for (final choices in [
        [critical],
        [newest],
        [null],
        [null, critical],
        [open, critical, open],
      ]) {
        final reason = '$choices, busy: $busy';
        controller.show(defaultIncidentQuery);
        await controller.pull();
        final running = Completer<ConsoleIncidentFeed>();
        api.pages.add(busy ? () async => refuse() : () => running.future);
        unawaited(controller.pull());
        await flush();
        final waiting = busy ? timers.timers.last : await signal();
        final before = api.queries.length;
        choices.forEach(controller.show);
        expect(waiting.isActive, isFalse, reason: reason);
        await flush();
        if (!busy) {
          expect(api.queries.length, before, reason: 'no overlap, $reason');
          running.complete(changes(api.initial));
          await flush();
        }
        final latest = choices.last;
        expect(api.queries.skip(before).toSet(), {?latest}, reason: reason);

        // Only a valid view waits again.
        final (reads, draws) = (api.queries.length, drawn);
        final next = await signal();
        expect(drawn - draws, latest == null ? 0 : 1, reason: reason);
        if (latest != null) next.fire();
        await flush();
        expect(api.queries.length - reads, latest == null ? 0 : 1);
      }
    }
  });

  test('SR5 Busy is not a new wake', () async {
    var version = 1;
    api.initial = window([incident('1')]);
    await controller.start();
    (int, int, int) calls() =>
        (api.feeds.length, api.requests.length, api.refreshes.length);
    for (final wait in [0, 1000]) {
      for (final signals in [false, true]) {
        for (final kind in ['list', 'member', 'refresh']) {
          final reason = '$kind, $wait ms, signals: $signals';
          controller.collapse('1');
          waits.add(wait);
          final draws = drawn;
          switch (kind) {
            case 'list':
              api.pages.add(() async => refuse());
              await controller.pull();
            case 'member':
              api.details.add(() async => refuse());
              unawaited(controller.open('1'));
            case 'refresh':
              api.details.add(() async => members([member('10')]));
              await controller.open('1');
              api
                ..initial = window([incident('1', version: ++version)])
                ..pendingRefreshes.add(() async => refuse());
              await controller.pull();
          }
          await flush();
          final retry = timers.timers.last;
          final (feeds, requests, refreshes) = calls();
          if (signals) {
            await signal(3);
            timers.fireSafety();
            await flush();
          }
          expect(calls(), (feeds, requests, refreshes), reason: reason);
          expect(controller.window!.rows.single.id, '1');
          expect(
            (retry.isActive, retry.duration.inMilliseconds, drawn),
            (true, wait, draws + 1),
            reason: reason,
          );
          retry.fire();
          await flush();
          expect(calls(), (
            feeds + (kind == 'list' || signals ? 1 : 0),
            requests + (kind == 'member' ? 1 : 0),
            refreshes + (kind == 'refresh' ? 1 : 0),
          ), reason: reason);
          expect(drawn, draws + 1, reason: reason);
        }
      }
    }

    // A wait that began before the refusal becomes one list read. A second
    // refusal draws again.
    controller.collapse('1');
    final reply = Completer<ConsoleIncidentMembers>();
    api.details.addAll([() => reply.future, () async => refuse()]);
    unawaited(controller.open('1'));
    final wake = await signal();
    final (feeds, requests, _) = calls();
    final draws = drawn;
    reply.completeError(IncidentConsoleException(code: 'console_read_busy'));
    await flush();
    expect((wake.isActive, drawn), (false, draws + 1));
    for (final retry in [1, 2]) {
      timers.timers.last.fire();
      await flush();
      expect(drawn, draws + 2);
      expect(calls().$2, requests + retry);
    }
    expect(calls().$1, feeds + 1);
    expect(controller.panel('1')!.loading, isFalse);
  });
}
