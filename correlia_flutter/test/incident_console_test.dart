import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/incident_feed_controller.dart';
import 'package:correlia_flutter/src/incident_list_page.dart';
import 'package:correlia_flutter/src/incident_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';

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
      timerFactory: timers.create,
      clock: () => now,
    );
  });
  tearDown(() async {
    controller.dispose();
    await api.close();
  });

  Finder row(String id) => find.byKey(ValueKey('incident-$id'));
  Future<void> show(
    WidgetTester tester,
    ConsoleIncidentSnapshot snapshot, {
    double width = 1440,
    double scale = 1,
    bool dark = false,
  }) async {
    api.initial = snapshot;
    await tester.binding.setSurfaceSize(Size(width, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 900),
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: Scaffold(body: IncidentListPage(controller: controller)),
        ),
      ),
    );
    unawaited(controller.start());
    await tester.pump();
  }

  Future<void> expand(WidgetTester tester, String id) async {
    if (row(id).evaluate().isEmpty) {
      await tester.scrollUntilVisible(row(id), 180);
    }
    await tester.ensureVisible(row(id));
    await tester.pump();
    await tester.tap(row(id));
    await tester.pumpAndSettle();
  }

  Future<void> update(WidgetTester tester, ConsoleIncidentSnapshot next) async {
    api.initial = next;
    await controller.pull();
    await tester.pump();
  }

  testWidgets('ui3_first_snapshot_is_pending_or_empty', (tester) async {
    final pending = Completer<ConsoleIncidentSnapshot>();
    api.nextSnapshot = () => pending.future;
    await show(tester, window([]));
    expect(find.text('Loading incidents'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is ConsoleSkeleton && w.height == 40),
      findsNWidgets(14),
    );
    pending.complete(window([], hasRules: false));
    await tester.pumpAndSettle();
    expect(find.text('No correlation rules are configured'), findsOneWidget);
    expect(find.text('No incidents'), findsOneWidget);
    await update(tester, window([]));
    expect(find.text('No incidents yet'), findsOneWidget);
  });

  testWidgets('ui4_complete_list_and_no_open_incident', (tester) async {
    await show(
      tester,
      window([incident('1'), incident('2', status: 'resolved')]),
    );
    expect(find.text('1 open, 1 resolved or closed'), findsOneWidget);
    await update(
      tester,
      window([
        incident('1', status: 'resolved'),
        incident('2', status: 'resolved'),
      ]),
    );
    expect(find.text('0 open, 2 resolved or closed'), findsOneWidget);
    expect(find.text('No incident is open.'), findsOneWidget);
  });

  testWidgets(
    'ui5_the_500_limit_distinguishes_omitted_open_and_ended_incidents',
    (tester) async {
      await show(
        tester,
        window([incident('1'), incident('2', status: 'resolved')], ended: 1002),
      );
      expect(
        find.text('2 of 1,003 incidents shown. All open ones are included.'),
        findsOneWidget,
      );
      expect(
        find.text('1,001 older resolved and closed incidents are not shown.'),
        findsOneWidget,
      );
      await update(
        tester,
        window([incident('1'), incident('3')], open: 112, ended: 1698),
      );
      expect(
        find.text('2 of 1,810 incidents shown. 110 open ones are missing.'),
        findsOneWidget,
      );
      expect(
        find.text(
          '110 open and 1,698 resolved and closed incidents are not shown.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('ui6_values_update_but_rows_wait', (tester) async {
    await show(tester, window([incident('1'), incident('2')]));
    await expand(tester, '1');
    await update(
      tester,
      window([
        incident('3'),
        incident('2'),
        incident('1', status: 'resolved', firing: 0, version: 2),
      ]),
    );
    expect(find.text('Show changes'), findsOneWidget);
    expect(row('3'), findsNothing);
    expect(
      find.descendant(of: row('1'), matching: find.text('Resolved')),
      findsOneWidget,
    );
    expect(find.text('Open 2'), findsOneWidget);
    expect(find.text('Resolved and closed 1'), findsOneWidget);
  });

  testWidgets('ui7_show_changes_preserves_the_readers_place', (tester) async {
    await show(tester, window([incident('1'), incident('2')]));
    await expand(tester, '1');
    await update(tester, window([incident('3'), incident('1'), incident('2')]));
    await tester.tap(find.text('Show changes'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: row('3'), matching: find.text('New')),
      findsOneWidget,
    );
    expect(controller.panel('1'), isNotNull);
    expect(
      tester.getTopLeft(row('3')).dy,
      lessThan(tester.getTopLeft(row('1')).dy),
    );
  });

  testWidgets('ui8_an_expanded_row_falls_outside_the_current_window', (
    tester,
  ) async {
    api.details.add(
      () async => members([member('10', summary: 'Frozen member')]),
    );
    await show(tester, window([incident('1'), incident('2')]));
    await expand(tester, '1');
    await update(tester, window([incident('2')]));
    expect(
      find.textContaining('no longer among the 500 listed'),
      findsOneWidget,
    );
    expect(find.text('Frozen member'), findsOneWidget);
    expect(find.text('Open 1'), findsOneWidget);
    await tester.tap(find.text('Collapse incident'));
    await tester.pumpAndSettle();
    expect(row('1'), findsNothing);
  });

  testWidgets('ui9_ownership_and_severity_are_separate_from_status', (
    tester,
  ) async {
    final unknown = incident('1').copyWith(
      currentSeverity: 'unknown',
      peakSeverity: 'error',
      owner: 'relay',
    );
    await show(
      tester,
      window([unknown, incident('2', status: 'closed', firing: 0)]),
    );
    expect(
      find.descendant(of: row('1'), matching: find.text('Open')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row('1'), matching: find.text('relay')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row('2'), matching: find.text('None')),
      findsOneWidget,
    );
    await expand(tester, '1');
    expect(
      find.text(
        'Unknown. No firing alert has a known severity in this incident. The peak was error.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('ui10_resolved_is_conditional_on_observed_time_and_rule_state', (
    tester,
  ) async {
    final at = testNow.subtract(const Duration(hours: 1));
    final resolved = incident(
      '1',
      status: 'resolved',
      firing: 0,
    ).copyWith(resolvedAt: at, canReopen: true, ruleState: 'edited');
    await show(tester, window([resolved]));
    await expand(tester, '1');
    expect(
      find.textContaining('and still grouped by the same values.'),
      findsOneWidget,
    );
    await update(tester, window([resolved.copyWith(ruleState: 'removed')]));
    expect(
      find.textContaining('already being processed when its rule was removed.'),
      findsOneWidget,
    );
    await update(
      tester,
      window([resolved.copyWith(canReopen: false, ruleState: 'removed')]),
    );
    expect(find.textContaining('It does not reopen.'), findsOneWidget);
    expect(
      find.textContaining('already being processed when its rule was removed.'),
      findsNothing,
    );
  });

  testWidgets('ui11_close_and_merge_explain_different_histories', (
    tester,
  ) async {
    await show(
      tester,
      window([
        incident(
          '1',
          status: 'closed',
        ).copyWith(closedAt: testNow, closedBy: 'closer', firingAtClose: 2),
        incident(
          '2',
          status: 'closed',
          firing: 0,
        ).copyWith(closedAt: testNow, closedBy: 'closer', firingAtClose: 0),
        incident(
          '3',
          status: 'closed',
          firing: 0,
        ).copyWith(closedAt: testNow, closedBy: 'merger', mergedInto: '1'),
      ]),
    );
    await expand(tester, '1');
    expect(find.textContaining('2 alerts were still firing.'), findsOneWidget);
    controller.collapse('1');
    await tester.pump();
    await expand(tester, '2');
    expect(find.textContaining('No alert was firing.'), findsOneWidget);
    controller.collapse('2');
    await tester.pump();
    await expand(tester, '3');
    expect(
      find.textContaining('The alerts that were firing moved there.'),
      findsOneWidget,
    );
  });

  testWidgets('ui12_split_successor_and_manual_relationships_are_distinct', (
    tester,
  ) async {
    final linked = ConsoleIncidentRelation(
      incidentId: '2',
      kind: 'manual',
      outgoing: true,
      crossed: false,
      occurredAt: testNow,
      openedAt: testNow,
    );
    api.details.add(() async => members([], related: [linked]));
    await show(tester, window([incident('1')]));
    await expand(tester, '1');
    expect(
      find.textContaining('below its rule\'s threshold and not listed'),
      findsOneWidget,
    );
    api.refreshResult = ConsoleIncidentMemberRefresh(
      rows: [],
      related: [linked.copyWith(crossed: true)],
    );
    await update(tester, window([incident('1', version: 2), incident('2')]));
    expect(find.bySemanticsLabel('Open incident 2'), findsOneWidget);
  });

  testWidgets('ui13_reopened_facts_do_not_guess_at_missing_history', (
    tester,
  ) async {
    final reopened = incident('1').copyWith(
      wasReopened: true,
      reopenedAt: testNow.subtract(const Duration(seconds: 1)),
      previousResolveAt: testNow,
    );
    await show(tester, window([reopened]));
    await expand(tester, '1');
    expect(
      find.textContaining('and reopened for an alert observed at'),
      findsOneWidget,
    );
    await update(
      tester,
      window([reopened.copyWith(reopenedAt: null, previousResolveAt: null)]),
    );
    expect(
      find.textContaining('Open. It had resolved and reopened.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'ui14_rule_changes_keep_the_opening_policy_and_combine_with_status',
    (tester) async {
      final split = incident(
        '1',
      ).copyWith(ruleState: 'removed', splitFrom: '9', splitBy: 'operator');
      await show(tester, window([split]));
      await expand(tester, '1');
      expect(
        find.text(
          'This rule was removed. The incident still resolves when its alerts clear.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('New alerts do not join it automatically.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Only alerts already being processed'),
        findsNothing,
      );
      await update(tester, window([split.copyWith(ruleState: 'unchanged')]));
      expect(find.textContaining('This rule was removed.'), findsNothing);
      expect(
        find.textContaining('New alerts do not join it automatically.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('ui15_one_alert_and_a_complete_small_membership', (tester) async {
    api.details.add(
      () async => members([member('10', summary: 'Single alert')]),
    );
    await show(tester, window([incident('1', firing: 1, members: 1)]));
    await expand(tester, '1');
    expect(
      find.textContaining('grouped this alert by labels.host = host-1.'),
      findsOneWidget,
    );
    expect(find.text('1 alert, firing'), findsOneWidget);
    expect(find.text('Single alert'), findsOneWidget);
    expect(find.text('Show 200 more'), findsNothing);
  });

  testWidgets('ui16_later_pages_add_members_without_losing_focus', (
    tester,
  ) async {
    api.details.addAll([
      () async => members(
        [for (var n = 1; n <= 50; n++) member('$n')],
        accepted: 260,
        next: 'a',
      ),
      () async => members(
        [for (var n = 51; n <= 250; n++) member('$n')],
        accepted: 260,
        next: 'b',
      ),
    ]);
    await show(tester, window([incident('1', members: 260)]));
    await expand(tester, '1');
    await controller.loadMore('1');
    await tester.pump();
    expect(controller.panel('1')!.rows.map((r) => r.alertId), [
      for (var n = 1; n <= 250; n++) '$n',
    ]);
    expect(api.requests.last.cursor, 'a');
  });

  testWidgets('ui17_expanded_memberships_change_in_place', (tester) async {
    api.details.add(
      () => Future.value(
        members([
          member('10', summary: 'First'),
          member('11', summary: 'Second'),
        ]),
      ),
    );
    await show(tester, window([incident('1')]));
    await expand(tester, '1');
    api.refreshResult = ConsoleIncidentMemberRefresh(
      rows: [
        member('10', active: false, summary: 'First', departure: 'cleared'),
        member('11', summary: 'Second').copyWith(
          rejoined: true,
          lastJoined: testNow.add(const Duration(seconds: 1)),
        ),
      ],
    );
    await update(tester, window([incident('1', members: 3, version: 2)]));
    expect(find.text('1 alert joined.'), findsOneWidget);
    expect(find.text('Show them'), findsOneWidget);
    expect(find.textContaining(', again '), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('First')).dy,
      lessThan(tester.getTopLeft(find.text('Second')).dy),
    );
  });

  testWidgets('ui18_member_loading_and_retry_retain_usable_data', (
    tester,
  ) async {
    final pending = Completer<ConsoleIncidentMembers>();
    api.details.add(() => pending.future);
    await show(tester, window([incident('1', members: 90)]));
    await expand(tester, '1');
    expect(find.text('Loading alerts'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is ConsoleSkeleton && w.height == 34),
      findsNWidgets(50),
    );
    pending.completeError(
      IncidentConsoleException(code: 'console_read_failed'),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('The alerts in this incident did not load.'),
      findsOneWidget,
    );
    api.details.add(
      () async => members(
        [member('10', summary: 'Kept member')],
        accepted: 90,
        next: 'a',
      ),
    );
    await tester.tap(find.text('Try again'));
    await tester.pump();
    api.details.add(
      () async => throw IncidentConsoleException(code: 'console_read_failed'),
    );
    await controller.loadMore('1');
    await tester.pump();
    expect(find.text('Kept member'), findsOneWidget);
    expect(
      find.text(
        'The next alerts did not load. The 1 above loaded earlier and may have changed since.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('ui19_missing_alert_details_do_not_erase_membership', (
    tester,
  ) async {
    api.details.add(
      () async => members([
        member('10', summary: null, active: false).copyWith(leftAt: testNow),
      ]),
    );
    await show(tester, window([incident('1', firing: 0, members: 1)]));
    await expand(tester, '1');
    expect(find.text('Details of this alert have expired'), findsOneWidget);
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('Left'), findsAtLeastNWidgets(1));
    expect(find.text('Open source'), findsNothing);
  });

  testWidgets('ui20_other_memberships_and_long_text_remain_usable', (
    tester,
  ) async {
    final long = 'host-${'server' * 24}';
    api.details.add(
      () async => members([
        member('10', summary: long).copyWith(alsoIn: ['2', '8']),
      ]),
    );
    await show(
      tester,
      window([incident('1', rule: long), incident('2')]),
      width: 390,
    );
    await expand(tester, '1');
    expect(find.text(long), findsWidgets);
    final ownLink = find.bySemanticsLabel('Also in incident 2');
    await tester.scrollUntilVisible(ownLink, 140);
    expect(ownLink, findsOneWidget);
    expect(find.bySemanticsLabel('Also in incident 8'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ui21_hidden_counts_have_their_own_placement_and_grammar', (
    tester,
  ) async {
    await show(
      tester,
      window([incident('1')], hiddenOpen: 1, hiddenResolved: 3),
    );
    final open = find.text(
      "1 more group is below its rule's threshold and not listed.",
    );
    final ended = find.text(
      "3 groups resolved below their rule's threshold and are not listed.",
    );
    expect(open, findsOneWidget);
    expect(ended, findsOneWidget);
    expect(
      tester.getTopLeft(open).dy,
      lessThan(tester.getTopLeft(find.text('Resolved and closed 0')).dy),
    );
    expect(
      tester.getTopLeft(ended).dy,
      greaterThan(
        tester.getTopLeft(find.text('No incident is resolved or closed.')).dy,
      ),
    );
  });

  testWidgets('ui22_an_uncrossed_group_becomes_listed', (tester) async {
    await show(tester, window([incident('1')], hiddenOpen: 1));
    await expand(tester, '1');
    await update(tester, window([incident('2'), incident('1')]));
    expect(
      find.text("No more groups are below their rule's threshold."),
      findsOneWidget,
    );
    await tester.tap(find.text('Show changes'));
    await tester.pumpAndSettle();
    expect(
      find.text("No more groups are below their rule's threshold."),
      findsNothing,
    );
    expect(
      find.descendant(of: row('2'), matching: find.text('New')),
      findsOneWidget,
    );
  });

  testWidgets('ui23_first_appearance_and_last_removal_respect_the_reader', (
    tester,
  ) async {
    await show(tester, window([incident('1')]));
    await expand(tester, '1');
    await update(
      tester,
      window([incident('1')], hiddenOpen: 1, hiddenResolved: 1),
    );
    expect(
      find.text("1 more group is below its rule's threshold."),
      findsOneWidget,
    );
    expect(
      find.text(
        "1 group resolved below its rule's threshold and is not listed.",
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Show changes'));
    await tester.pumpAndSettle();
    await update(tester, window([incident('1')]));
    expect(find.text('Show changes'), findsNothing);
    expect(
      find.text("No more groups are below their rule's threshold."),
      findsOneWidget,
    );
  });

  testWidgets('ui24_resolve_and_reopen_transfer_both_numbers_together', (
    tester,
  ) async {
    await show(tester, window([incident('1')], hiddenOpen: 1));
    await expand(tester, '1');
    await update(tester, window([incident('1')], hiddenResolved: 1));
    expect(
      find.text("No more groups are below their rule's threshold."),
      findsOneWidget,
    );
    expect(
      find.text(
        "1 group resolved below its rule's threshold and is not listed.",
      ),
      findsOneWidget,
    );
    expect(find.text('Show changes'), findsNothing);
    await update(tester, window([incident('1')], hiddenOpen: 1));
    expect(
      find.text("No more groups resolved below their rule's threshold."),
      findsOneWidget,
    );
    expect(find.text('Open 1'), findsOneWidget);
  });

  testWidgets('ui29_narrow_layouts_and_enlarged_text_fit_without_clipping', (
    tester,
  ) async {
    await show(
      tester,
      window([incident('1', rule: '${'long' * 30}')]),
      width: 390,
      scale: 2,
      dark: true,
    );
    await expand(tester, '1');
    final target = tester.getSize(row('1'));
    expect(target.width, lessThanOrEqualTo(390));
    expect(target.height, greaterThanOrEqualTo(44));
    expect(find.text('Severity now'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ui29_folded_desktop_rows_contain_both_lines_of_shared_values', (
    tester,
  ) async {
    final first = incident('1').copyWith(
      parts: [
        for (final (selector, value) in [
          ('labels.host', 'server-west-europe'),
          ('labels.site', 'west-europe-site'),
        ])
          ConsoleIncidentPart(
            selector: selector,
            value: value,
            shortened: false,
            hashed: false,
          ),
      ],
    );
    await show(tester, window([first, incident('2')]), width: 708);
    final grouped = tester.getRect(
      find.descendant(of: row('1'), matching: find.textContaining('host = ')),
    );
    final firstRow = tester.getRect(row('1'));
    final nextRow = tester.getRect(row('2'));
    expect(grouped.bottom, lessThan(firstRow.bottom));
    expect(nextRow.top, greaterThanOrEqualTo(firstRow.bottom));
  });

  testWidgets('ui30_focus_and_selection_operate_independently', (tester) async {
    await show(tester, window([incident('1'), incident('2')], hiddenOpen: 3));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.panel('2'), isNotNull);
    expect(controller.panel('1'), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(controller.panel('2'), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(controller.panel('2'), isNotNull);
  });

  testWidgets('ui31_announcements_and_motion_do_not_compete_with_reading', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(tester, window([incident('1')]));
    await expand(tester, '1');
    expect(find.bySemanticsLabel('Incident 1 details'), findsOneWidget);
    expect(find.bySemanticsLabel('Alerts in incident 1'), findsOneWidget);
    await update(tester, window([incident('1', version: 2, firing: 1)]));
    expect(find.text('2 alerts, 1 firing'), findsOneWidget);
    expect(
      tester
          .widgetList<AnimatedRotation>(find.byType(AnimatedRotation))
          .every((w) => w.duration == Duration.zero),
      isTrue,
    );
    semantics.dispose();
  });
}
