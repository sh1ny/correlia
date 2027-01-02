import 'dart:async';
import 'dart:ui' show PointerDeviceKind, SemanticsRole, Tristate;

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/l10n/app_localizations.dart';
import 'package:correlia_flutter/main.dart';
import 'package:correlia_flutter/src/console_connection.dart';
import 'package:correlia_flutter/src/console_foundation.dart';
import 'package:correlia_flutter/src/console_glyph.dart';
import 'package:correlia_flutter/src/console_reading_position.dart';
import 'package:correlia_flutter/src/incident_controls.dart' show IncidentViews;
import 'package:correlia_flutter/src/incident_feed_controller.dart';
import 'package:correlia_flutter/src/incident_list_page.dart';
import 'package:correlia_flutter/src/incident_widgets.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart'
    show DebugSemanticsDumpOrder, SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';
import 'session_fakes.dart';
import 'sign_in_fakes.dart';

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

  /// The status line, where a count stays on one line with its word.
  String keptTogether(String text) => text.replaceAllMapped(
    RegExp(r'(?<!of |[\d,])([\d,]+) (?=older|open|resolved)'),
    (count) => '${count[1]}\u00a0',
  );
  Finder status(String text) => find.text(keptTogether(text));
  String? focusedIncident() => FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<IncidentRow>()
      ?.row
      .id;
  Future<void> show(
    WidgetTester tester,
    ConsoleIncidentSnapshot snapshot, {
    double width = 1440,
    double height = 900,
    double scale = 1,
    bool dark = false,
    bool shippedTheme = false,
  }) async {
    api.initial = snapshot;
    await tester.binding.setSurfaceSize(Size(width, height));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: shippedTheme
            ? consoleTheme(dark ? Brightness.dark : Brightness.light)
            : ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQueryData(
              size: shippedTheme
                  ? MediaQuery.sizeOf(context)
                  : Size(width, 900),
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: Scaffold(body: IncidentListPage(controller: controller)),
          ),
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

  testWidgets('UI3 a lost first connection keeps the placeholder rows', (
    tester,
  ) async {
    api.nextSnapshot = () => Future.error(TimeoutException('transport gone'));
    await show(tester, window([]));
    expect(find.textContaining('Connection lost.'), findsOneWidget);
    expect(find.byType(IncidentSkeleton), findsNWidgets(14));
    expect(find.text('Severity now'), findsOneWidget);
  });

  testWidgets('ui3_first_snapshot_is_pending_or_empty', (tester) async {
    final pending = Completer<ConsoleIncidentSnapshot>();
    api.nextSnapshot = () => pending.future;
    await show(tester, window([]));
    expect(find.text('Loading incidents'), findsOneWidget);
    expect(find.byType(IncidentSkeleton), findsNWidgets(14));
    expect(find.text('Severity now'), findsOneWidget);
    pending.complete(window([], hasRules: false));
    await tester.pumpAndSettle();
    expect(find.text('No correlation rules are configured'), findsOneWidget);
    expect(find.text('No incidents'), findsOneWidget);
    expect(find.text('Last update ${consoleClock(testNow)}'), findsOneWidget);
    await update(tester, window([], hiddenOpen: 3, hiddenResolved: 12));
    expect(find.text('No incidents yet'), findsOneWidget);
    expect(find.text('Last update ${consoleClock(testNow)}'), findsOneWidget);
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
        status(
          '2 of 1,003 incidents shown. All open ones are included. '
          '1,001 older resolved and closed incidents are missing.',
        ),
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
        status(
          '2 of 1,810 incidents shown. '
          '110 open and 1,698 resolved and closed incidents are missing.',
        ),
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
    final rows = [for (var n = 1; n <= 40; n++) incident('$n')];
    await show(tester, window(rows));
    final view = find.byType(CustomScrollView);
    final scroll = tester.widget<CustomScrollView>(view).controller!;
    // Keep an expansion open below the first visible collapsed row.
    await expand(tester, '12');
    scroll.jumpTo(310);
    await tester.pumpAndSettle();
    final anchor = row('8');
    final before = tester.getTopLeft(anchor).dy;
    expect(before, greaterThan(0));

    await update(
      tester,
      window([
        incident('41'),
        ...rows.take(11),
        incident('42'),
        ...rows.skip(11),
      ]),
    );
    await tester.tap(find.text('Show changes'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(anchor).dy, closeTo(before, 1));
    expect(controller.panel('12'), isNotNull);
    expect(focusedIncident(), '41');
  });

  for (final moveFirst in [false, true]) {
    testWidgets(
      'an update leaves a moving list alone (move first: $moveFirst)',
      (
        tester,
      ) async {
        await show(
          tester,
          window([for (var n = 1; n <= 200; n++) incident('$n')]),
        );
        final list = find.byType(CustomScrollView);
        final scroll = tester.widget<CustomScrollView>(list).controller!;
        Future<void> refresh(bool send) async {
          if (send) await controller.pull();
        }

        // The update and the pointer move share one frame, in either order.
        Future<double> drag({required bool send}) async {
          scroll.jumpTo(800);
          await tester.pumpAndSettle();
          final hand = await tester.startGesture(tester.getCenter(list));
          for (var i = 0; i < 10; i++) {
            if (!moveFirst) await refresh(send && i == 5);
            await hand.moveBy(const Offset(0, -20));
            if (moveFirst) await refresh(send && i == 5);
            await tester.pump(const Duration(milliseconds: 16));
          }
          await hand.up();
          await tester.pumpAndSettle();
          return scroll.offset;
        }

        Future<double> fling({required bool send}) async {
          scroll.jumpTo(800);
          await tester.pumpAndSettle();
          await tester.fling(list, const Offset(0, -200), 2000);
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            await refresh(send && i >= 3);
          }
          await tester.pumpAndSettle();
          return scroll.offset;
        }

        // The wheel moves the list at once and leaves no gesture running.
        Future<double> wheel(double by, {required bool send}) async {
          scroll.jumpTo(800);
          await tester.pumpAndSettle();
          if (!moveFirst) await refresh(send);
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: tester.getCenter(list),
              scrollDelta: Offset(0, by),
            ),
          );
          if (moveFirst) await refresh(send);
          await tester.pumpAndSettle();
          return scroll.offset;
        }

        for (final (name, move) in [
          ('drag', drag),
          ('fling', fling),
          ('short wheel', ({required bool send}) => wheel(30, send: send)),
          ('wheel', ({required bool send}) => wheel(120, send: send)),
        ]) {
          final alone = await move(send: false);
          expect(alone, greaterThan(820), reason: name);
          final updated = await move(send: true);
          expect(updated, closeTo(alone, 1), reason: name);
        }
      },
    );
  }

  for (final nextBatchFirst in [false, true]) {
    testWidgets('ui7 New waits for both gates (batch first: $nextBatchFirst)', (
      tester,
    ) async {
      await show(tester, window([incident('1')]));
      final before = FocusManager.instance.primaryFocus;
      final rows = [incident('2'), incident('1')];
      await update(tester, window(rows));
      expect(FocusManager.instance.primaryFocus, same(before));
      final fresh = find.descendant(of: row('2'), matching: find.text('New'));
      expect(fresh, findsOneWidget);

      Future<void> batch() => update(tester, window([...rows, incident('3')]));
      Future<void> elapse() async {
        now = now.add(const Duration(seconds: 60));
        for (final timer in timers.timers.toList()) {
          if (timer.isActive && timer.duration == const Duration(seconds: 60)) {
            timer.fire();
          }
        }
        await tester.pump();
      }

      if (nextBatchFirst) {
        await batch();
        expect(fresh, findsOneWidget);
        await elapse();
      } else {
        await elapse();
        expect(fresh, findsOneWidget);
        await batch();
      }
      expect(fresh, findsNothing);
      expect(FocusManager.instance.primaryFocus, same(before));
    });
  }

  for (final (open, ended, missing, footer) in [
    (1, 0, '1 open incident is missing.', '1 open incident is not shown.'),
    (112, 0, '112 open ones are missing.', '112 open incidents are not shown.'),
    (
      0,
      1,
      'All open ones are included. 1 older resolved or closed incident is missing.',
      '1 older resolved or closed incident is not shown.',
    ),
    (
      112,
      1,
      '112 open and 1 resolved or closed incident are missing.',
      '112 open and 1 resolved or closed incident are not shown.',
    ),
  ]) {
    testWidgets('ui5 names $open open and $ended ended omissions', (
      tester,
    ) async {
      await show(tester, window([incident('1')], open: 1 + open, ended: ended));
      expect(
        find.textContaining(keptTogether(missing)),
        findsOneWidget,
      );
      expect(find.text(footer), findsOneWidget);
      if (ended != 0) {
        expect(find.text('No incident is resolved or closed.'), findsNothing);
      }
    });
  }

  for (final (dark, foreground) in [
    (false, const Color(0xff4a6064)),
    (true, const Color(0xffa2b7ba)),
  ]) {
    testWidgets(
      'section totals are secondary text in ${dark ? 'dark' : 'light'} mode',
      (
        tester,
      ) async {
        await show(
          tester,
          window([incident('1'), incident('2', status: 'resolved')]),
          dark: dark,
          shippedTheme: true,
        );
        for (final title in ['Open 1', 'Resolved and closed 1']) {
          final text = tester.widget<Text>(find.text(title));
          final count = (text.textSpan! as TextSpan).children!.last.style!;
          expect(count.fontWeight, FontWeight.w400);
          expect(count.color, foreground);
          final decorations = tester.widgetList<Container>(
            find.ancestor(
              of: find.text(title),
              matching: find.byType(Container),
            ),
          );
          expect(
            decorations
                .map((widget) => widget.decoration)
                .whereType<BoxDecoration>()
                .any((decoration) => decoration.color != null),
            isFalse,
          );
        }
      },
    );
  }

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
      find.textContaining('no longer in this list'),
      findsOneWidget,
    );
    expect(find.text('Frozen member'), findsOneWidget);
    expect(find.text('Open 1'), findsOneWidget);
    final collapse = find.widgetWithText(OutlinedButton, 'Collapse incident');
    expect(
      tester.getTopLeft(collapse).dy,
      tester.getBottomLeft(find.byKey(const ValueKey('10'))).dy + 12,
    );
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    expect(row('1'), findsNothing);
  });

  for (final frozenOpen in [true, false]) {
    testWidgets(
      'ui8 a frozen ${frozenOpen ? 'open' : 'ended'} row keeps visual keyboard order',
      (
        tester,
      ) async {
        final first = incident('1');
        final frozen = incident('2', status: frozenOpen ? 'open' : 'closed');
        final ended = incident('6', status: 'resolved');
        await show(
          tester,
          window([first, if (frozenOpen) incident('3'), frozen, ended]),
        );
        await expand(tester, '2');
        if (frozenOpen) {
          await update(
            tester,
            window([first, frozen.copyWith(status: 'resolved'), ended]),
          );
        }
        final beforeFrozen = frozenOpen ? ['1'] : ['1', '4', '5'];
        final afterFrozen = frozenOpen ? '7' : '6';
        await update(
          tester,
          window([
            first,
            if (frozenOpen)
              incident('7', status: 'closed')
            else ...[
              incident('4'),
              incident('5'),
            ],
            ended,
          ]),
        );
        await tester.tap(find.text('Show changes'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('no longer in this list'),
          findsOneWidget,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.home);
        await tester.pumpAndSettle();
        expect(focusedIncident(), beforeFrozen.first);
        for (final id in [...beforeFrozen.skip(1), '2', afterFrozen]) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
          expect(focusedIncident(), id);
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        expect(focusedIncident(), '2');

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(row('2'), findsNothing);
        expect(focusedIncident(), afterFrozen);
      },
    );
  }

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
      window([
        unknown,
        incident(
          '2',
          status: 'closed',
          firing: 0,
        ).copyWith(closedAt: testNow, firingAtClose: 0),
        incident('3').copyWith(
          owner: 'person:6d0f',
          acknowledgedAt: testNow,
        ),
        incident('4'),
      ]),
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
      find.descendant(
        of: row('1'),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is ConsoleGlyph && widget.symbol == ConsoleSymbol.person,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: row('2'),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is ConsoleGlyph && widget.symbol == ConsoleSymbol.person,
        ),
      ),
      findsNothing,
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
    final clock = consoleClock(testNow);
    for (final (id, inRow, fact, status) in [
      (
        '2',
        'Not acknowledged',
        'Nobody',
        'Closed by hand at $clock. No alert was firing.',
      ),
      ('3', 'person:6d0f', 'person:6d0f at $clock', null),
      ('4', 'Not acknowledged', 'Nobody yet', null),
    ]) {
      await expand(tester, id);
      expect(
        find.descendant(of: row(id), matching: find.text(inRow)),
        findsOneWidget,
      );
      for (final text in [fact, ?status]) {
        expect(find.text(text), findsOneWidget);
      }
    }
    expect(find.textContaining('Person removed'), findsNothing);
    expect(find.textContaining('since removed'), findsNothing);
  });

  for (final width in [1440.0, 390.0]) {
    testWidgets('Owner address at ${width.toInt()} light', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.runAsync(() async {
          final font = FontLoader('Atkinson Hyperlegible Next')
            ..addFont(
              rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'),
            );
          await font.load();
        });
        final owners = [
          ('network-operations-east@example.test', false),
          ('network-operations-west@example.test', true),
          ('${'long-' * 48}a@example.test', true),
        ];
        expect(owners.last.$1, hasLength(254));
        await show(
          tester,
          window([
            for (final (index, (address, removed)) in owners.indexed)
              incident('${index + 1}').copyWith(
                owner: address,
                ownerRemoved: removed,
                acknowledgedAt: testNow,
              ),
          ]),
          width: width,
          shippedTheme: true,
        );
        final clock = consoleClock(testNow);
        final short = consoleClock(testNow, seconds: false);
        for (final (index, (address, removed)) in owners.indexed) {
          final id = '${index + 1}';
          final suffix = removed ? ' (since removed from Correlia)' : '';
          final shown = find.descendant(
            of: row(id),
            matching: find.text(address),
          );
          final line = tester.renderObject<RenderParagraph>(
            find.descendant(of: shown, matching: find.byType(RichText)),
          );
          // On the phone the count makes room for an address that fits a line.
          expect(
            line.didExceedMaxLines,
            width == 1440 || address.length == 254,
          );
          final second = find.descendant(
            of: row(id),
            matching: find.text('Person removed'),
          );
          expect(second, removed ? findsOneWidget : findsNothing);
          if (removed) {
            final first = tester.getRect(shown);
            expect(tester.getTopLeft(second).dx, first.left);
            expect(tester.getTopLeft(second).dy, first.bottom);
            final icon = find.descendant(
              of: row(id),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is ConsoleGlyph &&
                    widget.symbol == ConsoleSymbol.person,
              ),
            );
            expect(tester.getCenter(icon).dy, first.center.dy);
          }
          expect(
            find.bySemanticsLabel(
              'Incident $id, Open. Severity warning. 2 of 2 firing. '
              'Rule service-down, host = host-$id. '
              'Acknowledged by $address$suffix. '
              'Opened $short, last change $short.',
            ),
            findsOneWidget,
          );
          await expand(tester, id);
          expect(find.text('$address$suffix at $clock'), findsOneWidget);
          controller.collapse(id);
          await tester.pumpAndSettle();
        }
        expect(find.bySemanticsLabel(RegExp('…|Person removed')), findsNothing);
        await show(
          tester,
          api.initial,
          width: 1200,
          scale: 1.3,
          shippedTheme: true,
        );
        final wrapped = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.descendant(
              of: row('2'),
              matching: find.text(owners[1].$1),
            ),
            matching: find.byType(RichText),
          ),
        );
        final lines = wrapped.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: owners[1].$1.length),
        );
        expect(lines.length, greaterThan(1));
        for (final line in lines) {
          expect(line.right, closeTo(wrapped.size.width, 1));
        }
      } finally {
        semantics.dispose();
      }
    });
  }

  for (final (width, sticks) in [(1440.0, true), (390.0, false)]) {
    testWidgets('An open row of normal height at ${width.toInt()} '
        '${sticks ? 'stays under the headers' : 'scrolls away'}', (
      tester,
    ) async {
      api.details.add(
        () async => members([
          for (var n = 1; n <= 50; n++) member('$n', summary: 'Alert $n'),
        ]),
      );
      await show(
        tester,
        window([incident('1', members: 50)]),
        width: width,
        shippedTheme: true,
      );
      await expand(tester, '1');
      await tester.scrollUntilVisible(find.text('Alert 40'), 300);
      await tester.pumpAndSettle();
      expect(find.text('Alert 40').hitTestable(), findsOneWidget);
      if (sticks) {
        expect(row('1').hitTestable(), findsOneWidget);
        expect(
          tester.getTopLeft(row('1')).dy,
          tester.getBottomLeft(find.byType(IncidentHeaders)).dy,
        );
      } else {
        expect(row('1').hitTestable(), findsNothing);
      }
    });
  }

  testWidgets('A long enlarged owner scrolls away from the facts', (
    tester,
  ) async {
    final address = '${'long-' * 48}a@example.test';
    await show(
      tester,
      window([
        incident('1').copyWith(
          owner: address,
          ownerRemoved: true,
          acknowledgedAt: testNow,
        ),
      ]),
      width: 2048,
      scale: 2,
      shippedTheme: true,
    );
    // This row is too tall to stay above its details.
    await tester.tapAt(tester.getTopLeft(row('1')) + const Offset(40, 40));
    await tester.pumpAndSettle();
    expect(tester.getSize(row('1')).height, greaterThan(450));
    for (final text in [
      find.text('Person removed'),
      find.textContaining('$address (since removed from Correlia) at '),
    ]) {
      await tester.ensureVisible(text);
      await tester.pumpAndSettle();
      expect(text.hitTestable(), findsOneWidget);
    }
  });

  testWidgets('Live owner and removal replace an open row', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final first = incident('1').copyWith(
        owner: 'ada@example.test',
        acknowledgedAt: testNow,
      );
      await show(tester, window([incident('2'), first]));
      await expand(tester, '1');
      final clock = consoleClock(testNow);
      void shows(String address, {required bool removed}) {
        final name =
            '$address${removed ? ' (since removed from Correlia)' : ''}';
        expect(
          find.descendant(of: row('1'), matching: find.text(address)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row('1'), matching: find.text('Person removed')),
          removed ? findsOneWidget : findsNothing,
        );
        expect(find.text('$name at $clock'), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp(RegExp.escape('by $name. Opened'))),
          findsOneWidget,
        );
        expect(controller.panel('1'), isNotNull);
        expect(
          tester.getTopLeft(row('2')).dy,
          lessThan(tester.getTopLeft(row('1')).dy),
        );
        expect(find.text('Show changes'), findsNothing);
      }

      shows('ada@example.test', removed: false);
      final taken = first.copyWith(owner: 'marta@example.test', version: '2');
      api.initial = window([incident('2'), taken]);
      api.streams.last.add(FeedWakeUp());
      await tester.pump();
      timers.fireLatest();
      await tester.pumpAndSettle();
      shows('marta@example.test', removed: false);

      api.initial = window([
        incident('2'),
        taken.copyWith(ownerRemoved: true),
      ]);
      timers.fireSafety();
      await tester.pumpAndSettle();
      shows('marta@example.test', removed: true);
    } finally {
      semantics.dispose();
    }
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
        ).copyWith(
          closedAt: testNow,
          closedBy: 'closer@example.test',
          firingAtClose: 2,
          owner: 'owner@example.test',
          ownerRemoved: true,
        ),
        incident(
          '2',
          status: 'closed',
          firing: 0,
        ).copyWith(
          closedAt: testNow,
          closedBy: 'closer@example.test',
          closedByRemoved: true,
          firingAtClose: 0,
          owner: 'owner@example.test',
        ),
        incident(
          '3',
          status: 'closed',
          firing: 0,
        ).copyWith(
          closedAt: testNow,
          closedBy: 'merger@example.test',
          closedByRemoved: true,
          mergedInto: '1',
          mergedMembers: 2,
        ),
      ]),
    );
    final clock = consoleClock(testNow);
    await expand(tester, '1');
    expect(
      find.text(
        'Closed by closer@example.test at $clock. 2 alerts were still firing. '
        'They stay here, and new alerts do not join it.',
      ),
      findsOneWidget,
    );
    controller.collapse('1');
    await tester.pump();
    await expand(tester, '2');
    expect(
      find.text(
        'Closed by closer@example.test (since removed from Correlia) '
        'at $clock. No alert was firing.',
      ),
      findsOneWidget,
    );
    controller.collapse('2');
    await tester.pump();
    await expand(tester, '3');
    expect(
      find.text(
        'Merged into \uFFFC by merger@example.test '
        '(since removed from Correlia) at $clock. '
        'The 2 alerts that were firing moved there.',
      ),
      findsOneWidget,
    );
    expect(find.text('incident 1'), findsOneWidget);
    await update(
      tester,
      window([
        incident('3', status: 'closed', firing: 0).copyWith(
          closedAt: testNow,
          mergedInto: '9',
        ),
      ]),
    );
    expect(
      find.text(
        'Merged into incident 9 (not in this list) at $clock. '
        'The alerts that were firing moved there.',
      ),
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
    expect(find.bySemanticsLabel('incident 2'), findsOneWidget);
  });

  ConsoleIncidentRelation relation(
    String id,
    String kind, {
    bool outgoing = false,
    bool crossed = true,
  }) => ConsoleIncidentRelation(
    incidentId: id,
    kind: kind,
    outgoing: outgoing,
    crossed: crossed,
    occurredAt: testNow,
    openedAt: testNow,
  );

  testWidgets('ui12 keeps the kind and time of unlisted relationships', (
    tester,
  ) async {
    final at = consoleClock(testNow, seconds: false);
    const below = "below its rule's threshold and not listed";
    final cases = [
      ('2', 'split', true, 'was split off from this one'),
      ('3', 'merge', false, 'was merged into this one'),
      ('4', 'cap', true, 'Followed by'),
      ('5', 'split', false, 'Split off from'),
      ('6', 'manual', true, 'Linked by hand'),
      ('7', 'resolved', false, 'which had resolved'),
      ('8', 'closed', false, 'which was closed'),
    ];
    api.details.add(
      () async => members(
        [],
        related: [
          for (final (id, kind, outgoing, _) in cases)
            relation(id, kind, outgoing: outgoing, crossed: false),
        ],
      ),
    );
    final semantics = tester.ensureSemantics();
    try {
      await show(tester, window([incident('1')]), width: 820);
      await expand(tester, '1');
      for (final (id, kind, outgoing, wording) in cases) {
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Text &&
                (widget.data ?? '').contains(
                  RegExp('incident $id\\b', caseSensitive: false),
                ) &&
                (widget.data ?? '').contains(wording) &&
                (widget.data ?? '').contains(
                  kind == 'manual' ? ', which is $below.' : ' ($below)',
                ) &&
                !(widget.data ?? '').contains('(not in this list)') &&
                ((!outgoing && (kind == 'resolved' || kind == 'closed')) ||
                    (widget.data ?? '').contains(at)),
          ),
          findsOneWidget,
          reason: '$kind ${outgoing ? 'outgoing' : 'incoming'}',
        );
        expect(
          find.bySemanticsLabel(
            RegExp('^incident $id\$', caseSensitive: false),
          ),
          findsNothing,
        );
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('ui12 Status replaces the threshold note without moving focus', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final original = incident('1').copyWith(admissionEnd: 'cap');
      final successor = relation('9', 'cap', outgoing: true, crossed: false);
      api.details.add(() async => members([], related: [successor]));
      await show(tester, window([original]), width: 820);
      await expand(tester, '1');
      final expected =
          "Incident 9 (below its rule's threshold and not listed) opened for them at ${consoleClock(testNow, seconds: true)}.";
      final unavailable = find.textContaining(expected);
      expect(unavailable, findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(expected))),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Incident 9'), findsNothing);
      expect(find.text('Related'), findsNothing);
      expect(focusedIncident(), '1');

      api.refreshResult = ConsoleIncidentMemberRefresh(
        rows: [],
        related: [successor.copyWith(crossed: true)],
      );
      await update(tester, window([original, incident('9')]));
      expect(unavailable, findsNothing);
      expect(find.bySemanticsLabel('Incident 9'), findsOneWidget);
      expect(controller.panel('1'), isNotNull);
      expect(focusedIncident(), '1');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'ui11 links a listed merge target in Status, with no duplicate in Related',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final merged = incident('1', status: 'closed', firing: 0).copyWith(
          mergedInto: '2',
          mergedMembers: 2,
          closedBy: 'bridge',
          closedAt: testNow,
        );
        api.details.add(
          () async => members(
            [
              member(
                '10',
                active: false,
                departure: 'merge',
                destination: '2',
              ).copyWith(leftAt: testNow),
            ],
            related: [relation('2', 'merge', outgoing: true)],
          ),
        );
        await show(tester, window([incident('2'), merged]));
        await expand(tester, '1');
        expect(find.text('Related'), findsNothing);
        final destination = find.bySemanticsLabel('incident 2');
        expect(destination, findsOneWidget);
        expect(find.bySemanticsLabel('Moved to incident 2'), findsOneWidget);
        await tester.tap(destination);
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Incident 2 details'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'ui12 split origin moves from Status to Related only when ended',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final split = incident('1').copyWith(
          splitFrom: '2',
          splitBy: 'ada@example.test',
          splitByRemoved: true,
        );
        api.details.add(
          () async => members([], related: [relation('2', 'split')]),
        );
        await show(tester, window([incident('2'), split]), width: 390);
        await expand(tester, '1');
        final link = find.bySemanticsLabel('incident 2');
        expect(link, findsOneWidget);
        expect(
          find.text(
            'Open. Split off from \uFFFC by ada@example.test '
            '(since removed from Correlia) at ${consoleClock(testNow)}. '
            'New alerts do not join it automatically.',
          ),
          findsOneWidget,
        );
        expect(find.text('Related'), findsNothing);
        final text = find.text('incident 2');
        final style = tester.widget<Text>(text).style;
        expect(style?.decoration, TextDecoration.underline);
        expect(style?.fontWeight, isNull);
        expect(style?.fontSize, isNull);
        await update(
          tester,
          window([
            incident('2'),
            split.copyWith(status: 'resolved', firing: 0, version: '2'),
          ]),
        );
        await tester.pumpAndSettle();
        expect(link, findsOneWidget);
        expect(find.text('Related'), findsOneWidget);
        expect(find.text('Resolved. It does not reopen.'), findsOneWidget);
        expect(find.textContaining('ada@example.test'), findsNothing);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'ui12 links received moves and cap successors, leaving an unlisted target as text',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        api.details.add(
          () async => members(
            [],
            related: [
              relation('2', 'merge'),
              relation('3', 'split', outgoing: true),
              relation('4', 'cap', outgoing: true),
              relation('8', 'closed'),
            ],
          ),
        );
        await show(
          tester,
          window([
            incident('1').copyWith(admissionEnd: 'cap'),
            incident('3'),
            incident('4'),
            incident(
              '2',
              status: 'closed',
              firing: 0,
            ).copyWith(mergedInto: '1'),
          ]),
        );
        await expand(tester, '1');
        for (final id in ['2', '3', '4']) {
          expect(find.bySemanticsLabel('Incident $id'), findsOneWidget);
        }
        expect(find.textContaining('was merged into this one'), findsOneWidget);
        expect(
          find.textContaining('was split off from this one'),
          findsOneWidget,
        );
        final status = tester
            .getSemantics(find.bySemanticsLabel('Incident 4'))
            .parent!;
        final ordered = status
            .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
            .map((child) => child.label);
        expect(ordered, [
          startsWith('Open. It reached the age limit'),
          'Incident 4',
          contains('opened for them at'),
        ]);
        expect(
          find.textContaining('Follows incident 8 (not in this list)'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('incident 8'), findsNothing);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'ui12 phone Related keeps even lines and a full-width touch target',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.runAsync(() async {
          final font = FontLoader('Atkinson Hyperlegible Next')
            ..addFont(
              rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'),
            );
          await font.load();
        });
        api.details.add(
          () async => members(
            [],
            related: [
              relation('2', 'merge'),
              relation('3', 'split', outgoing: true),
            ],
          ),
        );
        await show(
          tester,
          window([incident('1'), incident('2'), incident('3')]),
          width: 390,
          shippedTheme: true,
        );
        await expand(tester, '1');
        final merge = tester.getRect(find.bySemanticsLabel('Incident 2'));
        final split = tester.getRect(find.bySemanticsLabel('Incident 3'));
        // Each line is a 44 px target.
        expect(split.center.dy - merge.center.dy, greaterThanOrEqualTo(44));
        await tester.tapAt(Offset(370, merge.center.dy));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Incident 2 details'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('ui9 only open rows show the rule in bold', (tester) async {
    for (final width in [390.0, 1100.0, 1440.0]) {
      await show(
        tester,
        window([incident('1'), incident('2', status: 'resolved', firing: 0)]),
        width: width,
      );
      for (final (id, weight) in [('1', FontWeight.w700), ('2', null)]) {
        final rule = find.descendant(
          of: row(id),
          matching: find.text('service-down'),
        );
        expect(
          tester.widget<Text>(rule).style?.fontWeight,
          weight,
          reason: 'incident $id at $width px',
        );
      }
    }
  });

  for (final width in [390.0, 1440.0]) {
    testWidgets(
      'ui9 ended rows keep outlined peak bars next to None at $width px',
      (tester) async {
        await show(
          tester,
          window([
            incident(
              '1',
              status: 'resolved',
              firing: 0,
            ).copyWith(peakSeverity: 'error'),
            incident(
              '2',
              status: 'closed',
              firing: 1,
            ).copyWith(peakSeverity: 'critical'),
            incident(
              '3',
              status: 'closed',
              firing: 0,
            ).copyWith(mergedInto: '2'),
          ]),
          width: width,
        );
        Finder within(String id, Finder child) =>
            find.descendant(of: row(id), matching: child);
        final none = within('1', find.text('None'));
        final peak = within(
          '1',
          find.text(width < 700 ? 'peak error' : 'Error'),
        );
        final bars = within(
          '1',
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.size == const Size(22, 12),
          ),
        );
        expect(bars, findsOneWidget);
        expect(tester.getRect(bars).right, lessThan(tester.getRect(none).left));
        expect(
          tester.renderObject(bars),
          paints
            ..rect(
              style: PaintingStyle.stroke,
              color: ConsoleColors.of(tester.element(bars)).ink,
            )
            ..rect(style: PaintingStyle.stroke)
            ..rect(style: PaintingStyle.stroke)
            ..rect(style: PaintingStyle.fill),
        );
        final current = tester.getRect(none);
        final highest = tester.getRect(peak);
        if (highest.top > current.top + 1) {
          expect(width, 390);
          expect(highest.top, greaterThanOrEqualTo(current.bottom));
        } else {
          expect(highest.left, greaterThan(current.right));
        }
        if (width >= 700) {
          expect(tester.widget<Text>(peak).style?.fontWeight, FontWeight.w700);
        }
        expect(within('2', find.text('Warning')), findsOneWidget);
        expect(within('3', find.text('None')), findsOneWidget);
      },
    );
  }

  testWidgets('FR6 A manually closed incident still has firing alerts', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final closed = incident('1', status: 'closed', members: 6).copyWith(
        peakSeverity: 'critical',
        closedAt: testNow,
        firingAtClose: 2,
      );
      final single = incident('2', status: 'resolved', firing: 0, members: 1);
      final live = incident('3', firing: 0, members: 6);
      await show(tester, window([live, closed, single]), shippedTheme: true);
      final colors = ConsoleColors.of(tester.element(row('1')));
      Text text(String id, String words) => tester.widget<Text>(
        find.descendant(of: row(id), matching: find.text(words)),
      );
      expect(text('1', '2\u00a0of 6\u00a0firing').style?.color, colors.ink);
      expect(text('1', 'Warning').style?.color, colors.severity('warning'));
      expect(text('1', 'Critical').style?.fontWeight, FontWeight.w700);
      expect(text('2', '1 alert').style?.color, colors.muted);
      expect(text('3', '0\u00a0of 6\u00a0firing').style?.color, colors.ink);
      expect(text('3', 'Not acknowledged').style?.fontWeight, FontWeight.w700);
      final owner = text('1', 'Not acknowledged').style!;
      expect((owner.color, owner.fontWeight), (colors.muted, null));
      expect(
        tester.getSemantics(row('1')).label,
        startsWith(
          'Incident 1, Closed by hand. Severity warning, peak critical. '
          '2 of 6 firing. Rule service-down',
        ),
      );
      expect(
        tester.getSemantics(row('2')).label,
        contains('No alert is firing. Peak warning. 0 of 1 firing.'),
      );
      await expand(tester, '1');
      final fact = find.textContaining('2 alerts were still firing.');
      expect(fact, findsOneWidget);

      await update(
        tester,
        window([
          live,
          closed.copyWith(version: '2', firing: 0, currentSeverity: null),
          single,
        ]),
      );
      expect(text('1', '6 alerts').style?.color, colors.muted);
      expect(text('1', 'None').data, 'None');
      expect(text('1', 'Critical').style?.fontWeight, FontWeight.w700);
      expect(
        tester.getSemantics(row('1')).label,
        contains('No alert is firing. Peak critical. 0 of 6 firing.'),
      );
      expect(fact, findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('ui29 compact headers and status fit four lifecycle labels', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final font = FontLoader('Atkinson Hyperlegible Next')
        ..addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'));
      await font.load();
    });
    final rows = [
      incident('1', rule: 'split-rule').copyWith(splitFrom: '1038'),
      incident(
        '2',
        rule: 'reopen-rule',
      ).copyWith(wasReopened: true, peakSeverity: 'critical'),
      incident(
        '3',
        rule: 'close-rule',
        status: 'closed',
      ).copyWith(firingAtClose: 0),
      incident(
        '4',
        rule: 'merge-rule',
        status: 'closed',
        firing: 0,
      ).copyWith(mergedInto: '1038'),
      // Merged into an incident this person may not see.
      incident('5', rule: 'hidden-rule', status: 'closed', firing: 0),
    ];
    await show(tester, window(rows), width: 390, shippedTheme: true);
    final merged = find.text('Merged into 1038');
    final mergedRow = row('4');
    expect(tester.getSize(merged).height, lessThan(24));
    final none = find.descendant(of: mergedRow, matching: find.text('None'));
    expect(
      tester.getRect(merged).left,
      greaterThan(tester.getRect(none).right),
    );
    expect(tester.getCenter(merged).dy, closeTo(tester.getCenter(none).dy, 1));
    for (final width in [
      760.0,
      820.0,
      1000.0,
      1001.0,
      1100.0,
      1101.0,
      1183.0,
      1184.0,
      1280.0,
      1440.0,
    ]) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpAndSettle();
      final oneLine = width >= 1184;
      if (!oneLine) {
        for (final title in [
          'Severity now',
          'Status',
          'Rule and what the alerts share',
          'Alerts',
          'Opened, changed',
        ]) {
          final header = find.text(title);
          expect(header, findsOneWidget);
          expect(
            tester.getRect(header).height,
            lessThan(21),
            reason: '$title at $width px',
          );
        }
        final reopened = find.descendant(
          of: row('2'),
          matching: find.text('Peak Critical', findRichText: true),
        );
        expect(reopened, findsOneWidget);
        final span = tester.widget<RichText>(reopened).text as TextSpan;
        FontWeight? weightOf(InlineSpan item, String text) {
          if (item is! TextSpan) return null;
          if (item.text == text) return item.style?.fontWeight;
          return item.children
              ?.map((child) => weightOf(child, text))
              .nonNulls
              .firstOrNull;
        }

        expect(weightOf(span, 'Critical'), FontWeight.w700);
        expect(weightOf(span, 'Peak '), isNull);
        if (width > 1000) expect(tester.getSize(row('2')).height, 56);
      } else {
        expect(find.text('Peak'), findsOneWidget);
        expect(find.text('Opened'), findsOneWidget);
        expect(find.text('Last change'), findsOneWidget);
        expect(find.text('Opened, changed'), findsNothing);
        expect(tester.getSize(row('2')).height, 40);
      }
      for (final (id, status, short, tag, rule) in [
        ('1', 'Open, split off', 'Open', 'Split off', 'split-rule'),
        ('2', 'Open, reopened', 'Open', 'Reopened', 'reopen-rule'),
        ('3', 'Closed by hand', 'Closed', 'By hand', 'close-rule'),
        ('4', 'Merged into 1038', 'Merged', 'Into 1038', 'merge-rule'),
        ('5', 'Closed', 'Closed', null, 'hidden-rule'),
      ]) {
        final state = oneLine ? short : status;
        final label = find.descendant(of: row(id), matching: find.text(state));
        expect(label, findsOneWidget, reason: '$state at $width px');
        if (tag != null) {
          final outlined = find.descendant(
            of: row(id),
            matching: find.text(tag),
          );
          expect(outlined, oneLine ? findsOneWidget : findsNothing);
          if (oneLine) {
            expect(
              tester.getRect(outlined).left,
              greaterThan(tester.getRect(find.text(rule)).right),
            );
          }
        } else {
          expect(
            find.descendant(
              of: row(id),
              matching: find.textContaining(RegExp('Into|By hand')),
            ),
            findsNothing,
          );
        }
        final ruleBox = find.descendant(of: row(id), matching: find.text(rule));
        expect(
          tester
              .renderObject<RenderParagraph>(
                find.descendant(
                  of: label,
                  matching: find.byType(RichText),
                ),
              )
              .didExceedMaxLines,
          isFalse,
          reason: state,
        );
        expect(
          tester.getRect(label).height,
          lessThan(25),
          reason: '$state at $width px',
        );
        expect(
          tester.getRect(ruleBox).left - tester.getRect(label).right,
          greaterThanOrEqualTo(8),
          reason: state,
        );
      }
    }
  });

  testWidgets('ui29 large counts and unowned status are not shortened', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final font = FontLoader('Atkinson Hyperlegible Next')
        ..addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'));
      await font.load();
    });
    await show(
      tester,
      window([incident('1', firing: 10000, members: 10000)]),
      width: 1001,
      shippedTheme: true,
    );
    for (final width in [
      759.0,
      760.0,
      1001.0,
      1100.0,
      1101.0,
      1183.0,
      1184.0,
    ]) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpAndSettle();
      for (final text in [
        '10,000\u00a0of 10,000\u00a0firing',
        'Not acknowledged',
      ]) {
        final richText = find.descendant(
          of: find.text(text),
          matching: find.byType(RichText),
        );
        expect(
          tester.renderObject<RenderParagraph>(richText).didExceedMaxLines,
          isFalse,
          reason: '$text at $width px',
        );
        expect(
          tester.getRect(row('1')).contains(tester.getRect(richText).center),
          isTrue,
        );
      }
    }
  });

  testWidgets('ui29 older observations keep their date in incident details', (
    tester,
  ) async {
    final today = testNow.toLocal();
    final yesterday = DateTime(today.year, today.month, today.day - 1, 23, 58);
    final cutoff = yesterday.add(const Duration(minutes: 3));
    final priorCutoff = yesterday.add(const Duration(minutes: 1));
    api.details.addAll([
      () async => members([
        member('20').copyWith(firstJoined: yesterday, lastJoined: yesterday),
      ]),
      () async => members([]),
    ]);
    await show(
      tester,
      window([
        incident('1', status: 'resolved').copyWith(
          canReopen: true,
          resolvedAt: yesterday,
          reopenSeconds: 180,
        ),
        incident('2', status: 'resolved').copyWith(
          canReopen: true,
          resolvedAt: yesterday,
          reopenSeconds: 60,
        ),
      ]),
    );
    await expand(tester, '1');
    expect(
      find.text(
        'Resolved at ${consoleExactTime(yesterday)}, when its last alert '
        'cleared. It reopens only for a matching alert observed before '
        '${consoleClock(cutoff)}.',
      ),
      findsOneWidget,
    );
    expect(find.text(consoleExactTime(yesterday)), findsOneWidget);
    await expand(tester, '2');
    expect(
      find.textContaining('observed before ${consoleExactTime(priorCutoff)}.'),
      findsOneWidget,
    );
  });

  testWidgets('ui12 Related keeps the date of an earlier successor', (
    tester,
  ) async {
    final priorDay = testNow.subtract(const Duration(days: 1));
    api.details.add(
      () async => members(
        [],
        related: [
          ConsoleIncidentRelation(
            incidentId: '4',
            kind: 'cap',
            outgoing: true,
            crossed: true,
            occurredAt: priorDay,
            openedAt: priorDay,
          ),
        ],
      ),
    );
    await show(
      tester,
      window([incident('3', status: 'closed').copyWith(admissionEnd: 'cap')]),
    );
    await expand(tester, '3');
    expect(
      find.text(
        'Followed by incident 4 (not in this list) at '
        '${consoleExactTime(priorDay)}.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('ui29 expanded columns switch independently at 1184', (
    tester,
  ) async {
    api.details.add(() async => members([member('20')]));
    await show(
      tester,
      window([incident('1')]),
      width: 1183,
      shippedTheme: true,
    );
    await expand(tester, '1');
    final opened = find.byKey(const ValueKey('incident-1'));
    for (final width in [
      1001.0,
      1183.0,
      1184.0,
      1280.0,
      1440.0,
    ]) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpAndSettle();
      final state = find.text('State');
      final left = find.text('Left');
      final status = find.text('Open. New matching alerts still join it.');
      final owner = find.text('Nobody yet');
      expect(state, findsOneWidget);
      expect(left, findsOneWidget);
      expect(find.text('Source'), findsOneWidget);
      final ownerStart = tester.getTopLeft(owner);
      final statusStart = tester.getTopLeft(status);
      if (width < 1184) {
        expect(ownerStart.dy, greaterThan(statusStart.dy));
      } else {
        expect(ownerStart.dy, closeTo(statusStart.dy, 1));
        expect(ownerStart.dx, greaterThan(statusStart.dx));
      }
      expect(tester.getSize(opened).height, width < 1184 ? 56 : 40);
    }
  });

  testWidgets('UI29 phones show only a differing peak', (tester) async {
    await show(
      tester,
      window([
        incident('1'),
        incident('2').copyWith(peakSeverity: 'critical'),
        incident(
          '3',
          status: 'resolved',
          firing: 0,
        ).copyWith(peakSeverity: 'error'),
      ]),
      width: 390,
      shippedTheme: true,
    );
    for (final width in [390.0, 759.0]) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpAndSettle();
      expect(find.text('Severity now'), findsNothing);
      Finder within(String id, Finder child) =>
          find.descendant(of: row(id), matching: child);
      expect(within('1', find.textContaining('eak')), findsNothing);
      for (final (id, severity, peak) in [
        ('2', 'Warning', 'peak critical'),
        ('3', 'None', 'peak error'),
      ]) {
        final now = tester.getRect(within(id, find.text(severity)));
        final text = within(id, find.text(peak));
        expect(tester.getRect(text).left, greaterThan(now.right));
        expect(tester.getRect(text).center.dy, closeTo(now.center.dy, 1));
        final style = tester.widget<Text>(text).style!;
        expect(style.color, ConsoleColors.of(tester.element(text)).muted);
        expect(style.fontWeight, isNull);
      }
    }
  });

  testWidgets('a phone alert keeps the drawn space above its text', (
    tester,
  ) async {
    api.details.add(() async => members([member('10', summary: 'plain')]));
    await show(
      tester,
      window([incident('1')]),
      width: 390,
      shippedTheme: true,
    );
    await expand(tester, '1');
    final state = tester.getCenter(find.text('Firing'));
    expect(tester.getTopLeft(find.text('plain')).dy - state.dy, 13);
  });

  testWidgets('UI29 ended status icon and word are muted', (tester) async {
    await show(
      tester,
      window([
        incident('1'),
        incident('2', status: 'resolved', firing: 0),
        incident('3', status: 'closed').copyWith(firingAtClose: 2),
      ]),
      width: 390,
      shippedTheme: true,
    );
    for (final width in [390.0, 820.0, 1184.0]) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpAndSettle();
      final colors = ConsoleColors.of(tester.element(row('1')));
      for (final (id, word, symbol, color) in [
        ('1', 'Open', ConsoleSymbol.open, colors.ink),
        ('2', 'Resolved', ConsoleSymbol.resolved, colors.muted),
        (
          '3',
          width < 1184 ? 'Closed by hand' : 'Closed',
          ConsoleSymbol.closed,
          colors.muted,
        ),
      ]) {
        final text = find.descendant(of: row(id), matching: find.text(word));
        expect(
          tester
              .renderObject<RenderParagraph>(
                find.descendant(of: text, matching: find.byType(RichText)),
              )
              .text
              .style
              ?.color,
          color,
          reason: '$word at $width px',
        );
        final icon = find.descendant(
          of: row(id),
          matching: find.byWidgetPredicate(
            (widget) => widget is ConsoleGlyph && widget.symbol == symbol,
          ),
        );
        expect(tester.widget<ConsoleGlyph>(icon).color, color);
      }
    }
  });

  testWidgets(
    'ui19 departed alerts keep their severity labels and mute the bars',
    (tester) async {
      final active = member('20', summary: 'firing', severity: 'warning');
      api.details.add(
        () async => members([
          active,
          member('21', summary: 'cleared', active: false, departure: 'cleared'),
          member(
            '22',
            summary: 'moved',
            active: false,
            departure: 'split',
            destination: '2',
          ),
          member('23', summary: 'left', active: false),
        ]),
      );
      await show(tester, window([incident('1', members: 4), incident('2')]));
      await expand(tester, '1');
      for (final (summary, muted) in [
        ('firing', false),
        ('cleared', true),
        ('moved', true),
        ('left', true),
      ]) {
        final readingRow = find
            .ancestor(
              of: find.text(summary),
              matching: find.byType(ConsoleReadingRow),
            )
            .last;
        final severity = find.descendant(
          of: readingRow,
          matching: find.text('Warning'),
        );
        final word = tester.widget<Text>(severity);
        final colors = ConsoleColors.of(tester.element(severity));
        final ink = muted ? colors.muted : colors.severity('warning');
        expect(word.style?.color, ink);
        expect(word.style?.fontWeight, FontWeight.w600);
        final bars = find.descendant(
          of: readingRow,
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.size == const Size(22, 12),
          ),
        );
        expect(tester.renderObject(bars), paints..rect(color: ink));
      }
    },
  );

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
        find.byWidgetPredicate(
          (widget) =>
              widget is ConsoleGlyph &&
              widget.symbol == ConsoleSymbol.information,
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
        [for (var n = 51; n <= 250; n++) member('$n', summary: 'Alert $n')],
        accepted: 260,
        next: 'b',
      ),
    ]);
    await show(tester, window([incident('1', members: 260)]));
    await expand(tester, '1');
    final more = find.text('Show 200 more');
    await tester.scrollUntilVisible(more, 400);
    expect(find.text('50 of 260 shown, most severe first'), findsOneWidget);
    await tester.tap(more);
    await tester.pumpAndSettle();
    final focused = find.byWidgetPredicate(
      (w) => w is Focus && w.focusNode?.hasPrimaryFocus == true,
    );
    expect(
      find.descendant(of: focused, matching: find.text('Alert 51')),
      findsOneWidget,
    );
    expect(controller.panel('1')!.rows.map((r) => r.alertId), [
      for (var n = 1; n <= 250; n++) '$n',
    ]);
    expect(api.requests.last.cursor, 'a');
    final collapse = find.text('Collapse incident');
    await tester.scrollUntilVisible(collapse, 500);
    expect(find.text('250 of 260 shown, most severe first'), findsOneWidget);
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    expect(focusedIncident(), '1');
  });

  testWidgets('ui17 expanded_memberships_change_in_place', (tester) async {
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
    await tester.runAsync(() async {
      final font = FontLoader('Atkinson Hyperlegible Next')
        ..addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'));
      await font.load();
    });
    final pending = Completer<ConsoleIncidentMembers>();
    api.details.add(() => pending.future);
    await show(
      tester,
      window([incident('1', members: 90)]),
      shippedTheme: true,
    );
    await expand(tester, '1');
    expect(find.text('Loading alerts'), findsOneWidget);
    final placeholders = find.byKey(const ValueKey('member-placeholders'));
    expect(placeholders, findsOneWidget);
    expect(
      find.descendant(
        of: placeholders,
        matching: find.byType(ExcludeSemantics),
      ),
      findsNWidgets(50),
    );
    expect(find.text('State'), findsOneWidget);
    pending.completeError(
      IncidentConsoleException(code: 'console_read_failed'),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('The alerts in this incident did not load.'),
      findsOneWidget,
    );
    expect(find.text('State'), findsNothing);
    expect(find.byType(ConsoleWarning), findsOneWidget);
    final retry = find.widgetWithText(OutlinedButton, 'Try again');
    expect(retry, findsOneWidget);
    expect(
      tester.getRect(retry).top,
      greaterThan(
        tester
            .getRect(find.text('The alerts in this incident did not load.'))
            .bottom,
      ),
    );
    expect(find.text('Collapse incident'), findsNothing);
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
    final pagingError = find.text(
      'The next alerts did not load. The 1 above loaded earlier and may have changed since.',
    );
    expect(pagingError, findsOneWidget);
    final message = tester.getRect(pagingError);
    final retryRect = tester.getRect(retry);
    final collapse = tester.getRect(
      find.widgetWithText(OutlinedButton, 'Collapse incident'),
    );
    expect(retryRect.left, greaterThan(message.right));
    expect(
      message.center.dy,
      inInclusiveRange(retryRect.top, retryRect.bottom),
    );
    expect(
      retryRect.center.dy,
      inInclusiveRange(collapse.top, collapse.bottom),
    );
  });

  const staleOne =
      'This alert did not update. It loaded earlier and may have changed since.';
  const staleMany =
      'These alerts did not update. They loaded earlier and may have changed since.';
  const memberReadFailed = 'console_read_failed';

  testWidgets('ui refresh failure keeps stale alerts beside current counts', (
    tester,
  ) async {
    api.details.add(
      () async => members([member('10', summary: 'Retained alert')]),
    );
    await show(tester, window([incident('1', firing: 1, members: 1)]));
    await expand(tester, '1');
    final before = FocusManager.instance.primaryFocus;
    api.pendingRefreshes.add(
      () async => throw IncidentConsoleException(code: memberReadFailed),
    );
    await update(
      tester,
      window([incident('1', version: 2, firing: 0, members: 1)]),
    );

    expect(find.text(staleOne), findsOneWidget);
    expect(find.text('1 alert, not firing'), findsOneWidget);
    expect(find.text('Firing'), findsOneWidget);
    expect(controller.phase, ConsolePhase.live);
    expect(FocusManager.instance.primaryFocus, same(before));
    expect(
      tester.getRect(find.text(staleOne)).bottom,
      lessThan(tester.getRect(find.text('Retained alert')).top),
    );

    api.pendingRefreshes.add(
      () async => throw IncidentConsoleException(code: memberReadFailed),
    );
    await tester.tap(row('1'));
    await tester.pump();
    expect(find.text(staleOne), findsNothing);
    await expand(tester, '1');
    expect(find.text(staleOne), findsOneWidget);
    expect(find.text('Retained alert'), findsOneWidget);
  });

  testWidgets('ui refresh retry keeps focus and rows until recovery', (
    tester,
  ) async {
    final old = member('10', summary: 'Retained alert');
    final cleared = old.copyWith(active: false, departure: 'cleared');
    api.details.add(() async => members([old], through: '21'));
    await show(tester, window([incident('1', firing: 1, members: 1)]));
    await expand(tester, '1');
    api.pendingRefreshes.add(
      () async => throw IncidentConsoleException(code: memberReadFailed),
    );
    await update(
      tester,
      window([incident('1', version: 2, firing: 0, members: 1)]),
    );

    final retry = find.widgetWithText(OutlinedButton, 'Try again');
    final pending = Completer<ConsoleIncidentMembers>();
    api.details.add(() => pending.future);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final buttonFocus = tester.widget<OutlinedButton>(retry).focusNode!;
    expect(FocusManager.instance.primaryFocus, same(buttonFocus));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(buttonFocus));
    expect(find.text(staleOne), findsOneWidget);
    expect(find.text('Retained alert'), findsOneWidget);
    expect(api.requests.last.cursor, isNull);
    expect(api.requests.last.through, '21');
    pending.completeError(IncidentConsoleException(code: memberReadFailed));
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, same(buttonFocus));
    expect(find.text(staleOne), findsOneWidget);

    api.details.add(() async => members([cleared], through: '21'));
    api.pendingRefreshes.add(
      () async => ConsoleIncidentMemberRefresh(rows: [cleared]),
    );
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text(staleOne), findsNothing);
    expect(find.text('Retained alert'), findsOneWidget);
    expect(find.text('Cleared'), findsOneWidget);
    expect(focusedIncident(), '1');
    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();
      expect(find.bySemanticsLabel('1 alert loaded.'), findsOneWidget);
      await update(
        tester,
        window([incident('1', version: 3, firing: 1, members: 2)]),
      );
      api.details.add(
        () async =>
            members([member('11', summary: 'Just arrived')], through: '22'),
      );
      await tester.tap(find.text('Show them'));
      await tester.pumpAndSettle();
      expect(find.text('Just arrived'), findsOneWidget);
      expect(find.bySemanticsLabel('1 alert loaded.'), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('ui refresh warning replaces a next-page notice until recovery', (
    tester,
  ) async {
    final first = member('10', summary: 'Clearing member');
    final second = member('20', summary: 'Unchanged member');
    api.details.add(
      () async => members([first, second], accepted: 80, next: 'next'),
    );
    final initial = window([incident('1', firing: 2, members: 80)]);
    await show(tester, initial);
    await expand(tester, '1');
    api.details.add(
      () async => throw IncidentConsoleException(code: memberReadFailed),
    );
    await controller.loadMore('1');
    await tester.pump();
    final nextPageError = find.textContaining('The next alerts did not load.');
    expect(nextPageError, findsOneWidget);

    api.pendingRefreshes.add(
      () async => throw IncidentConsoleException(code: memberReadFailed),
    );
    await update(
      tester,
      window([incident('1', version: 2, firing: 0, members: 80)]),
    );
    expect(find.text('80 alerts, none firing'), findsOneWidget);
    expect(nextPageError, findsNothing);
    expect(find.text(staleMany), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    api.refreshResult = ConsoleIncidentMemberRefresh(
      rows: [
        first.copyWith(active: false, departure: 'cleared'),
        second,
      ],
    );
    await update(
      tester,
      window([incident('1', version: 3, firing: 1, members: 80)]),
    );
    expect(find.text(staleMany), findsNothing);
    expect(nextPageError, findsOneWidget);
    expect(find.text('Clearing member'), findsOneWidget);
    expect(find.text('Cleared'), findsOneWidget);
  });

  testWidgets('ui refresh warning yields to loss of the connection', (
    tester,
  ) async {
    api.details.add(() async => members([member('10')]));
    await show(tester, window([incident('1', firing: 1, members: 1)]));
    await expand(tester, '1');
    api.pendingRefreshes.add(
      () async => throw IncidentConsoleException(code: memberReadFailed),
    );
    await update(
      tester,
      window([incident('1', version: 2, firing: 0, members: 1)]),
    );
    expect(find.text(staleOne), findsOneWidget);

    api.streams.single.addError(
      const ServerpodClientNetworkException('no transport'),
    );
    await tester.pumpAndSettle();
    expect(controller.phase, ConsolePhase.offline);
    expect(find.text(staleOne), findsNothing);
    expect(find.textContaining('Connection lost.'), findsOneWidget);
  });

  testWidgets('a phone places both paging actions below the failure message', (
    tester,
  ) async {
    api.details.add(
      () async => members([member('10')], accepted: 90, next: 'more'),
    );
    await show(
      tester,
      window([incident('1', members: 90)]),
      width: 390,
      shippedTheme: true,
    );
    await expand(tester, '1');
    api.details.add(
      () async => throw IncidentConsoleException(code: 'console_read_failed'),
    );
    await controller.loadMore('1');
    await tester.pumpAndSettle();
    final warning = find.textContaining('The next alerts did not load.');
    final retry = find.widgetWithText(OutlinedButton, 'Try again');
    final collapse = find.widgetWithText(OutlinedButton, 'Collapse incident');
    await tester.ensureVisible(retry);
    await tester.pump();
    expect(
      tester.getRect(retry).top,
      greaterThan(tester.getRect(warning).bottom),
    );
    expect(tester.getCenter(collapse).dy, tester.getCenter(retry).dy);
  });

  for (final width in [390.0, 1440.0]) {
    testWidgets(
      'departure times are muted and links keep their color at $width px',
      (tester) async {
        final left = testNow.add(const Duration(minutes: 2));
        api.details.add(
          () async => members([
            member(
              '10',
              active: false,
              departure: 'cleared',
            ).copyWith(leftAt: left),
            member(
              '11',
              active: false,
              departure: 'merge',
              destination: '2',
            ).copyWith(leftAt: left),
          ]),
        );
        await show(
          tester,
          window([incident('1'), incident('2')]),
          width: width,
          shippedTheme: true,
        );
        await expand(tester, '1');
        final cleared = find.text(
          '${width < 700 ? 'Cleared ' : ''}${consoleClock(left)}',
        );
        final colors = ConsoleColors.of(tester.element(cleared));
        expect(tester.widget<Text>(cleared).style?.color, colors.muted);
        final moved = find.textContaining(
          '${width < 700 ? 'Moved to' : 'To'} ',
        );
        if (width < 700) {
          await tester.scrollUntilVisible(moved, 150);
        }
        expect(tester.widget<Text>(moved).style?.color, colors.muted);
        final link = find.descendant(
          of: find.bySemanticsLabel('Moved to incident 2'),
          matching: find.text('2'),
        );
        expect(tester.widget<Text>(link).style?.color, colors.link);
        if (width >= 700) {
          expect(
            tester
                .widgetList<Text>(find.text(consoleClock(testNow)))
                .every(
                  (joined) => joined.style?.color == colors.muted,
                ),
            isTrue,
          );
          expect(find.text(consoleClock(testNow)), findsNWidgets(2));
        }
      },
    );
  }

  testWidgets(
    'the expanded grouping marks a shortened value with an ellipsis',
    (tester) async {
      await show(
        tester,
        window([
          incident('1').copyWith(
            parts: [
              ConsoleIncidentPart(
                selector: 'labels.request_route',
                value: '/reports/monthly/billing',
                shortened: true,
                hashed: false,
              ),
            ],
          ),
        ]),
      );
      await expand(tester, '1');
      expect(
        find.textContaining(
          'labels.request_route = /reports/monthly/billing… (shortened)',
        ),
        findsOneWidget,
      );
    },
  );

  for (final (width, scale) in [(820.0, 1.0), (1440.0, 1.3), (390.0, 2.0)]) {
    testWidgets(
      'Inline incident text matches its sentence at $width px and $scale×',
      (tester) async {
        const source = '27e8a60d-b41f-4c73-9e52-0f9d38c6ab27';
        api.details.add(
          () async => members(
            [
              member(
                '10',
                active: false,
                departure: 'split',
                destination: '3',
              ).copyWith(leftAt: testNow, alsoIn: ['2']),
              member('11').copyWith(alsoIn: ['4', '5']),
            ],
            related: [relation('2', 'merge')],
          ),
        );
        await show(
          tester,
          window([
            incident('1').copyWith(namespace: source),
            for (final id in ['2', '3', '4', '5']) incident(id),
          ]),
          width: width,
          scale: scale,
          shippedTheme: true,
        );
        await expand(tester, '1');

        double size(RenderParagraph text) =>
            text.textScaler.scale(text.text.style!.fontSize!);
        final inline = <String>{};
        for (final text
            in tester.allRenderObjects.whereType<RenderParagraph>()) {
          var parent = text.parent;
          while (parent != null && parent is! RenderParagraph) {
            parent = parent.parent;
          }
          if (parent is! RenderParagraph) continue;
          final caption = text.text.toPlainText();
          inline.add(caption);
          expect(
            size(text) * text.getTransformTo(parent).getMaxScaleOnAxis(),
            closeTo(size(parent), .01),
            reason: caption,
          );
        }
        final wide = width == 1440;
        expect(inline, {
          'Incident 2',
          for (final id in ['2', '3']) id,
          // The second alert is below the fold of the enlarged phone page.
          if (width != 390) ...['4', '5'],
          if (wide) '38c6ab27.' else ...['27e8a60d-', 'b41f-', '4c73-'],
          if (!wide) ...['9e52-', '0f9d38c6ab27.'],
        });
        if (!wide) return;
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(
          location: tester.getCenter(find.text('38c6ab27.')),
        );
        await tester.pumpAndSettle();
        final tooltip = tester.renderObject<RenderParagraph>(find.text(source));
        expect(tooltip.textScaler.scale(10), closeTo(13, .01));
      },
    );
  }

  for (final (label, index, opened) in [
    ('Moved to incident 2', 0, '2'),
    ('Also in incident 3', 0, '3'),
    ('Also in incident 2', 0, '2'),
    ('Also in incident 3', 1, '3'),
  ]) {
    for (final dy in [-21.0, 21.0]) {
      testWidgets('UI29 phone link $index $label is 44 px high at $dy', (
        tester,
      ) async {
        api.details.add(
          () async => members([
            member(
              '10',
              active: false,
              departure: 'split',
              destination: '2',
            ).copyWith(leftAt: testNow, alsoIn: ['3']),
            member('11').copyWith(alsoIn: ['2', '3']),
          ]),
        );
        await show(
          tester,
          window([incident('1'), incident('2'), incident('3')]),
          width: 390,
          shippedTheme: true,
        );
        await tester.binding.setSurfaceSize(const Size(390, 1600));
        await tester.pumpAndSettle();
        await expand(tester, '1');
        final link = find.bySemanticsLabel(label).at(index);
        await tester.tapAt(tester.getCenter(link) + Offset(0, dy));
        await tester.pumpAndSettle();
        expect(
          find.bySemanticsLabel('Incident $opened details'),
          findsOneWidget,
        );
      });
    }
  }

  testWidgets('a moved alert links to its destination only once', (
    tester,
  ) async {
    api.details.add(
      () async => members([
        member(
          '10',
          active: false,
          departure: 'split',
          destination: '2',
        ).copyWith(leftAt: testNow, alsoIn: ['2', '3']),
      ]),
    );
    await show(tester, window([incident('1'), incident('2'), incident('3')]));
    await expand(tester, '1');
    expect(find.bySemanticsLabel('Moved to incident 2'), findsOneWidget);
    expect(find.bySemanticsLabel('Also in incident 2'), findsNothing);
    expect(find.bySemanticsLabel('Also in incident 3'), findsOneWidget);
  });

  testWidgets(
    'pointer preserves row focus without painting the keyboard outline',
    (tester) async {
      final original = window([incident('1')]);
      await show(tester, original);
      await expand(tester, '1');

      Finder outline(String id) => find.descendant(
        of: row(id),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container && widget.foregroundDecoration != null,
        ),
      );
      expect(focusedIncident(), '1');
      expect(outline('1'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(focusedIncident(), '1');
      expect(outline('1'), findsOneWidget);

      await update(tester, window([incident('2'), incident('1')]));
      await tester.tap(find.text('Show changes'));
      await tester.pumpAndSettle();
      expect(focusedIncident(), '2');
      expect(outline('2'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(focusedIncident(), '2');
      expect(outline('2'), findsOneWidget);
    },
  );

  for (final width in [320.0, 390.0]) {
    testWidgets(
      'expanded incident and held message keep every word at $width px and 200 percent',
      (
        tester,
      ) async {
        await tester.runAsync(() async {
          final font = FontLoader('Atkinson Hyperlegible Next')
            ..addFont(
              rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'),
            );
          await font.load();
        });
        api.details.add(() async => members([member('10')]));
        await show(
          tester,
          window([incident('1042')]),
          width: width,
          scale: 2,
          shippedTheme: true,
        );
        await expand(tester, '1042');
        await update(
          tester,
          window([incident('1043'), incident('1042', status: 'resolved')]),
        );
        final message = find.text(
          '1 new incident, highest warning. 1 other would move.',
        );
        for (final target in [
          message,
          find.descendant(
            of: row('1042'),
            matching: find.text('Not acknowledged'),
          ),
          find.descendant(
            of: row('1042'),
            matching: find.textContaining('1042, opened', findRichText: true),
          ),
          find.descendant(
            of: row('1042'),
            matching: find.textContaining('Changed ', findRichText: true),
          ),
        ]) {
          final element = target.evaluate().single;
          final paragraph = element.renderObject is RenderParagraph
              ? element.renderObject! as RenderParagraph
              : tester.renderObject<RenderParagraph>(
                  find.descendant(of: target, matching: find.byType(RichText)),
                );
          expect(paragraph.didExceedMaxLines, isFalse);
          for (final word in RegExp(
            r'\S+',
          ).allMatches(paragraph.text.toPlainText())) {
            final boxes = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: word.start, extentOffset: word.end),
            );
            expect(
              boxes.map((box) => box.top).toSet(),
              hasLength(1),
              reason: word[0],
            );
          }
        }
        final button = find.widgetWithText(TextButton, 'Show changes');
        expect(
          tester.getRect(button).top,
          greaterThanOrEqualTo(tester.getRect(message).bottom),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Show changes keeps focus when its message grows', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final font = FontLoader('Atkinson Hyperlegible Next')
        ..addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'));
      await font.load();
    });
    final first = incident('1');
    final second = incident('2');
    await show(
      tester,
      window([first, second]),
      width: 600,
      scale: 1.2,
      shippedTheme: true,
    );
    await expand(tester, '1');
    final third = incident('3');
    await update(tester, window([third, first, second]));
    final action = find.text('Show changes');
    final focus = Focus.of(tester.element(action))..requestFocus();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(focus));
    expect(
      tester.getRect(action).top,
      greaterThanOrEqualTo(
        tester.getRect(find.text('1 new incident, highest warning.')).bottom,
      ),
    );

    await update(
      tester,
      window([
        third,
        incident('4'),
        first,
        second.copyWith(status: 'resolved', version: '2', firing: 0),
      ]),
    );
    expect(
      tester.getRect(action).top,
      greaterThanOrEqualTo(
        tester
            .getRect(
              find.text(
                '2 new incidents, highest warning. 1 other would move.',
              ),
            )
            .bottom,
      ),
    );
    expect(FocusManager.instance.primaryFocus, same(focus));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(row('3'), findsOneWidget);
    expect(controller.panel('1'), isNotNull);
  });

  testWidgets('Show them keeps focus when its message wraps', (tester) async {
    await tester.runAsync(() async {
      final font = FontLoader('Atkinson Hyperlegible Next')
        ..addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'));
      await font.load();
    });
    final kept = member('10');
    api.details.add(() async => members([kept]));
    api.refreshResult = ConsoleIncidentMemberRefresh(rows: [kept]);
    await show(
      tester,
      window([incident('1', members: 1, firing: 1)]),
      width: 390,
      scale: 1.6,
      shippedTheme: true,
    );
    await expand(tester, '1');
    await update(tester, window([incident('1', members: 2, version: 2)]));
    final action = find.text('Show them');
    await tester.scrollUntilVisible(action, 150);
    final focus = Focus.of(tester.element(action))..requestFocus();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(focus));
    expect(
      tester.getRect(action).left,
      greaterThan(tester.getRect(find.text('1 alert joined.')).right),
    );

    await update(tester, window([incident('1', members: 1250, version: 3)]));
    expect(
      tester.getRect(action).top,
      greaterThanOrEqualTo(
        tester.getRect(find.text('1,249 alerts joined.')).bottom,
      ),
    );
    expect(FocusManager.instance.primaryFocus, same(focus));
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

  testWidgets('a hidden count change does not tint unaffected rows', (
    tester,
  ) async {
    final unchanged = incident('1');
    final changed = incident('2');
    final ended = incident('3', status: 'resolved');
    await show(tester, window([unchanged, changed, ended], hiddenOpen: 1));
    row('1')
        .evaluate()
        .single
        .findAncestorWidgetOfExactType<IncidentRow>()!
        .focus
        .requestFocus();
    await tester.pump();
    await update(
      tester,
      window([
        incident('1'),
        changed.copyWith(version: '2', owner: 'operator'),
        incident('3', status: 'resolved'),
      ]),
    );
    for (final (id, tinted) in [('1', false), ('2', true), ('3', false)]) {
      final color = ConsoleColors.of(tester.element(row(id)));
      expect(
        find.descendant(
          of: row(id),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color ==
                    (tinted ? color.held : color.surface),
          ),
        ),
        findsOneWidget,
      );
    }
    expect(
      find.text("No more groups are below their rule's threshold."),
      findsOneWidget,
    );
  });

  testWidgets('ui22_an_uncrossed_group_becomes_listed', (tester) async {
    await show(tester, window([incident('1')], hiddenOpen: 1));
    await expand(tester, '1');
    await update(tester, window([incident('2'), incident('1')]));
    final changed = find.text(
      "No more groups are below their rule's threshold.",
    );
    expect(changed, findsOneWidget);
    final highlight = find.ancestor(
      of: changed,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color ==
                ConsoleColors.of(tester.element(changed)).held,
      ),
    );
    expect(highlight, findsOneWidget);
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
      window([incident('1', rule: 'long' * 30)]),
      width: 390,
      scale: 2,
      dark: true,
    );
    await expand(tester, '1');
    final target = tester.getSize(row('1'));
    expect(target.width, lessThanOrEqualTo(390));
    expect(target.height, greaterThanOrEqualTo(44));
    expect(find.text('Severity now'), findsNothing);
    final folded = find.descendant(
      of: row('1'),
      matching: find.byType(RichText),
    );
    for (final element in folded.evaluate()) {
      final paragraph = element.renderObject! as RenderParagraph;
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: paragraph.text.toPlainText(),
      );
    }
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 360.0, 390.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'dated phone cards keep complete timestamps at $width px and $scale×',
        (
          tester,
        ) async {
          await tester.runAsync(() async {
            final font = FontLoader('Atkinson Hyperlegible Next')
              ..addFont(
                rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'),
              );
            await font.load();
          });
          now = DateTime(2026, 12, 16, 10);
          final opened = DateTime(2026, 12, 15, 22, 7);
          final changed = DateTime(2026, 12, 15, 23, 11);
          final cases = [
            ('1033', 'open'),
            ('1234567', 'open'),
            ('1034', 'resolved'),
            ('1234568', 'resolved'),
            ('1035', 'closed'),
            ('1234569', 'closed'),
          ];
          await show(
            tester,
            window([
              for (final (id, status) in cases)
                incident(
                  id,
                  status: status,
                ).copyWith(openedAt: opened, lastChange: changed),
            ]),
            width: width,
            scale: scale,
            shippedTheme: true,
          );

          for (final (id, status) in cases) {
            await tester.scrollUntilVisible(row(id), 125);
            final times = find.descendant(
              of: row(id),
              matching: find.byType(ConsoleTime),
            );
            final openPara = tester.renderObject<RenderParagraph>(
              find.descendant(of: times.at(0), matching: find.byType(RichText)),
            );
            final changePara = tester.renderObject<RenderParagraph>(
              find.descendant(of: times.at(1), matching: find.byType(RichText)),
            );
            for (final (para, text, clock) in [
              (openPara, '$id, opened 15 Dec 22:07', '22:07'),
              (changePara, 'Changed 15 Dec 23:11', '23:11'),
            ]) {
              expect(para.text.toPlainText(), text, reason: status);
              expect(para.didExceedMaxLines, isFalse, reason: text);
              final clockBoxes = para.getBoxesForSelection(
                TextSelection(
                  baseOffset: text.indexOf(clock),
                  extentOffset: text.length,
                ),
              );
              expect(
                clockBoxes.map((box) => box.top).toSet(),
                hasLength(1),
                reason: text,
              );
              expect(
                clockBoxes.every((box) => box.right <= para.size.width),
                isTrue,
              );
            }
            final opening = tester.getRect(times.at(0));
            final update = tester.getRect(times.at(1));
            if (width == 390 && scale == 1 && id.length == 4) {
              expect(update.top, opening.top);
              expect(update.left, greaterThan(opening.right));
            } else if (scale == 2 || width == 320) {
              expect(update.top, greaterThanOrEqualTo(opening.bottom));
            }
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('compact phone empty list keeps the time below Last update', (
    tester,
  ) async {
    await show(
      tester,
      window([], hiddenOpen: 3, hiddenResolved: 12),
      width: 390,
      shippedTheme: true,
    );
    expect(find.text('Last update\n${consoleClock(testNow)}'), findsOneWidget);
  });

  testWidgets('wide incident severity fits in one word at 200 percent', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final font = FontLoader('Atkinson Hyperlegible Next')
        ..addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'));
      await font.load();
    });
    await show(
      tester,
      window([incident('1')]),
      width: 1440,
      scale: 2,
      shippedTheme: true,
    );
    final warning = find.descendant(
      of: row('1'),
      matching: find.text('Warning'),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: warning, matching: find.byType(RichText)),
    );
    expect(
      paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 7),
      ),
      hasLength(1),
    );
  });

  testWidgets('ui30 offscreen incidents mount on keyboard demand', (
    tester,
  ) async {
    await show(
      tester,
      window([for (var index = 1; index <= 500; index++) incident('$index')]),
    );
    expect(row('1'), findsOneWidget);
    expect(row('500'), findsNothing);
    expect(
      find.byType(IncidentRow, skipOffstage: false).evaluate().length,
      lessThan(50),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(focusedIncident(), '1');
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(focusedIncident(), '500');
    expect(row('500').hitTestable(), findsOneWidget);
    expect(row('1'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(focusedIncident(), '499');
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(focusedIncident(), '1');
    expect(row('1').hitTestable(), findsOneWidget);
    expect(row('500'), findsNothing);
  });

  testWidgets(
    'ui7 applying hundreds of insertions retains the reading anchor',
    (
      tester,
    ) async {
      final original = [
        for (var index = 1; index <= 200; index++) incident('$index'),
      ];
      await show(tester, window(original));
      final view = find.byType(CustomScrollView);
      tester.widget<CustomScrollView>(view).controller!.jumpTo(800);
      await tester.pumpAndSettle();
      final anchor = row('21');
      final before = tester.getTopLeft(anchor).dy;
      await update(
        tester,
        window([
          for (var index = 201; index <= 500; index++) incident('$index'),
          ...original,
        ]),
      );
      expect(row('201'), findsNothing);
      await tester.tap(find.text('Show changes'));
      await tester.pumpAndSettle();
      expect(focusedIncident(), '201');
      expect(tester.getTopLeft(anchor).dy, closeTo(before, 1));
    },
  );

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
    await show(tester, window([first, incident('2')]), width: 760);
    final grouped = tester.getRect(
      find.descendant(of: row('1'), matching: find.textContaining('host = ')),
    );
    final firstRow = tester.getRect(row('1'));
    final nextRow = tester.getRect(row('2'));
    expect(grouped.bottom, lessThan(firstRow.bottom));
    expect(nextRow.top, greaterThanOrEqualTo(firstRow.bottom));
  });

  testWidgets('ui30 selecting row text does not expand it', (tester) async {
    await show(tester, window([incident('1', rule: 'selectable')]), width: 390);
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final selectable = find.text('selectable');
    final bounds = tester.getRect(selectable);
    final start = bounds.topLeft + const Offset(2, 8);
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveTo(bounds.topRight + const Offset(-2, 8));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(copied, contains('selectable'));
    expect(controller.panel('1'), isNull);
  });

  testWidgets('ui30_focus_and_selection_operate_independently', (tester) async {
    await show(
      tester,
      window([
        incident('1'),
        incident('2', status: 'closed').copyWith(mergedInto: '1'),
      ]),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(focusedIncident(), '2');
    final outline = find
        .descendant(of: row('2'), matching: find.byType(Container))
        .first;
    final decoration =
        tester.widget<Container>(outline).foregroundDecoration!
            as BoxDecoration;
    expect((decoration.border! as Border).top.width, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.panel('2'), isNotNull);
    expect(focusedIncident(), '2');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(controller.panel('2'), isNull);
    expect(focusedIncident(), '2');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(controller.panel('2'), isNotNull);
    await tester.tap(find.text('incident 1'));
    await tester.pumpAndSettle();
    expect(controller.panel('1'), isNotNull);
    expect(focusedIncident(), '1');
  });

  testWidgets('ui30 Escape closes the incident containing keyboard focus', (
    tester,
  ) async {
    await show(
      tester,
      window([incident('1'), incident('2', members: 3)]),
      width: 820,
    );
    await tester.tap(row('1'));
    await tester.pumpAndSettle();
    await tester.tap(row('2').hitTestable());
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(focusedIncident(), '1');
    final secondPanelHeading = Focus.of(
      tester.element(find.text('3 alerts, 2 firing')),
    );
    secondPanelHeading.requestFocus();
    await tester.pumpAndSettle();
    expect(secondPanelHeading.hasPrimaryFocus, isTrue);
    expect(focusedIncident(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(controller.panel('1'), isNotNull);
    expect(controller.panel('2'), isNull);
    expect(focusedIncident(), '2');
  });

  testWidgets('ui31 announces a second delayed episode to screen readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final view = window([incident('1')]);
    await show(tester, view);

    Future<int> delayedNode() async {
      final reply = Completer<ConsoleIncidentFeed>();
      api.pages.add(() => reply.future);
      final reading = controller.pull();
      now = now.add(const Duration(seconds: 30));
      timers.timers
          .lastWhere(
            (t) => t.isActive && t.duration == const Duration(seconds: 30),
          )
          .fire();
      await tester.pump();
      final warning = find.bySemanticsLabel('This list may be out of date.');
      expect(warning, findsOneWidget);
      final node = tester.getSemantics(warning);
      expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
      reply.complete(changes(view));
      await reading;
      await tester.pump();
      return node.id;
    }

    try {
      final first = await delayedNode();
      final second = await delayedNode();
      expect(second, isNot(first), reason: 'publish a fresh announcement');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('ui31_announcements_and_motion_do_not_compete_with_reading', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final first = incident('1');
    await show(tester, window([first]));
    const initial = '1 open incident, highest warning.';
    Finder polite(String label) => find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.liveRegion == true &&
          w.properties.label == label,
    );
    expect(polite(initial), findsOneWidget);
    final revised = incident('1', version: 2, firing: 1);
    await update(tester, window([revised]));
    final painted = find
        .descendant(of: row('1'), matching: find.byType(Container))
        .first;
    final color = ConsoleColors.of(tester.element(painted));
    expect(
      (tester.widget<Container>(painted).decoration! as BoxDecoration).color,
      color.held,
    );
    expect(polite(initial), findsOneWidget);
    await expand(tester, '1');
    expect(find.text('2 alerts, 1 firing'), findsOneWidget);
    expect(find.bySemanticsLabel('Incident 1 details'), findsOneWidget);
    expect(find.bySemanticsLabel('Alerts in incident 1'), findsOneWidget);
    await update(tester, window([revised, incident('2')]));
    final timer = timers.timers.lastWhere(
      (t) => t.isActive && t.duration == const Duration(seconds: 10),
    );
    await update(tester, window([revised, incident('2'), incident('3')]));
    const superseded = '1 new incident, highest warning.';
    const latest = '2 new incidents, highest warning.';
    expect(polite(initial), findsOneWidget);
    expect(polite(latest), findsNothing);
    now = now.add(const Duration(seconds: 10));
    timer.fire();
    await tester.pump();
    expect(polite(initial), findsNothing);
    expect(polite(superseded), findsNothing);
    expect(polite(latest), findsOneWidget);
    expect(
      tester
          .widgetList<AnimatedRotation>(find.byType(AnimatedRotation))
          .every((w) => w.duration == Duration.zero),
      isTrue,
    );
    semantics.dispose();
  });

  const elsewhere = 'linked elsewhere';

  /// The rack-power incident of the approved drawing.
  ConsoleIncidentView rack(
    String id, {
    String status = 'open',
    int firing = 0,
  }) =>
      incident(
        id,
        status: status,
        firing: firing,
        members: 3,
        rule: 'rack-power',
      ).copyWith(
        parts: [
          ConsoleIncidentPart(
            selector: 'labels.rack',
            value: 'fra2-r14',
            shortened: false,
            hashed: false,
          ),
        ],
      );
  const rackGrouping =
      'This incident has this grouping: rule rack-power, '
      'labels.rack = fra2-r14';

  /// Every node read out, with whether it can be acted on.
  List<({String text, bool plain, bool live})> spoken(WidgetTester tester) {
    final nodes = <({String text, bool plain, bool live})>[];
    void visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      nodes.add((
        text: [data.label, data.tooltip, data.value, data.hint].join('|'),
        plain:
            data.actions == 0 &&
            !data.flagsCollection.isLink &&
            !data.flagsCollection.isButton &&
            data.flagsCollection.isFocused == Tristate.none,
        live: data.flagsCollection.isLiveRegion,
      ));
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(tester.getSemantics(find.byType(IncidentListPage)));
    return nodes;
  }

  List<String> live(WidgetTester tester) => [
    for (final node in spoken(tester))
      if (node.live) node.text,
  ];

  void expectOneLine(WidgetTester tester) {
    expect(find.text(elsewhere), findsOneWidget);
    final read = spoken(tester).where((n) => n.text.contains(elsewhere));
    expect(read.map((n) => (n.text, n.plain, n.live)), [
      ('$elsewhere|||', true, false),
    ]);
    final fact = find
        .ancestor(of: find.text(elsewhere), matching: find.byType(Column))
        .first;
    expect(
      find.descendant(of: fact, matching: find.byType(ConsoleGlyph)),
      findsNothing,
    );
    expect(
      find.ancestor(of: find.text(elsewhere), matching: find.byType(Tooltip)),
      findsNothing,
    );
  }

  for (final (width, scale) in [
    for (final width in [390.0, 699.0, 700.0, 1000.0, 1001.0, 1440.0])
      for (final scale in [1.0, 2.0]) (width, scale),
  ]) {
    testWidgets('TR21 Only hidden links at $width and $scale', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        api.details.add(
          () async => members([member('10')], related: [], elsewhere: true),
        );
        await show(
          tester,
          window([rack('1044', firing: 1)]),
          width: width,
          scale: scale,
          shippedTheme: true,
        );
        expect(find.text(elsewhere), findsNothing);
        await expand(tester, '1044');
        expect(find.text('Related'), findsOneWidget);
        expectOneLine(tester);
        expect(
          find.text('$rackGrouping.', findRichText: true),
          findsOneWidget,
        );
        expect(find.textContaining('put these alerts together'), findsNothing);
        final line = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(elsewhere),
            matching: find.byType(RichText),
          ),
        );
        final status = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.textContaining('No alert is firing.').evaluate().isEmpty
                ? find.textContaining('Warning now.')
                : find.textContaining('No alert is firing.'),
            matching: find.byType(RichText),
          ),
        );
        expect(line.text.style, status.text.style);
        expect(
          line.localToGlobal(Offset.zero).dx,
          status.localToGlobal(Offset.zero).dx,
        );
        expect(focusedIncident(), '1044');
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('TR22 Mixed and replaced links', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final readable = [
        relation('2', 'manual', outgoing: true),
        relation('8', 'manual', outgoing: true, crossed: false),
        relation('9', 'merge'),
      ];
      api.details.add(
        () async => members([
          member('10').copyWith(alsoIn: ['1042']),
          member('11', summary: 'Only hidden'),
        ], related: readable),
      );
      final rows = [rack('1', firing: 2), incident('2'), incident('1042')];
      await show(tester, window(rows));
      await expand(tester, '1');
      Finder merged(String text) =>
          find.textContaining(text, findRichText: true);
      const exception = 'except those merged in';
      expect(merged(exception), findsOneWidget);
      expect(find.text(elsewhere), findsNothing);
      expect(find.bySemanticsLabel('Also in incident 1042'), findsOneWidget);
      expect(merged('Also in'), findsOneWidget);
      final announced = live(tester);
      final focus = FocusManager.instance.primaryFocus;

      var version = 1;
      Future<void> refresh(
        List<ConsoleIncidentRelation>? related, {
        bool hidden = false,
      }) async {
        api.refreshResult = ConsoleIncidentMemberRefresh(
          rows: [],
          related: related,
          linkedElsewhere: hidden,
        );
        await update(
          tester,
          window([
            rows.first.copyWith(version: '${++version}'),
            ...rows.skip(1),
          ]),
        );
        await tester.pumpAndSettle();
        expect(live(tester), announced);
        expect(FocusManager.instance.primaryFocus, same(focus));
      }

      void expectReadable() {
        expect(find.bySemanticsLabel('incident 2'), findsOneWidget);
        expect(
          find.textContaining(
            "incident 8, which is below its rule's threshold and not listed.",
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Incident 9 (not in this list) was merged'),
          findsOneWidget,
        );
      }

      expectReadable();
      await refresh(readable, hidden: true);
      expectReadable();
      expectOneLine(tester);
      expect(merged(exception), findsOneWidget);
      final last = tester.getTopLeft(find.text(elsewhere));
      for (final other in ['incident 8,', 'Incident 9 (']) {
        expect(
          tester.getTopLeft(find.textContaining(other)).dy,
          lessThan(last.dy),
        );
      }
      await refresh(null);
      expectReadable();
      expectOneLine(tester);
      await refresh(readable.take(2).toList(), hidden: true);
      expect(merged(exception), findsNothing);
      expect(merged(rackGrouping), findsOneWidget);
      await refresh([], hidden: true);
      expectOneLine(tester);
      await refresh(readable.take(1).toList());
      expect(find.text(elsewhere), findsNothing);
      expect(find.bySemanticsLabel('incident 2'), findsOneWidget);
      expect(merged(rackGrouping), findsNothing);
      await refresh([]);
      expect(find.text('Related'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await refresh(readable.take(1).toList(), hidden: true);
      await tester.tap(find.bySemanticsLabel('incident 2'));
      await tester.pumpAndSettle();
      expect(focusedIncident(), '2');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('TR23 Neutral history', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      now = DateTime(2026, 12, 24, 15);
      DateTime at(int hour, int minute, int second, [int day = 24]) =>
          DateTime(2026, 12, day, hour, minute, second);
      const marta = 'marta.kowalska@example.test';
      final merged = rack('1', status: 'closed').copyWith(
        closedAt: at(14, 20, 33),
        closedBy: 'piotr.lindqvist@example.test',
        closedByRemoved: true,
      );
      final split = rack('1', firing: 1).copyWith(
        admissionEnd: 'split',
        splitBy: 'piotr.lindqvist@example.test',
        splitByRemoved: true,
      );
      final manual = rack(
        '1',
        status: 'closed',
      ).copyWith(closedBy: marta);
      final cases =
          <(ConsoleIncidentView, String, ConsoleSymbol, String, bool)>[
            (
              merged,
              'Closed',
              ConsoleSymbol.closed,
              'Closed at 14:20:33.',
              true,
            ),
            (
              merged.copyWith(closedAt: at(14, 20, 33, 23)),
              'Closed',
              ConsoleSymbol.closed,
              'Closed on 23 Dec at 14:20:33.',
              true,
            ),
            (
              merged.copyWith(closedAt: null),
              'Closed',
              ConsoleSymbol.closed,
              'Closed.',
              true,
            ),
            (
              split,
              'Open',
              ConsoleSymbol.open,
              'Open. New alerts do not join it automatically.',
              true,
            ),
            (
              manual.copyWith(closedAt: at(13, 26, 4), firingAtClose: 2),
              'Closed by hand',
              ConsoleSymbol.closed,
              'Closed by $marta at 13:26:04. 2 alerts were still firing. '
                  'They stay here, and new alerts do not join it.',
              true,
            ),
            (
              manual.copyWith(
                closedAt: at(12, 31, 45),
                firingAtClose: 0,
                admissionEnd: 'split',
              ),
              'Closed by hand',
              ConsoleSymbol.closed,
              'Closed by $marta at 12:31:45. No alert was firing.',
              true,
            ),
            (
              rack('1', status: 'resolved').copyWith(
                resolvedAt: at(14, 22, 41),
              ),
              'Resolved',
              ConsoleSymbol.resolved,
              'Resolved at 14:22:41, when its last alert cleared. '
                  'It does not reopen.',
              true,
            ),
            (
              rack('1', firing: 1).copyWith(admissionEnd: 'cap'),
              'Open',
              ConsoleSymbol.open,
              'Open. It reached the age limit in its rule, so new alerts no '
                  'longer join it automatically.',
              true,
            ),
          ];
      Future<void> check(double width) async {
        for (final (row_, status, icon, sentence, _) in cases) {
          for (final incoming in [false, true]) {
            api.details.add(
              () async => members(
                [],
                related: [if (incoming) relation('9', 'merge')],
                elsewhere: true,
              ),
            );
            await update(tester, window([row_]));
            await expand(tester, '1');
            final folded = row('1');
            expect(
              tester.getSemantics(folded).label,
              startsWith('Incident 1, $status. '),
              reason: sentence,
            );
            final byHand = status == 'Closed by hand';
            expect(
              find.descendant(
                of: folded,
                matching: find.text(
                  width == 1440 && byHand ? 'Closed' : status,
                ),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(of: folded, matching: find.text('By hand')),
              width == 1440 && byHand ? findsOneWidget : findsNothing,
            );
            expect(
              tester
                  .widgetList<ConsoleGlyph>(
                    find.descendant(
                      of: folded,
                      matching: find.byType(ConsoleGlyph),
                    ),
                  )
                  .map((glyph) => glyph.symbol),
              contains(icon),
            );
            expect(find.text(sentence), findsOneWidget, reason: sentence);
            expectOneLine(tester);
            final splitOff = row_.admissionEnd == 'split';
            expect(
              find.text('$rackGrouping.', findRichText: true),
              splitOff || !incoming ? findsOneWidget : findsNothing,
              reason: sentence,
            );
            expect(find.textContaining('piotr.lindqvist'), findsNothing);
            expect(
              spoken(tester).where((n) => n.text.contains('piotr.lindqvist')),
              isEmpty,
            );
            controller.collapse('1');
            await tester.pump();
          }
        }
      }

      await show(tester, window([]), shippedTheme: true);
      await tester.pumpAndSettle();
      await check(1440);
      await tester.binding.setSurfaceSize(const Size(390, 900));
      await tester.pumpAndSettle();
      await check(390);
    } finally {
      semantics.dispose();
    }
  });

  for (final (width, scale) in [
    for (final width in [390.0, 699.0, 700.0, 1000.0, 1001.0, 1440.0])
      for (final scale in [1.0, 2.0]) (width, scale),
  ]) {
    testWidgets('TR23 Neutral history of an alert at $width and $scale', (
      tester,
    ) async {
      api.details.add(
        () async => members([
          member('12', summary: 'Here'),
          member('10', active: false, summary: 'Gone'),
          member(
            '11',
            active: false,
            departure: 'cleared',
            summary: 'Clear',
          ).copyWith(leftAt: testNow),
        ], related: []),
      );
      await show(
        tester,
        window([rack('1', firing: 1)]),
        width: width,
        scale: scale,
        shippedTheme: true,
      );
      // Rows below the window are not built.
      await tester.binding.setSurfaceSize(Size(width, 2400));
      await tester.pumpAndSettle();
      await expand(tester, '1');

      /// The texts, icons and height of one alert's row.
      ({List<String> texts, int icons, double height}) alert(String summary) {
        final text = find.text(summary, skipOffstage: false);
        final cells = find
            .ancestor(
              of: text,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.role == SemanticsRole.row,
                skipOffstage: false,
              ),
            )
            .evaluate()
            .first;
        final texts = <String>[];
        var icons = 0;
        void visit(Element element) {
          switch (element.widget) {
            case Text(:final data, :final textSpan):
              texts.add(data ?? textSpan!.toPlainText());
            case ConsoleGlyph():
              icons++;
          }
          element.visitChildren(visit);
        }

        visit(cells);
        return (texts: texts, icons: icons, height: cells.size!.height);
      }

      final gone = alert('Gone');
      final here = alert('Here');
      expect(gone.texts.where((text) => text.contains('Left')), ['Left']);
      expect(gone.texts, isNot(contains('')));
      expect(gone.icons, here.icons - 1);
      expect(gone.height, here.height);
      final at = consoleClock(testNow);
      expect(gone.texts.where((text) => text.contains(at)), hasLength(1));
      expect(
        alert('Clear').texts.where((text) => text.contains(at)),
        hasLength(2),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'SN10 panels rename in place and frozen panels keep their names',
    (
      tester,
    ) async {
      ConsoleIncidentMember named(String? name, {bool active = true}) => member(
        '10',
        active: active,
        departure: active ? null : 'cleared',
      ).copyWith(sourceName: name);
      api.details.add(() async => members([named('icinga-fra')]));
      await show(tester, window([incident('1'), incident('2')]));
      await expand(tester, '1');
      expect(find.text('icinga-fra'), findsOneWidget);
      final reads = api.feeds.length;
      api.refreshResult = ConsoleIncidentMemberRefresh(
        rows: [named('icinga-west')],
      );
      timers.fireSafety();
      await tester.pumpAndSettle();
      expect(find.text('icinga-west'), findsOneWidget);
      expect((api.snapshots, api.feeds.length), (1, reads + 1));
      expect(api.requests, hasLength(1));
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              (w.properties.label?.contains('icinga') ?? false) &&
              w.properties.liveRegion == true,
        ),
        findsNothing,
      );
      api.refreshResult = ConsoleIncidentMemberRefresh(rows: [named(null)]);
      timers.fireSafety();
      await tester.pumpAndSettle();
      expect(find.text(testSource.substring(28)), findsOneWidget);
      api.refreshResult = ConsoleIncidentMemberRefresh(
        rows: [named('icinga-west', active: false)],
      );
      timers.fireSafety();
      await tester.pumpAndSettle();
      api.refreshResult = ConsoleIncidentMemberRefresh(
        rows: [named('icinga-new', active: false)],
      );
      await update(tester, window([incident('2')]));
      timers.fireSafety();
      await tester.pumpAndSettle();
      expect(find.text('icinga-west'), findsOneWidget);
      expect(find.text('icinga-new'), findsNothing);
    },
  );

  ConsoleIncidentQuery choices({
    ConsoleIncidentStatus status = .all,
    ConsoleIncidentSeverity severity = .any,
    ConsoleIncidentSort sort = .severity,
    ConsoleIncidentGroup? group,
  }) => ConsoleIncidentQuery(
    status: status,
    severity: severity,
    sort: sort,
    group: group,
  );

  /// Opens the whole console at [path] in a window of [width].
  Future<PlatformRouteInformationProvider> open(
    WidgetTester tester,
    String path, {
    double width = 1440,
    double height = 900,
    double scale = 1,
    bool dark = false,
  }) async {
    await tester.runAsync(() async {
      final font = FontLoader('Atkinson Hyperlegible Next')
        ..addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'));
      await font.load();
    });
    tester.view
      ..physicalSize = Size(width, height)
      ..devicePixelRatio = 1;
    tester.platformDispatcher
      ..textScaleFactorTestValue = scale
      ..platformBrightnessTestValue = dark ? .dark : .light;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final alerts = FakeConsoleApi();
    addTearDown(alerts.close);
    final browser = PlatformRouteInformationProvider(
      initialRouteInformation: RouteInformation(uri: Uri.parse(path)),
    );
    addTearDown(browser.dispose);
    await tester.pumpWidget(
      CorreliaApp(
        key: UniqueKey(),
        alertsApi: alerts,
        incidentsApi: api,
        sessionApi: FakeSessionApi(who: person('ada@example.org')),
        routeInformationProvider: browser,
        clock: () => now,
        localClock: berlin,
        timerFactory: timers.create,
      ),
    );
    await settle(tester);
    return browser;
  }

  /// The announcement that the list makes by itself.
  Finder announced(String text) => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.properties.label == text &&
        (widget.properties.liveRegion ?? false),
  );
  Finder choice(String shown) => find.widgetWithText(OutlinedButton, shown);
  Finder item(String text) => find.widgetWithText(MenuItemButton, text);
  Future<void> pick(WidgetTester tester, String shown, String text) async {
    await tester.tap(choice(shown));
    await tester.pumpAndSettle();
    await tester.tap(item(text));
    await tester.pumpAndSettle();
  }

  Finder focused() => find.byElementPredicate(
    (element) => element == FocusManager.instance.primaryFocus?.context,
  );
  bool hasFocus(Finder target) =>
      find.ancestor(of: focused(), matching: target).evaluate().isNotEmpty;

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  /// Four open and two ended incidents, in groups with some below threshold.
  ConsoleIncidentSnapshot everything() => window(
    [
      for (final id in ['1', '2', '3', '4']) incident(id),
      for (final id in ['5', '6']) incident(id, status: 'resolved', firing: 0),
    ],
    matchedOpen: 4,
    matchedEnded: 2,
    hiddenOpen: 2,
    hiddenResolved: 1,
  );

  testWidgets('IQ11 Choices and clear', (tester) async {
    final semantics = tester.ensureSemantics();
    api.initial = everything();
    final browser = await open(tester, '/incidents');
    final hidden = find.textContaining("rule's threshold");
    expect(hidden, findsNWidgets(2));
    expect(find.text('Clear filters'), findsNothing);

    api.initial = window(
      [incident('1'), incident('2')],
      open: 4,
      ended: 2,
      matchedOpen: 2,
      matchedEnded: 0,
      hiddenOpen: 2,
      hiddenResolved: 1,
    );
    await pick(tester, 'Open and ended', 'Open only');
    expect(hasFocus(choice('Open only')), isTrue);
    await tester.tap(choice('Any severity'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Open incidents count by severity now, ended ones by their peak. '
        'Unknown counts as below warning.',
      ),
      findsOneWidget,
    );
    await tester.tap(item('Error and above'));
    await tester.pumpAndSettle();
    await pick(tester, 'Most severe first', 'Newest first');
    expect(
      '${browser.value.uri}',
      '/incidents?st=open&severity=error&sort=new',
    );
    expect(
      api.queries.last,
      choices(status: .open, severity: .error, sort: .newest),
    );
    expect(find.text('4 open'), findsOneWidget);
    expect(find.text('Filtered: 2 of 4 open'), findsOneWidget);
    expect(find.text('Open 2'), findsOneWidget);
    expect(find.textContaining('Resolved and closed'), findsNothing);
    expect(hidden, findsNothing);
    // Without the most severe one first there is no highest to name.
    expect(announced('2 open incidents.'), findsOneWidget);

    // Choosing the same value again reads and announces nothing.
    final reads = api.queries.length;
    await pick(tester, 'Newest first', 'Newest first');
    expect(api.queries, hasLength(reads));
    expect(hasFocus(choice('Newest first')), isTrue);

    api.initial = everything();
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect('${browser.value.uri}', '/incidents?sort=new');
    expect(hasFocus(choice('Open and ended')), isTrue);
    expect(find.text('Clear filters'), findsNothing);
    expect(row('4'), findsOneWidget);
    expect(hidden, findsNWidgets(2));
    await pick(tester, 'Newest first', 'Most severe first');
    expect('${browser.value.uri}', '/incidents');

    // Ended incidents match by their peak and have one order.
    api.initial = window(
      [incident('5', status: 'resolved', firing: 0)],
      open: 4,
      ended: 2,
      matchedOpen: 0,
      matchedEnded: 1,
      hiddenOpen: 2,
      hiddenResolved: 1,
    );
    final ended = await open(
      tester,
      '/incidents?st=ended&severity=critical&sort=new',
    );
    expect(find.text('Filtered: 1 of 2 resolved or closed'), findsOneWidget);
    expect(find.textContaining('matched by peak severity'), findsOneWidget);
    expect(
      find.descendant(of: row('5'), matching: find.text('None')),
      findsOneWidget,
    );
    expect(find.textContaining(RegExp(r'^Open \d')), findsNothing);
    expect(find.text('Ordered by last change'), findsOneWidget);
    expect(choice('Newest first'), findsNothing);
    await pick(tester, 'Ended only', 'Open and ended');
    expect('${ended.value.uri}', '/incidents?severity=critical&sort=new');
    expect(choice('Newest first'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('IQ12 No match or too many', (tester) async {
    final semantics = tester.ensureSemantics();
    const none = 'No incident matches the filters';
    for (final (path, label) in [
      ('/incidents', 'Any severity'),
      ('/incidents?st=ended', 'Any severity'),
    ]) {
      api.initial = everything();
      final browser = await open(tester, path);
      api.initial = window(
        [],
        open: 4,
        ended: 2,
        matchedOpen: 0,
        matchedEnded: 0,
        hiddenOpen: 2,
        hasRules: false,
      );
      await pick(tester, label, 'Critical only');
      expect(find.text(none), findsOneWidget);
      expect(
        find.text(
          'Without them the list has 4 open and 2 resolved or closed incidents.',
        ),
        findsOneWidget,
      );
      expect(announced('$none.'), findsOneWidget);
      expect(find.textContaining("rule's threshold"), findsNothing);
      expect(hasFocus(choice('Critical only')), isTrue);
      api.initial = everything();
      await tester.tap(find.text('Clear filters').last);
      await tester.pumpAndSettle();
      expect('${browser.value.uri}', '/incidents');
      expect(hasFocus(choice('Open and ended')), isTrue);
    }

    // The totals count every match, while the window holds only some.
    ConsoleIncidentSnapshot limited(int open, int ended, int shownOpen) =>
        window(
          [
            for (var n = 0; n < shownOpen; n++) incident('$n'),
            for (var n = shownOpen; n < 500; n++)
              incident('$n', status: 'resolved'),
          ],
          open: 600,
          ended: 700,
          matchedOpen: open,
          matchedEnded: ended,
        );
    for (final (path, snapshot, notice, last) in [
      (
        '/incidents?severity=error',
        limited(501, 12, 500),
        '500 of 513 matching incidents shown. '
            '1 open and 12 resolved and closed incidents are missing.',
        '1 open and 12 resolved and closed incidents that match are not shown.',
      ),
      (
        '/incidents?severity=error',
        limited(499, 2, 499),
        '500 of 501 matching incidents shown. '
            'All matching open ones are included. '
            '1 older resolved or closed incident is missing.',
        '1 older resolved or closed incident that matches is not shown.',
      ),
      (
        '/incidents?st=open',
        limited(501, 0, 500),
        '500 of 501 matching incidents shown. 1 open incident is missing.',
        '1 open incident that matches is not shown.',
      ),
      (
        '/incidents?st=ended',
        limited(0, 513, 0),
        '500 of 513 matching incidents shown. '
            '13 older resolved and closed incidents are missing.',
        '13 older resolved and closed incidents that match are not shown.',
      ),
      (
        '/incidents?severity=error',
        limited(400, 100, 400),
        'Filtered: 400 of 600 open, 100 of 700 resolved or closed',
        null,
      ),
    ]) {
      api.initial = snapshot;
      await open(tester, path, height: 50000);
      expect(status(notice), findsOneWidget, reason: path);
      final line = find.textContaining('not shown.');
      expect(line, last == null ? findsNothing : findsOneWidget);
      if (last != null) {
        expect(find.text(last), findsOneWidget);
        expect(
          tester.getTopLeft(line).dy,
          greaterThan(tester.getBottomLeft(row('499')).dy),
        );
      }
    }
    semantics.dispose();
  });

  for (final (width, scale, direct) in [
    (1440.0, 1.0, true),
    (1400.0, 1.0, true),
    (1217.0, 1.0, true),
    (901.0, 1.0, true),
    (900.0, 1.0, true),
    (760.0, 1.0, true),
    (700.0, 1.0, true),
    (699.0, 1.0, true),
    (680.0, 1.0, true),
    (679.0, 1.0, false),
    (390.0, 1.0, false),
    (320.0, 1.0, false),
    (1440.0, 2.0, true),
    (1400.0, 2.0, true),
    (1360.0, 2.0, true),
    (1358.0, 2.0, false),
    (1217.0, 2.0, false),
    (901.0, 2.0, false),
    (760.0, 2.0, false),
    (390.0, 2.0, false),
    (320.0, 2.0, false),
  ]) {
    testWidgets('IQ13 Fold and use a menu at $width px and scale $scale', (
      tester,
    ) async {
      final dark = width == 901 || width == 390;
      api.initial = window(
        [incident('1')],
        matchedOpen: 1,
        matchedEnded: 0,
      );
      await open(
        tester,
        '/incidents?severity=warning&sort=chg',
        width: width,
        height: scale == 1 ? 900 : 1600,
        scale: scale,
        dark: dark,
      );
      final filters = find.widgetWithText(OutlinedButton, 'Filters, 1 set');
      expect(filters, direct ? findsNothing : findsOneWidget);
      if (!direct) {
        await tester.tap(filters);
        await tester.pumpAndSettle();
        expect(find.text('Keeps the order'), findsOneWidget);
      }
      final clear = find.widgetWithText(TextButton, 'Clear filters');
      final buttons = [
        choice('Open and ended'),
        choice('Warning and above'),
        clear,
        choice('Last change first').last,
      ];
      final folded = MediaQueryData.fromView(tester.view);
      for (final button in buttons) {
        final place = tester.getRect(button);
        expect(place.left, greaterThanOrEqualTo(0));
        expect(place.right, lessThanOrEqualTo(folded.size.width));
        expect(
          place.height,
          greaterThanOrEqualTo(direct && width >= 700 * scale ? 32 : 44),
        );
        final label = tester.renderObject<RenderParagraph>(
          find.descendant(of: button, matching: find.byType(RichText)).first,
        );
        expect(label.didExceedMaxLines, isFalse);
        if (direct) {
          expect(place.top, tester.getRect(buttons.first).top);
          expect(label.size.height, 20 * scale);
        }
      }
      for (final (shown, text) in [
        ('Open and ended', 'Ended incidents are resolved or closed.'),
        ('Warning and above', 'Unknown counts as below warning.'),
        ('Last change first', 'Orders open incidents.'),
      ]) {
        await tester.tap(choice(shown).last);
        await tester.pumpAndSettle();
        final note = tester.getRect(find.textContaining(text));
        expect(note.left, greaterThanOrEqualTo(8));
        expect(note.right, lessThanOrEqualTo(folded.size.width - 8));
        await press(tester, LogicalKeyboardKey.escape);
        expect(find.byType(MenuItemButton), findsNothing);
        expect(hasFocus(choice(shown).last), isTrue);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('IQ13 the choices work by keyboard and by speech', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    api.initial = everything();
    final browser = await open(tester, '/incidents');
    choiceNode(String label) => tester.getSemantics(
      find.bySemanticsLabel(label),
    );
    Focus.of(tester.element(find.text('Open and ended'))).requestFocus();
    await tester.pumpAndSettle();
    expect(
      choiceNode('Status: Open and ended'),
      isSemantics(
        isButton: true,
        hasExpandedState: true,
        isExpanded: false,
        hasTapAction: true,
        isFocused: true,
      ),
    );
    await press(tester, LogicalKeyboardKey.tab);
    expect(hasFocus(choice('Any severity')), isTrue);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(hasFocus(item('Any severity')), isTrue);
    expect(
      tester.getSemantics(item('Any severity')),
      isSemantics(
        label: 'Any severity',
        isChecked: true,
        hasCheckedState: true,
        isInMutuallyExclusiveGroup: true,
        isFocused: true,
      ),
    );
    final menu = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.role == SemanticsRole.menu,
    );
    expect(
      tester.getSemantics(menu),
      isSemantics(
        label: 'Severity',
        hint:
            'Open incidents count by severity now, ended ones by their peak. '
            'Unknown counts as below warning.',
      ),
    );
    for (final (key, text) in [
      (LogicalKeyboardKey.end, 'Warning and above'),
      (LogicalKeyboardKey.arrowUp, 'Error and above'),
      (LogicalKeyboardKey.home, 'Any severity'),
      (LogicalKeyboardKey.arrowDown, 'Critical only'),
    ]) {
      await press(tester, key);
      expect(hasFocus(item(text)), isTrue, reason: text);
    }
    await press(tester, LogicalKeyboardKey.tab);
    expect(find.byType(MenuItemButton), findsNothing);
    for (final text in ['Any team', 'Any owner', 'Any rule', 'Any source']) {
      expect(hasFocus(choice(text)), isTrue, reason: text);
      await press(tester, LogicalKeyboardKey.tab);
    }
    expect(hasFocus(choice('Most severe first')), isTrue);
    expect('${browser.value.uri}', '/incidents');
    await press(tester, LogicalKeyboardKey.enter);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(tester, LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.byType(MenuItemButton), findsNothing);
    expect(hasFocus(choice('Any source')), isTrue);
    await press(tester, LogicalKeyboardKey.tab);

    // A held key opens the menu once and chooses nothing by itself.
    final reads = api.queries.length;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(hasFocus(item('Most severe first')), isTrue);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect('${browser.value.uri}', '/incidents?sort=new');
    expect(api.queries, hasLength(reads + 1));
    expect(find.byType(MenuItemButton), findsNothing);
    expect(hasFocus(choice('Newest first')), isTrue);
    await press(tester, LogicalKeyboardKey.tab);
    expect(focusedIncident(), '1');
    semantics.dispose();
  });

  testWidgets('IQ13 crossing the fold keeps the reader in the choices', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    api.initial = window([incident('1')], matchedOpen: 1, matchedEnded: 0);
    await open(
      tester,
      '/incidents?st=open&severity=error&sort=new',
      width: 680,
    );
    Future<void> resize(double width) async {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
    }

    final filters = find.widgetWithText(OutlinedButton, 'Filters, 2 set');
    await tester.tap(choice('Error and above'));
    await tester.pumpAndSettle();
    await resize(679);
    expect(hasFocus(filters), isTrue);
    expect(choice('Open only'), findsNothing);
    const spoken = 'Filters, 2 set, Open only, error and above, newest first';
    expect(
      tester.getSemantics(find.bySemanticsLabel(spoken)),
      isSemantics(hasExpandedState: true, isExpanded: false),
    );
    await press(tester, LogicalKeyboardKey.enter);
    await tester.tap(choice('Newest first'));
    await tester.pumpAndSettle();
    await resize(680);
    expect(hasFocus(choice('Newest first')), isTrue);
    await resize(679);
    await resize(680);
    expect(hasFocus(choice('Open only')), isTrue);
    await resize(679);

    // Filters stays open after a choice. Escape closes only what is open.
    await press(tester, LogicalKeyboardKey.enter);
    await pick(tester, 'Newest first', 'Most severe first');
    expect(hasFocus(choice('Most severe first')), isTrue);
    expect(find.text('Keeps the order'), findsNothing);
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.escape);
    expect(hasFocus(choice('Most severe first')), isTrue);
    await press(tester, LogicalKeyboardKey.escape);
    expect(hasFocus(filters), isTrue);
    expect(choice('Most severe first'), findsNothing);

    // Clear also works from the list while Filters is closed.
    await press(tester, LogicalKeyboardKey.enter);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(hasFocus(choice('Open and ended')), isTrue);
    api.initial = window([], open: 1, matchedOpen: 0, matchedEnded: 0);
    await pick(tester, 'Any severity', 'Critical only');
    await press(tester, LogicalKeyboardKey.escape);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(hasFocus(choice('Filters')), isTrue);
    semantics.dispose();
  });

  /// The field above the list whose spoken name starts with [name].
  Finder field(String name) => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.child is TextField &&
        (widget.properties.label ?? '').startsWith(name),
  );
  const everyChoice =
      '/incidents?st=open&severity=error&sort=new&q=full'
      '&from=2026-11-12T13:05:00Z&until=2026-11-12T13:10:00Z';

  // The width of the list, the text scale, and whether all choices fit.
  for (final (width, scale, direct) in [
    (1440.0, 1.0, true),
    (680.0, 1.0, true),
    (679.0, 1.0, false),
    (320.0, 1.0, false),
    (1440.0, 2.0, true),
    (1360.0, 2.0, true),
    (1358.0, 2.0, false),
    (320.0, 2.0, false),
  ]) {
    testWidgets('SG15 Operate the controls at $width px and scale $scale', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      api.initial = window(
        [incident('1')],
        matchedOpen: 1,
        matchedEnded: 0,
        reasons: {},
      );
      await open(
        tester,
        everyChoice,
        width: width,
        height: 900 * scale,
        scale: scale,
        dark: scale == 2,
      );
      final opened = find.bySemanticsLabel('Opening time: 14:05 to 14:10');
      final search = choice('Search');
      final page = Offset.zero & tester.view.physicalSize;
      final touch = direct && width >= 700 * scale ? 32.0 : 44.0;
      if (direct) {
        final line = tester.getRect(field('Search incidents'));
        expect(line.width, greaterThanOrEqualTo(176 * scale));
        expect(tester.getRect(search).center.dy, line.center.dy);
        expect(tester.getRect(opened).center.dy, line.center.dy);
        expect(
          tester.getRect(choice('Open only')).top,
          greaterThan(line.bottom),
        );
      } else {
        const spoken =
            'Filters, 3 set, Open only, error and above, '
            'opened 14:05 to 14:10, newest first';
        final filters = find.bySemanticsLabel(spoken);
        expect(
          tester.getRect(filters).top,
          greaterThan(tester.getRect(search).bottom),
        );
        expect(opened, findsNothing);
        await tester.tap(filters);
        await tester.pumpAndSettle();
      }
      await tester.tap(opened);
      await tester.pumpAndSettle();
      expect(hasFocus(field('From')), isTrue);
      final button = tester.getRect(opened);
      for (final part in [
        field('From'),
        field('Before'),
        choice('Apply'),
        find.widgetWithText(TextButton, 'Remove times'),
      ]) {
        final place = tester.getRect(part);
        expect(place.top, greaterThan(button.bottom));
        expect(page.expandToInclude(place), page);
        expect(place.height, greaterThanOrEqualTo(touch));
      }
      // Escape closes the inner box and then Filters. Neither drops a draft.
      await tester.enterText(
        find.descendant(of: field('From'), matching: find.byType(TextField)),
        '14:00',
      );
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.escape);
      expect(field('From'), findsNothing);
      expect(hasFocus(opened), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('2026-11-12 14:00'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      await press(tester, LogicalKeyboardKey.escape);
      expect(opened, direct ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  // The width of the window, the text scale, and whether all choices fit.
  for (final (width, scale, direct) in [
    (1440.0, 1.0, true),
    (1400.0, 1.0, true),
    (1217.0, 1.0, true),
    (901.0, 1.0, true),
    (760.0, 1.0, true),
    (680.0, 1.0, true),
    (390.0, 1.0, false),
    (320.0, 1.0, false),
    (1440.0, 2.0, true),
    (1400.0, 2.0, true),
    (1217.0, 2.0, false),
    (901.0, 2.0, false),
    (760.0, 2.0, false),
    (680.0, 2.0, false),
    (390.0, 2.0, false),
    (320.0, 2.0, false),
  ]) {
    testWidgets(
      'SG15-G Reach the menu across folds at $width px and scale $scale',
      (tester) async {
        final semantics = tester.ensureSemantics();
        api.initial = window(
          [incident('1')],
          matchedOpen: 1,
          matchedEnded: 0,
          reasons: {},
          groupCounts: {'1': 1},
        );
        for (final dark in [false, true]) {
          final browser = await open(
            tester,
            '$everyChoice&group=team',
            width: width,
            height: 1000 * scale,
            scale: scale,
            dark: dark,
          );
          final page = Offset.zero & tester.view.physicalSize;
          final group = find.bySemanticsLabel(RegExp('^Group: '));
          final order = find.bySemanticsLabel(RegExp('^Order: '));
          if (direct) {
            final line = tester.getRect(field('Search incidents'));
            expect(line.width, greaterThanOrEqualTo(176 * scale));
            expect(tester.getRect(group).center.dy, line.center.dy);
            expect(
              tester.getRect(group).right,
              within(distance: .5, from: tester.getRect(order).right),
            );
            expect(
              tester.getRect(order).top,
              greaterThan(tester.getRect(group).bottom),
            );
          } else {
            expect(group, findsNothing);
            await tester.tap(
              find.bySemanticsLabel(
                'Filters, 3 set, Open only, error and above, '
                'opened 14:05 to 14:10, by\u00a0team, newest first',
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.getRect(group).top,
              greaterThan(tester.getRect(order).bottom),
            );
            expect(
              tester.getRect(find.text('Clear filters')).top,
              greaterThan(tester.getRect(group).bottom),
            );
          }
          final place = tester.getRect(group);
          expect(page.expandToInclude(place), page);
          expect(
            place.height,
            greaterThanOrEqualTo(direct && width >= 700 * scale ? 32 : 44),
          );

          // Down opens at the checked value. Enter applies another one once.
          await tester.tap(group);
          await tester.pumpAndSettle();
          const names = ['Not grouped', 'By team', 'By rule', 'By owner'];
          expect(
            [
              for (final button in tester.widgetList(
                find.descendant(
                  of: find.byType(MenuItemButton),
                  matching: find.byType(Text),
                ),
              ))
                (button as Text).data,
            ],
            names,
          );
          const note =
              'Groups open incidents. The group of the incident that comes '
              'first in the chosen order is at the top.';
          final box = tester.getRect(find.text(note));
          expect(page.expandToInclude(box), page);
          expect(
            tester.getSemantics(
              find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics &&
                    widget.properties.role == SemanticsRole.menu,
              ),
            ),
            isSemantics(label: 'Group', hint: note),
          );
          expect(tester.getSemantics(group), isSemantics(isExpanded: true));
          await press(tester, LogicalKeyboardKey.escape);
          expect(hasFocus(choice('By team').last), isTrue);
          await press(tester, LogicalKeyboardKey.arrowDown);
          expect(hasFocus(item('By team')), isTrue);
          for (final (key, name) in [
            (LogicalKeyboardKey.home, names.first),
            (LogicalKeyboardKey.end, names.last),
          ]) {
            await press(tester, key);
            expect(hasFocus(item(name)), isTrue, reason: name);
          }
          final reads = api.queries.length;
          await press(tester, LogicalKeyboardKey.enter);
          expect(api.queries, hasLength(reads + 1));
          expect(browser.value.uri.queryParameters['group'], 'owner');
          expect(hasFocus(choice('By owner').last), isTrue);
          expect(find.bySemanticsLabel('Group: By owner'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        semantics.dispose();
      },
    );
  }

  testWidgets('SG15-G Reach the menu across folds by keyboard', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    api.initial = window(
      [incident('1')],
      matchedOpen: 1,
      matchedEnded: 0,
      reasons: {},
      groupCounts: {'1': 1},
    );
    // The hint shortens beside a range. A long range gives way to the field.
    for (final (until, range, hint) in [
      ('2026-11-10T13:10:00Z', '14:05 to 14:10', 'Search incidents'),
      (
        '2026-11-12T13:10:00Z',
        'Opening times set',
        'Number, rule, host, owner or alert',
      ),
    ]) {
      await open(
        tester,
        '/incidents?from=2026-11-10T13:05:00Z&until=$until&group=rule',
        width: 680,
      );
      final search = field('Search incidents');
      expect(find.textContaining(range), findsOneWidget);
      expect(tester.getRect(search).width, greaterThanOrEqualTo(176));
      expect(
        find.descendant(of: search, matching: find.text(hint)),
        findsOneWidget,
      );
    }
    Future<void> resize(double width) async {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
    }

    Future<void> back() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await press(tester, LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }

    // Tab goes from the times to the group and on to the next line.
    Focus.of(tester.element(find.text('Opening times set'))).requestFocus();
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.tab);
    expect(hasFocus(choice('By rule')), isTrue);
    await press(tester, LogicalKeyboardKey.tab);
    expect(hasFocus(choice('Open and ended')), isTrue);
    await back();
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.tab);
    expect(find.byType(MenuItemButton), findsNothing);
    expect(hasFocus(choice('Open and ended')), isTrue);
    await back();
    await back();
    expect(hasFocus(find.text('Opening times set')), isFalse);
    expect(hasFocus(choice('Opening times set')), isTrue);

    // An open menu closes at the fold, which takes its focus over.
    await tester.tap(choice('By rule'));
    await tester.pumpAndSettle();
    await resize(679);
    final filters = find.widgetWithText(OutlinedButton, 'Filters, 1 set');
    expect(hasFocus(filters), isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    await pick(tester, 'By rule', 'By team');
    expect(hasFocus(choice('By team')), isTrue);
    await resize(680);
    expect(hasFocus(choice('By team')), isTrue);
    await resize(679);
    expect(hasFocus(filters), isTrue);

    // Escape closes the menu before Filters.
    await press(tester, LogicalKeyboardKey.enter);
    await tester.tap(choice('By team'));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.escape);
    expect(hasFocus(choice('By team')), isTrue);
    await press(tester, LogicalKeyboardKey.escape);
    expect(hasFocus(filters), isTrue);

    // Grouping alone tints Filters and shows no default order beside it.
    await tester.tap(filters);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Filters, By\u00a0team'),
      findsOneWidget,
    );
    await tester.ensureVisible(row('1'));
    await tester.pumpAndSettle();
    await tester.tap(row('1'));
    await tester.pumpAndSettle();
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      final expanded = tester.widget<IncidentRow>(find.byType(IncidentRow));
      await press(tester, key);
      expect(
        tester.widget<IncidentRow>(find.byType(IncidentRow)).open,
        isNot(expanded.open),
      );
    }
    semantics.dispose();
  });

  testWidgets('SG15 Operate the controls by keyboard across the fold', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    api.initial = window(
      [incident('1'), incident('2')],
      matchedOpen: 2,
      matchedEnded: 0,
      reasons: {},
    );
    await open(tester, everyChoice);
    final opened = find.bySemanticsLabel('Opening time: 14:05 to 14:10');
    Future<void> goTo(Finder place) async {
      await press(tester, LogicalKeyboardKey.tab);
      expect(hasFocus(place), isTrue, reason: '$place');
    }

    final input = find.descendant(
      of: field('Search incidents'),
      matching: find.byType(TextField),
    );
    await tester.showKeyboard(input);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(field('Search incidents')).getSemanticsData().hint,
      'Search text stays in browser history and shared links. '
      'Do not enter secrets.',
    );
    // The keys of the list edit the text while the field has the focus.
    final text = tester.widget<TextField>(input).controller!;
    for (final (key, offset) in [
      (LogicalKeyboardKey.home, 0),
      (LogicalKeyboardKey.arrowRight, 1),
      (LogicalKeyboardKey.end, 4),
    ]) {
      await press(tester, key);
      expect(text.selection.extentOffset, offset);
      expect(hasFocus(field('Search incidents')), isTrue);
    }
    await goTo(find.bySemanticsLabel('Clear search'));
    await goTo(choice('Search'));
    await goTo(opened);
    await press(tester, LogicalKeyboardKey.enter);
    expect(hasFocus(field('From')), isTrue);
    await goTo(field('Before'));
    await goTo(choice('Apply'));
    await goTo(find.widgetWithText(TextButton, 'Remove times'));
    await goTo(choice('Not grouped'));
    await goTo(choice('Open only'));
    // A menu takes the place of the box.
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(field('From'), findsNothing);
    await press(tester, LogicalKeyboardKey.escape);
    await goTo(choice('Error and above'));
    await goTo(choice('Any team'));
    await goTo(choice('Any owner'));
    await goTo(choice('Any rule'));
    await goTo(choice('Any source'));
    await goTo(find.widgetWithText(TextButton, 'Clear filters'));
    await goTo(choice('Newest first'));
    await press(tester, LogicalKeyboardKey.tab);
    expect(focusedIncident(), '1');

    // The error comes before the warning, and Enter submits like the button.
    await tester.enterText(input, 'a' * 129);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    const long = 'Use at most 128 characters. This text has 129.';
    expect(find.text(long), findsOneWidget);
    expect(
      tester.getSemantics(field('Search incidents')).getSemanticsData().hint,
      startsWith('$long Search text stays'),
    );
    await tester.enterText(input, 'fuller');
    await tester.pumpAndSettle();
    expect(find.text(long), findsNothing);

    // The draft and the focus of the text field cross the fold.
    Future<void> resize(double width) async {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
    }

    await resize(600);
    expect(hasFocus(field('Search incidents')), isTrue);
    expect(text.text, 'fuller');
    await resize(1440);
    expect(hasFocus(field('Search incidents')), isTrue);
    // A box that the other layout does not show hands its focus over.
    await tester.tap(opened);
    await tester.pumpAndSettle();
    expect(hasFocus(field('From')), isTrue);
    await resize(600);
    expect(
      hasFocus(find.widgetWithText(OutlinedButton, 'Filters, 3 set')),
      isTrue,
    );
    await resize(1440);
    expect(field('From'), findsNothing);
    semantics.dispose();
  });

  const storageTeam = {'storage': 'Storage'};
  const teams = {
    'net': 'Network',
    'nt': 'no team',
    ...storageTeam,
    'support-51': 'Support',
  };
  const alexId = '0190a6f0-1111-7000-8000-00000000000a';

  /// One open incident and the [names] of the chosen values.
  ConsoleIncidentSnapshot named(
    Map<ConsoleChoiceKind, Map<String, String>> names,
  ) => window(
    [incident('1')],
    matchedOpen: 1,
    matchedEnded: 0,
    names: [
      for (final MapEntry(:key, :value) in names.entries)
        ...nameResult(key, value).items,
    ],
  );

  /// The button of the [name] menu, by what it says.
  Finder menuOf(String name, [String shown = '.*']) =>
      find.bySemanticsLabel(RegExp('^$name: $shown\$'));
  final dialog = find.byWidgetPredicate(
    (widget) =>
        widget is Semantics && widget.properties.role == SemanticsRole.dialog,
  );
  Finder inside(Finder part) => find.descendant(of: dialog, matching: part);
  final typing = inside(find.byType(TextField));

  /// What the open menu offers, as it is spoken, in order.
  List<String> offered(WidgetTester tester) => [
    for (final button in find.byType(MenuItemButton).evaluate())
      tester
          .getSemantics(find.byWidget(button.widget))
          .getSemanticsData()
          .label,
  ];

  /// What the open menu says for itself.
  String? spokenStatus(WidgetTester tester) => tester
      .widgetList<Semantics>(inside(find.byType(Semantics)))
      .where((widget) => widget.properties.liveRegion ?? false)
      .firstOrNull
      ?.properties
      .label;
  Future<void> shiftTab(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(tester, LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }

  testWidgets('NF15 Type and choose', (tester) async {
    final semantics = tester.ensureSemantics();
    var more = true;
    api
      ..initial = named({})
      ..names = (kind, prefix) async => nameResult(
        kind,
        prefix == 'St' ? storageTeam : teams,
        more: more && prefix.isEmpty,
      );
    final browser = await open(tester, '/incidents');
    await tester.tap(menuOf('Team', 'Any team'));
    await tester.pumpAndSettle();
    expect(hasFocus(typing), isTrue);
    expect(offered(tester), [
      'Any team',
      'My teams, where you are a member',
      'No team',
      'Network, key net',
      'no team, key nt',
      'Storage',
      'Support, key support-51',
    ]);
    const hint = 'First 50 shown. Type more of the name or key.';
    expect(spokenStatus(tester), hint);
    expect(
      tester.getTopLeft(find.text(hint)).dy,
      greaterThan(
        tester.getBottomLeft(item('Network\u00a0\u00a0net')).dy,
      ),
    );

    // What surely matches stays while the server looks for the rest.
    await tester.enterText(typing, 'St');
    await tester.pumpAndSettle();
    expect(offered(tester).skip(3), ['Storage']);
    expect(spokenStatus(tester), 'Looking for more names');
    expect(api.lookups, [(ConsoleChoiceKind.team, '')]);
    timers.fireLatest();
    await tester.pumpAndSettle();
    expect(api.lookups.last, (ConsoleChoiceKind.team, 'St'));
    expect(spokenStatus(tester), isNull);
    expect('${browser.value.uri}', '/incidents');

    final reads = api.queries.length;
    api.initial = named({.team: storageTeam});
    await tester.tap(item('Storage'));
    await tester.pumpAndSettle();
    expect('${browser.value.uri}', '/incidents?team=key%3Astorage');
    expect(api.queries, hasLength(reads + 1));
    expect(dialog, findsNothing);
    expect(hasFocus(menuOf('Team', 'Storage')), isTrue);

    // The same choice only closes the menu. An absent one stays, once.
    more = false;
    for (final text in ['', 'N']) {
      await tester.tap(menuOf('Team', 'Storage'));
      await tester.pumpAndSettle();
      await tester.enterText(typing, text);
      if (text.isNotEmpty) timers.fireLatest();
      await tester.pumpAndSettle();
      expect(offered(tester).where((name) => name == 'Storage'), hasLength(1));
      if (text.isNotEmpty) {
        expect(offered(tester).skip(3), [
          'Storage',
          'Network, key net',
          'no team, key nt',
        ]);
      }
      expect(
        tester.getSemantics(item('Storage')),
        isSemantics(isChecked: true),
      );
      await tester.tap(item('Storage'));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
    }
    expect(api.queries, hasLength(reads + 1));

    // Fixed choices and names that read alike stay apart.
    const offers = {
      'Owner': {alexId: 'alex@example.test'},
      'Rule': {'disk': 'disk'},
      'Source': {alexId: alexId},
      'Team': {'nt': 'no team'},
    };
    for (final (name, index, shown, address) in [
      ('Owner', 1, 'Acknowledged by me', 'owner=me'),
      ('Rule', 1, 'disk', 'rule=disk'),
      ('Source', 1, 'ID $alexId', 'source=$alexId'),
      ('Team', 3, 'no team, key nt', 'team=key%3Ant'),
    ]) {
      final kind = ConsoleChoiceKind.values.byName(name.toLowerCase());
      api
        ..initial = named({kind: offers[name]!})
        ..names = (kind, _) async => nameResult(kind, offers[name]!);
      final browser = await open(tester, '/incidents', width: 390);
      await tester.tap(choice('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(menuOf(name));
      await tester.pumpAndSettle();
      expect(hasFocus(find.byType(MenuItemButton).first), isTrue);
      await tester.tap(find.byType(MenuItemButton).at(index));
      await tester.pumpAndSettle();
      expect('${browser.value.uri}', '/incidents?$address');
      expect(hasFocus(menuOf(name, shown)), isTrue, reason: name);
      expect(
        find.bySemanticsLabel('Filters, 1 set, $shown'),
        findsOneWidget,
      );
    }
    expect(find.textContaining('Filters, 1 set'), findsOneWidget);
    expect(find.text('no team nt'), findsOneWidget);
    semantics.dispose();
  });

  final wideNames = {
    ConsoleChoiceKind.team: {'support-51': 'Support of the northern region'},
    ConsoleChoiceKind.owner: {alexId: 'alexandra.long-name@example.test'},
    ConsoleChoiceKind.rule: {'disk-pressure-high': 'disk-pressure-high'},
    ConsoleChoiceKind.source: {alexId: 'monitor-east-production-cluster'},
  };
  const everyName =
      'team=key%3Asupport-51&owner=$alexId&rule=disk-pressure-high&source=$alexId';
  for (final (width, scale, lines) in [
    (1440.0, 1.0, 1),
    (1400.0, 1.0, 1),
    (1217.0, 1.0, 2),
    (901.0, 1.0, 2),
    (760.0, 1.0, 2),
    (680.0, 1.0, 2),
    (390.0, 1.0, 0),
    (320.0, 1.0, 0),
    (1440.0, 2.0, 2),
    (1217.0, 2.0, 0),
    (390.0, 2.0, 0),
    (320.0, 2.0, 0),
  ]) {
    testWidgets('NF16 Read and operate a menu at $width px and scale $scale', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      api
        ..initial = named(wideNames)
        ..names = (kind, _) async => nameResult(kind, {
          ...wideNames[kind]!,
          for (var n = 10; n < 59; n++) 'team-$n': 'Team $n',
        }, more: true);
      for (final (dark, height) in [(false, 900.0), (true, 420.0)]) {
        await open(
          tester,
          '/incidents?$everyName',
          width: width,
          height: height,
          scale: scale,
          dark: dark,
        );
        final page = Offset.zero & tester.view.physicalSize;
        if (lines == 0) {
          await tester.tap(find.textContaining('Filters, 4 set'));
          await tester.pumpAndSettle();
        }
        final status = tester.getRect(menuOf('Status'));
        final buttons = ['Team', 'Owner', 'Rule', 'Source'].map(menuOf);
        final widths = <double>[];
        for (final button in buttons) {
          final place = tester.getRect(button);
          expect(place.left, greaterThanOrEqualTo(0));
          expect(place.right, lessThanOrEqualTo(width));
          widths.add(place.width);
          if (lines == 1) expect(place.top, status.top);
          if (lines == 2) expect(place.top, greaterThan(status.bottom));
          if (lines > 0) {
            expect(place.height, status.height);
            expect(place.width, lessThanOrEqualTo(320 * scale));
          }
        }
        final names = tester.renderObjectList<RenderParagraph>(
          find.descendant(of: menuOf('Team'), matching: find.byType(RichText)),
        );
        expect(
          names.any((name) => name.didExceedMaxLines),
          lines > 0,
        );

        for (final name
            in height == 900 ? ['Team'] : ['Team', 'Owner', 'Rule', 'Source']) {
          await tester.ensureVisible(menuOf(name));
          await tester.pumpAndSettle();
          await tester.tap(menuOf(name));
          await tester.pumpAndSettle();
          expect(
            tester.getSemantics(menuOf(name)),
            isSemantics(isExpanded: true),
          );
          final box = tester.getRect(dialog);
          expect(page.expandToInclude(box), page, reason: name);
          expect(spokenStatus(tester), startsWith('First 50 shown.'));
          expect(
            hasFocus(lines == 0 ? find.byType(MenuItemButton) : typing),
            isTrue,
          );
          final field = tester.getRect(typing);
          // The last name and the note are in reach of the keys.
          if (lines == 0) await press(tester, LogicalKeyboardKey.home);
          if (lines > 0) await press(tester, LogicalKeyboardKey.arrowDown);
          await press(tester, LogicalKeyboardKey.end);
          // Around the drawn part lies the room for a finger.
          final last = tester.getRect(
            find.descendant(
              of: item('Team 58'),
              matching: find.byType(InkWell),
            ),
          );
          expect(hasFocus(item('Team 58')), isTrue);
          expect(last.top, greaterThanOrEqualTo(field.bottom));
          expect(last.bottom, lessThanOrEqualTo(box.bottom));
          expect(tester.getRect(typing), field);
          await press(tester, LogicalKeyboardKey.escape);
          expect(dialog, findsNothing);
          expect(hasFocus(menuOf(name)), isTrue);
        }
        expect(tester.takeException(), isNull);
      }
      semantics.dispose();
    });
  }

  testWidgets('NF16 A menu takes the side and the height it needs', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    api.initial = named({});
    final heights = <bool, Set<double>>{true: {}, false: {}};
    for (var height = 700.0; height < 900; height += 5) {
      final answer = Completer<ConsoleNameResult>();
      api.names = (_, _) => answer.future;
      await open(tester, '/incidents', width: 390, height: height);
      await tester.tap(choice('Filters'));
      await tester.pumpAndSettle();
      final button = tester.getRect(menuOf('Source'));
      await tester.tap(menuOf('Source'));
      await tester.pump();
      // No frame may show a field with the focus: a phone opens its keyboard.
      expect(hasFocus(typing), isFalse);
      await tester.pumpAndSettle();
      answer.complete(nameResult(.source, {alexId: 'monitor-east'}));
      await tester.pumpAndSettle();
      expect(hasFocus(item('Any source')), isTrue);
      final box = tester.getRect(dialog);
      final above = box.bottom < button.top;
      heights[above]!.add(box.height);
      if (!above) expect(box.top, greaterThan(button.bottom));
      // The ring is outside the 8 px, as on the other menus.
      if (!above) expect(box.bottom + 4, lessThanOrEqualTo(height - 8));
    }
    // No side leaves an empty strip under the same content.
    expect(heights[false], hasLength(1));
    for (final height in heights[true]!) {
      expect(height - heights[false]!.single, inInclusiveRange(0, 10));
    }
    semantics.dispose();
  });

  testWidgets('NF16 A low menu keeps the choice and a long message in reach', (
    tester,
  ) async {
    var answer = Completer<ConsoleNameResult>();
    final rules = {for (var n = 10; n < 60; n++) 'rule-$n': 'rule-$n'};
    api
      ..initial = named({
        .rule: {'rule-55': 'rule-55'},
      })
      ..names = (_, _) => answer.future;
    Future<void> show(double width, double height, double scale) async {
      const address = '/incidents?rule=rule-55';
      await open(tester, address, width: width, height: height, scale: scale);
      await tester.ensureVisible(choice('Filters, 1 set'));
      await tester.pumpAndSettle();
      await tester.tap(choice('Filters, 1 set'));
      await tester.pumpAndSettle();
      final button = menuOf('Rule', 'rule-55');
      await Scrollable.ensureVisible(tester.element(button), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    void inView(Finder finder) {
      final shown = tester.getRect(finder);
      expect(shown.top, greaterThan(tester.getRect(typing).bottom));
      expect(shown.top, lessThan(tester.getRect(dialog).bottom - 20));
    }

    // Everything below the field scrolls here, not only the names.
    for (final (width, height, scale) in [
      (390.0, 420.0, 1.0),
      (320.0, 320.0, 2.0),
    ]) {
      answer = Completer();
      await show(width, height, scale);
      answer.complete(nameResult(.rule, rules));
      await tester.pumpAndSettle();
      expect(hasFocus(item('rule-55')), isTrue);
      inView(item('rule-55'));
    }

    await show(320, 420, 2);
    await tester.enterText(typing, 'x' * 255);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(item('Any rule'));
    await tester.pumpAndSettle();
    inView(item('Any rule'));
  });

  testWidgets('NF16 A chosen name keeps its focus among the names', (
    tester,
  ) async {
    FocusManager.instance.highlightStrategy = .alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = .automatic);
    final answer = Completer<ConsoleNameResult>();
    final names = nameResult(.source, {alexId: 'monitor-east'});
    api
      ..initial = named({
        .source: {alexId: 'monitor-east'},
      })
      ..names = (_, _) => answer.future;
    await open(tester, '/incidents?source=$alexId', width: 390);
    await tester.tap(choice('Filters, 1 set'));
    await tester.pumpAndSettle();
    await tester.tap(menuOf('Source', 'monitor-east'));
    await tester.pumpAndSettle();
    final chosen = item('monitor-east');
    final before = tester.element(chosen);
    answer.complete(names);
    await tester.pumpAndSettle();
    // Firefox and WebKit drop the focus of an element that moves.
    expect(tester.element(chosen), isNot(before));
    expect(hasFocus(chosen), isTrue);
    final shape = tester
        .widget<Material>(
          find.descendant(of: chosen, matching: find.byType(Material)),
        )
        .shape;
    expect((shape! as OutlinedBorder).side.width, 2, reason: 'its ring shows');

    // Also when the answer comes before the menu has its first focus.
    await press(tester, LogicalKeyboardKey.escape);
    await press(tester, LogicalKeyboardKey.enter);
    expect(hasFocus(chosen), isTrue);
  });

  testWidgets('NF16 Read and operate every state', (tester) async {
    final semantics = tester.ensureSemantics();
    api
      ..initial = named({})
      ..names = (kind, _) async => nameResult(kind, teams);
    final browser = await open(tester, '/incidents');
    final option = find.byType(MenuItemButton);
    Focus.of(tester.element(find.text('Any team'))).requestFocus();
    await tester.pumpAndSettle();
    for (final key in [
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.arrowDown,
    ]) {
      await press(tester, key);
      expect(hasFocus(typing), isTrue);
      await press(tester, LogicalKeyboardKey.escape);
      expect(hasFocus(menuOf('Team')), isTrue);
    }
    await press(tester, LogicalKeyboardKey.enter);
    expect(
      tester.getSemantics(dialog),
      isSemantics(label: 'Team', namesRoute: true, scopesRoute: true),
    );
    final field = tester.getSemantics(
      find.bySemanticsLabel('Find a team'),
    );
    expect(
      field.getSemanticsData().hint,
      'Any team includes incidents without a team.',
    );
    for (final (key, index) in [
      (LogicalKeyboardKey.arrowDown, 0),
      (LogicalKeyboardKey.end, 6),
      (LogicalKeyboardKey.arrowDown, 6),
      (LogicalKeyboardKey.arrowUp, 5),
      (LogicalKeyboardKey.home, 0),
      (LogicalKeyboardKey.arrowUp, null),
      (LogicalKeyboardKey.tab, 0),
    ]) {
      await press(tester, key);
      expect(hasFocus(index == null ? typing : option.at(index)), isTrue);
    }
    await shiftTab(tester);
    expect(hasFocus(typing), isTrue);
    await shiftTab(tester);
    expect(dialog, findsNothing);
    expect(hasFocus(menuOf('Team')), isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.tab);
    await press(tester, LogicalKeyboardKey.tab);
    expect(dialog, findsNothing);
    expect(hasFocus(menuOf('Owner')), isTrue);

    // Enter goes to the first match, and only a second Enter chooses it.
    await shiftTab(tester);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.enterText(typing, 'zz');
    timers.fireLatest();
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(hasFocus(typing), isTrue);
    await tester.enterText(typing, 'S');
    timers.fireLatest();
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(hasFocus(item('Storage')), isTrue);
    expect('${browser.value.uri}', '/incidents');
    api.initial = named({.team: storageTeam});
    await press(tester, LogicalKeyboardKey.enter);
    expect('${browser.value.uri}', '/incidents?team=key%3Astorage');

    // The fold closes the menu and hands its focus over.
    await press(tester, LogicalKeyboardKey.enter);
    tester.view.physicalSize = const Size(679, 900);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    final filters = find.widgetWithText(OutlinedButton, 'Filters, 1 set');
    expect(hasFocus(filters), isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.tap(menuOf('Team'));
    await tester.pumpAndSettle();
    expect(hasFocus(item('Storage')), isTrue);
    await press(tester, LogicalKeyboardKey.escape);
    await press(tester, LogicalKeyboardKey.escape);
    expect(hasFocus(filters), isTrue);
    semantics.dispose();
  });

  testWidgets('NF18 Slow, empty or failed lookup', (tester) async {
    final semantics = tester.ensureSemantics();
    final first = Completer<ConsoleIncidentSnapshot>();
    api.nextSnapshot = () => first.future;
    const gone =
        '/incidents?team=key%3Ahidden&owner=$alexId&rule=x&source=$alexId';
    await open(tester, gone);
    for (final (name, chosen) in [
      ('Team', 'Chosen team'),
      ('Owner', 'Chosen person'),
      ('Rule', 'Chosen rule'),
      ('Source', 'Chosen source'),
    ]) {
      expect(menuOf(name, chosen), findsOneWidget);
    }
    first.complete(named({}));
    api.nextSnapshot = null;
    await tester.pumpAndSettle();
    expect(find.textContaining('hidden'), findsNothing);

    for (final (kind, name, absent, none) in [
      (ConsoleChoiceKind.team, 'Team', 'Team not available', 'team'),
      (ConsoleChoiceKind.owner, 'Owner', 'Person not available', 'person'),
      (ConsoleChoiceKind.rule, 'Rule', 'Rule not available', 'rule'),
      (ConsoleChoiceKind.source, 'Source', 'Source not available', 'source'),
    ]) {
      final answer = Completer<ConsoleNameResult>();
      api.names = (_, _) => answer.future;
      await tester.tap(menuOf(name, absent));
      await tester.pumpAndSettle();
      expect(spokenStatus(tester), 'Loading names');
      expect(tester.getSemantics(item(absent)), isSemantics(isChecked: true));
      answer.complete(nameResult(kind, {}));
      await tester.pumpAndSettle();
      expect(spokenStatus(tester), 'There is no $none to choose yet.');
      await tester.enterText(typing, 'zz');
      await tester.pumpAndSettle();
      timers.fireLatest();
      await tester.pumpAndSettle();
      expect(spokenStatus(tester), 'Nothing starts with "zz".');
      expect(find.text('Nothing starts with "zz".'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
    }

    // A failure waits for the reader, who reaches the button by Tab.
    for (final (failure, says) in [
      (
        IncidentConsoleException(code: 'console_read_busy'),
        'The server is busy. The names did not load.',
      ),
      (TimeoutException('slow'), 'The names did not load.'),
    ]) {
      api.names = (_, _) async => throw failure;
      await tester.tap(menuOf('Team'));
      await tester.pumpAndSettle();
      expect(spokenStatus(tester), says);
      expect(find.byType(MenuItemButton), findsNWidgets(4));
      final again = choice('Try again');
      for (final (shift, target) in [
        (false, again),
        (false, item('Team not available')),
        (true, again),
        (true, typing),
        (false, again),
      ]) {
        shift
            ? await shiftTab(tester)
            : await press(tester, LogicalKeyboardKey.tab);
        expect(hasFocus(target), isTrue);
      }
      api.names = (kind, _) async => nameResult(kind, teams);
      await press(tester, LogicalKeyboardKey.enter);
      expect(hasFocus(typing), isTrue);
      expect(item('Network\u00a0\u00a0net'), findsOneWidget);
      // The button is gone, so Tab goes on to the choice.
      await press(tester, LogicalKeyboardKey.tab);
      expect(hasFocus(item('Team not available')), isTrue);
      await press(tester, LogicalKeyboardKey.escape);
    }
    await tester.tap(menuOf('Team'));
    await tester.pumpAndSettle();
    await tester.enterText(typing, 'a' * 255);
    await tester.pumpAndSettle();
    const long = 'Use at most 254 characters. This text has 255.';
    expect(find.text(long), findsOneWidget);
    expect(spokenStatus(tester), long);
    semantics.dispose();
  });

  testWidgets('NF20 Read through a change', (tester) async {
    final semantics = tester.ensureSemantics();
    ConsoleIncidentSnapshot shown(
      List<String> ids,
      String team, {
      Map<String, int>? groups,
    }) => window(
      [
        for (final id in ids) incident(id),
        for (final id in ['1038', '1036'])
          incident(id, status: 'resolved', firing: 0),
      ],
      open: 4,
      ended: 2,
      matchedOpen: ids.length,
      matchedEnded: 2,
      groupCounts: groups ?? {for (final id in ids) id: ids.length},
      names: nameResult(.team, {'storage': team}).items,
    );
    api
      ..initial = shown(['1039', '1037'], 'Storage')
      ..names = (kind, _) async => nameResult(kind, teams);
    const path = '/incidents?group=team&team=key%3Astorage&owner=free';
    final browser = await open(tester, path);
    api.details.add(() async => members([member('10')]));
    await tester.tap(row('1039'));
    await tester.pumpAndSettle();
    await tester.tap(menuOf('Team', 'Storage'));
    await tester.pumpAndSettle();
    final before = offered(tester);

    // Somebody acknowledges 1039 and renames the team. The menu stays.
    api.initial = shown(['1037'], 'Disks');
    api.streams.last.add(FeedWakeUp());
    await tester.pump();
    timers.fireLatest();
    await tester.pumpAndSettle();
    expect(menuOf('Team', 'Disks, key storage'), findsOneWidget);
    expect(offered(tester), before);
    expect(hasFocus(typing), isTrue);
    expect(api.lookups, hasLength(1));
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Alert on node'), findsOneWidget);
    expect(
      status('Filtered: 1 of 4 open, 2 of 2 resolved or closed'),
      findsOneWidget,
    );
    expect('${browser.value.uri}', path);
    semantics.dispose();
  });

  testWidgets('IQ13 a short window scrolls to the list', (tester) async {
    api.initial = everything();
    await open(tester, '/incidents', width: 390, height: 300, scale: 2);
    await tester.ensureVisible(choice('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(choice('Filters'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(choice('Most severe first').last);
    await tester.pumpAndSettle();
    await tester.tap(choice('Most severe first').last);
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.end);
    final last = tester.getRect(item('Last change first'));
    expect(last.top, greaterThanOrEqualTo(0));
    expect(last.bottom, lessThanOrEqualTo(300));
    await press(tester, LogicalKeyboardKey.escape);
    await tester.scrollUntilVisible(
      row('1'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('IQ16 A row leaves and another arrives', (tester) async {
    final semantics = tester.ensureSemantics();
    controller.show(choices(status: .open, severity: .warning));
    ConsoleIncidentView at(String id, String severity) =>
        incident(id).copyWith(currentSeverity: severity);
    ConsoleIncidentSnapshot matching(
      List<ConsoleIncidentView> rows, {
      int open = 6,
    }) => window(
      rows,
      open: open,
      ended: 2,
      matchedOpen: rows.length,
      matchedEnded: 0,
      hiddenOpen: 3,
    );
    Future<void> next(
      ConsoleIncidentSnapshot snapshot, [
      List<ConsoleIncidentView> updates = const [],
    ]) async {
      api.pages.add(() async => changes(snapshot, updates: updates));
      await controller.pull();
      await tester.pump();
    }

    Finder says(String text) => find.descendant(
      of: find.byType(ConsoleStatusLine),
      matching: find.text(text),
    );
    api.details.add(() async => members([member('10')]));
    final [one, two, three, four] = [
      at('1', 'critical'),
      at('2', 'error'),
      at('3', 'error'),
      at('4', 'warning'),
    ];
    await show(tester, matching([one, two, three, four]));
    await expand(tester, '1');

    // The expansion freezes and the collapsed row waits to leave.
    await next(matching([three, four]), [at('2', 'info')]);
    expect(says('1 incident would leave the list.'), findsOneWidget);
    expect(find.text('Open 2'), findsOneWidget);
    expect(find.byType(IncidentRow), findsNWidgets(4));
    expect(
      find.descendant(of: row('2'), matching: find.text('Info')),
      findsOneWidget,
    );
    expect(controller.currentRow('2'), isNull);
    expect(find.textContaining("rule's threshold"), findsNothing);
    const frozen =
        'This incident is no longer in this list. '
        'Its details stay as they were at ';
    expect(find.textContaining(frozen), findsOneWidget);
    expect(
      find.descendant(of: row('1'), matching: find.text('Critical')),
      findsWidgets,
    );

    // All three kinds have their own count, in the list and in speech.
    const mixed =
        '1 new incident, highest critical. 1 other would move. '
        '1 would leave the list.';
    now = now.add(const Duration(seconds: 11));
    await next(matching([at('5', 'critical'), at('4', 'error'), three]));
    expect(says(mixed), findsOneWidget);
    expect(announced(mixed), findsOneWidget);
    await tester.tap(find.text('Show changes'));
    await tester.pumpAndSettle();
    expect(row('2'), findsNothing);
    expect(row('5'), findsOneWidget);
    expect(row('1'), findsOneWidget);
    expect(says('Filtered: 3 of 6 open'), findsOneWidget);

    // Without a match the expansion stays until the reader collapses it.
    await next(matching([], open: 3));
    await tester.tap(find.text('Show changes'));
    await tester.pumpAndSettle();
    expect(find.text('Open 0'), findsOneWidget);
    expect(find.textContaining(frozen), findsOneWidget);
    expect(find.text('No incident matches the filters'), findsNothing);
    expect(says('Filtered: 0 of 3 open'), findsOneWidget);
    await next(matching([one]));
    expect(find.textContaining(frozen), findsNothing);
    await next(matching([], open: 3));
    now = now.add(const Duration(seconds: 11));
    await tester.tap(row('1'));
    await tester.pumpAndSettle();
    expect(find.text('No incident matches the filters'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('SG16 Reasons and changing matches', (tester) async {
    final semantics = tester.ensureSemantics();
    const current = 'Found in a current alert';
    const past = 'Found in a past alert';
    ConsoleIncidentSnapshot found(
      List<String> ids,
      Map<String, bool> reasons, {
      int more = 0,
    }) => window(
      [for (final id in ids) incident(id, members: 70)],
      open: 9,
      ended: 2,
      matchedOpen: ids.length + more,
      matchedEnded: 0,
      reasons: reasons,
      hiddenOpen: 3,
    );
    Future<void> next(ConsoleIncidentSnapshot snapshot) async {
      api.initial = snapshot;
      api.streams.last.add(FeedWakeUp());
      await tester.pump();
      timers.fireLatest();
      await tester.pumpAndSettle();
    }

    Finder says(String text) => find.descendant(
      of: find.byType(ConsoleStatusLine),
      matching: find.textContaining(text, findRichText: true),
    );
    void expectReason(String id, String? reason) {
      final label = tester.getSemantics(row(id)).label;
      for (final text in [current, past]) {
        expect(
          find.descendant(of: row(id), matching: find.text(text)),
          text == reason ? findsOneWidget : findsNothing,
        );
        expect(label.endsWith('. $text.'), text == reason, reason: id);
      }
    }

    // The reason shows without the alert, which is not in the first page.
    api.initial = found(['1', '2', '3'], {'1': true, '2': false});
    api.details.add(
      () async => members([member('10')], total: 70, next: '10'),
    );
    await open(tester, '/incidents?q=disk');
    expectReason('1', current);
    expectReason('2', past);
    expectReason('3', null);
    final rule = find.descendant(
      of: row('1'),
      matching: find.text('service-down'),
    );
    expect(
      tester.getTopLeft(find.text(current)),
      within(
        distance: 1,
        from: tester.getBottomLeft(rule),
      ),
    );
    expect(says('Filtered: 3 of 9 open'), findsOneWidget);
    expect(find.textContaining("rule's threshold"), findsNothing);
    await expand(tester, '1');
    expectReason('1', current);
    expect(find.text('Alert on node'), findsOneWidget);

    // Another reason at the same version shows at once and moves nothing.
    final place = tester.getTopLeft(row('1'));
    await next(found(['1', '2', '3'], {'1': false, '3': true}));
    expectReason('1', past);
    expectReason('2', null);
    expectReason('3', current);
    expect(find.text('Show changes'), findsNothing);
    expect(tester.getTopLeft(row('1')), place);

    // Only an open expansion keeps its reason. A row that waits to leave has
    // none any more.
    await next(found(['4'], {'4': true}));
    expectReason('1', past);
    expectReason('3', null);
    expect(row('4'), findsNothing);
    expect(says('1 new incident'), findsOneWidget);

    // What is typed stands beside Show changes, which still works.
    await tester.enterText(
      find.descendant(
        of: field('Search incidents'),
        matching: find.byType(TextField),
      ),
      'disks',
    );
    await tester.pumpAndSettle();
    expect(says('Search is not applied yet.'), findsOneWidget);
    expect(says('1 new incident'), findsOneWidget);
    await tester.tap(find.text('Show changes'));
    await tester.pumpAndSettle();
    expect(row('3'), findsNothing);
    expectReason('4', current);
    expectReason('1', past);
    expect(find.text('disks'), findsOneWidget);
    expect(says('Search is not applied yet.'), findsOneWidget);

    // It comes back with the reason of now, and then leaves for good.
    await next(found(['1'], {}));
    expectReason('1', null);
    await next(found([], {}));
    await tester.tap(find.text('Show changes'));
    await tester.pumpAndSettle();
    expect(find.text('Open 0'), findsOneWidget);
    expect(find.textContaining('no longer in this list'), findsOneWidget);
    await tester.tap(row('1'));
    await tester.pumpAndSettle();
    expect(find.text('No incident matches the filters'), findsOneWidget);
    expect(
      find.text(
        'Without them the list has 9 open and 2 resolved or closed incidents.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining("rule's threshold"), findsNothing);
    semantics.dispose();
  });

  /// An incident with all that a group can depend on.
  ConsoleIncidentView placed(
    String id,
    String? severity, {
    String? team,
    String? name,
    String? owner,
    bool removed = false,
    String rule = 'disk-pressure',
    String status = 'open',
  }) => incident(id, rule: rule, status: status).copyWith(
    currentSeverity: severity,
    teamKey: team,
    teamName: name ?? {'storage': 'Storage', 'net': 'Network'}[team],
    owner: owner,
    ownerRemoved: removed,
  );
  const alex = 'alex@example.test';
  final storage42 = placed('1042', 'critical', team: 'storage', owner: alex);
  final network41 = placed('1041', 'error', team: 'net', rule: 'packet-loss');
  final storage40 = placed('1040', 'warning', team: 'storage', owner: alex);
  final nobody39 = placed('1039', 'info', rule: 'heartbeat');
  final ended38 = placed(
    '1038',
    null,
    team: 'storage',
    owner: alex,
    status: 'resolved',
  );

  /// The answer for [rows] in the order of the server. [sizes] has the groups
  /// with more matches than rows.
  ConsoleIncidentSnapshot grouped(
    ConsoleIncidentGroup by,
    List<ConsoleIncidentView> rows, {
    Map<String?, int> sizes = const {},
    int more = 0,
    int moreEnded = 0,
    Map<String, bool> reasons = const {},
  }) {
    String? key(ConsoleIncidentView row) => switch (by) {
      .team => row.teamKey,
      .rule => row.ruleId,
      .owner => row.owner,
    };
    final open = rows.where((row) => row.status == 'open');
    return window(
      rows,
      open: open.length + more,
      ended: rows.length - open.length + moreEnded,
      matchedOpen: open.length + more,
      matchedEnded: rows.length - open.length + moreEnded,
      reasons: reasons,
      groupCounts: {
        for (final row in open)
          row.id:
              sizes[key(row)] ??
              open.where((other) => key(other) == key(row)).length,
      },
    );
  }

  /// What speech calls each heading, and the number of each row, from the top.
  List<String> outline(WidgetTester tester) => [
    for (final widget in tester.widgetList(
      find.byWidgetPredicate(
        (widget) =>
            widget is IncidentRow ||
            widget is Semantics &&
                widget.properties.headingLevel == 3 &&
                widget.properties.label != null,
      ),
    ))
      widget is IncidentRow
          ? widget.row.id
          : (widget as Semantics).properties.label!,
  ];

  /// The words of the heading that speech calls [label].
  String drawn(WidgetTester tester, String label) => tester
      .widget<Text>(
        find.descendant(
          of: find.byWidgetPredicate(
            (widget) => widget is Semantics && widget.properties.label == label,
          ),
          matching: find.byType(Text),
        ),
      )
      .textSpan!
      .toPlainText();
  String rowSpeech(WidgetTester tester, String id) => tester
      .widget<Semantics>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.key == ValueKey('incident-$id'),
        ),
      )
      .properties
      .label!;
  Finder says(String text) => find.descendant(
    of: find.byType(ConsoleStatusLine),
    matching: find.textContaining(text, findRichText: true),
  );
  Future<void> next(
    WidgetTester tester,
    ConsoleIncidentSnapshot snapshot, [
    List<ConsoleIncidentView> updates = const [],
  ]) async {
    api.pages.add(() async => changes(snapshot, updates: updates));
    await controller.pull();
    await tester.pump();
  }

  Future<void> showChanges(WidgetTester tester) async {
    await tester.tap(find.text('Show changes'));
    await tester.pumpAndSettle();
  }

  testWidgets('SG5 One assignment per incident', (tester) async {
    controller.show(choices(group: .team));
    await show(
      tester,
      grouped(.team, [storage42, network41, storage40, nobody39, ended38]),
    );
    expect(outline(tester), [
      'Team Storage, 2 open',
      '1042',
      '1040',
      'Team Network, 1 open',
      '1041',
      'No team, 1 open',
      '1039',
      '1038',
    ]);
    expect(find.text('most severe first within each group'), findsOneWidget);
    // Ended rows stay flat, whatever they share with an open group.
    expect(rowSpeech(tester, '1038'), startsWith('Incident 1038, '));
    expect(find.text('Show changes'), findsNothing);

    // Rows of a removed rule and of a removed person are groups like others.
    for (final (by, labels) in <(ConsoleIncidentGroup, List<String>)>[
      (
        .rule,
        [
          'Rule disk-pressure, 2 open',
          '1042',
          '1040',
          'Rule packet-loss, 1 open',
          '1041',
          'Rule heartbeat, 1 open',
          '1039',
          '1038',
        ],
      ),
      (
        .owner,
        [
          'Owner $alex, Person removed, 2 open',
          '1042',
          '1040',
          'Not acknowledged, 2 open',
          '1041',
          '1039',
          '1038',
        ],
      ),
    ]) {
      api.initial = grouped(by, [
        storage42.copyWith(ruleState: 'removed', ownerRemoved: true),
        network41,
        storage40.copyWith(ownerRemoved: true),
        nobody39,
        ended38.copyWith(ownerRemoved: true),
      ]);
      controller.show(choices(group: by));
      await tester.pumpAndSettle();
      expect(outline(tester), labels);
    }
    expect(
      drawn(tester, 'Owner $alex, Person removed, 2 open'),
      '$alex\u00a0\u00a0Person\u00a0removed\u00a0\u00a02',
    );
  });

  testWidgets('SG16-G Names and counts', (tester) async {
    controller.show(choices(sort: .changed, group: .team));
    await show(
      tester,
      grouped(.team, [
        storage42,
        placed('1041', 'error', team: 'net', name: 'Storage'),
        placed('1040', 'warning', team: 'real', name: 'No team'),
        nobody39,
      ]),
      width: 390,
      height: 2000,
    );
    const labels = [
      'Team Storage, key storage, 1 open',
      '1042',
      'Team Storage, key net, 1 open',
      '1041',
      'Team No team, key real, 1 open',
      '1040',
      'No team, 1 open',
      '1039',
    ];
    expect(outline(tester), labels);
    expect(drawn(tester, labels[2]), 'Storage\u00a0\u00a0net\u00a0\u00a01');
    expect(drawn(tester, labels[6]), 'No team\u00a0\u00a01');
    expect(find.text('last change first within each group'), findsOneWidget);
    for (final (id, start) in [
      ('1042', 'Group team Storage, key storage. Incident 1042, Open.'),
      ('1041', 'Group team Storage, key net. Incident 1041, Open.'),
      ('1040', 'Group team No team, key real. Incident 1040, Open.'),
      ('1039', 'Group team No team. Incident 1039, Open.'),
    ]) {
      expect(rowSpeech(tester, id), startsWith(start));
    }

    // The keys that move between rows skip the headings.
    await tester.tap(row('1042'));
    await tester.pumpAndSettle();
    await tester.tap(row('1042'));
    await tester.pumpAndSettle();
    for (final (key, id) in [
      (LogicalKeyboardKey.arrowDown, '1041'),
      (LogicalKeyboardKey.end, '1039'),
      (LogicalKeyboardKey.arrowUp, '1040'),
      (LogicalKeyboardKey.home, '1042'),
    ]) {
      await press(tester, key);
      expect(focusedIncident(), id);
    }

    // A new name shows at once and moves nothing. The key goes with the twin.
    await next(
      tester,
      grouped(.team, [
        storage42,
        placed('1041', 'error', team: 'net', name: 'Operations ' * 11),
        placed('1040', 'warning', team: 'real', name: 'No team'),
        nobody39,
      ]),
    );
    expect(find.text('Show changes'), findsNothing);
    expect(outline(tester).first, 'Team Storage, 1 open');
    final long = find.textContaining('Operations Operations');
    expect(tester.getSize(long).height, greaterThan(60));
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(of: long, matching: find.byType(RichText)),
          )
          .didExceedMaxLines,
      isFalse,
    );
    expect(tester.takeException(), isNull);

    // Without open rows there is no group.
    api.initial = grouped(.team, [ended38]);
    controller.show(choices(sort: .newest, group: .team));
    await tester.pumpAndSettle();
    expect(outline(tester), ['1038']);
    expect(find.text('newest first within each group'), findsOneWidget);
    // An answer that lacks a count shows none.
    await next(
      tester,
      grouped(.team, [storage42, storage40]).copyWith(groupCounts: {}),
    );
    await tester.pumpAndSettle();
    expect(outline(tester), ['Team Storage', '1042', '1040']);
  });

  testWidgets('SG16-L Partial and absent groups', (tester) async {
    List<ConsoleIncidentView> many(int count, String team, {int from = 3000}) =>
        [
          for (var n = 0; n < count; n++)
            placed('${from + n}', 'error', team: team),
        ];
    const lacking = ' At least one group is missing.';
    final storage = many(498, 'storage');
    final [n98, n99, n00] = many(3, 'net', from: 3498);
    ConsoleIncidentSnapshot limited(
      List<ConsoleIncidentView> last,
      int network, {
      int moreEnded = 12,
    }) => grouped(
      .team,
      [...storage, ...last],
      sizes: {'net': network},
      more: 3,
      moreEnded: moreEnded,
    );
    Iterable<String> headings() =>
        outline(tester).where((line) => line.startsWith(RegExp('Team|No')));
    Future<void> expectEnds(String above, String below) async {
      expect(status(above), findsOneWidget);
      expect(find.text(below), findsOneWidget);
    }

    const top =
        '500 of 515 incidents shown. '
        '3 open and 12 resolved and closed incidents are missing.';
    const end = '3 open and 12 resolved and closed incidents are not shown.';
    controller.show(choices(group: .team));
    // Tall enough to build every row.
    await show(tester, limited([n98, n99], 4), height: 60000);
    expect(headings(), [
      'Team Storage, 498 open',
      'Team Network, 2 of 4 shown',
    ]);
    await expectEnds('$top$lacking', '$end$lacking');

    // Another incident takes the last place while the reader reads.
    await expand(tester, '3000');
    await next(tester, limited([n98, n00], 4));
    expect(says('1 new incident'), findsOneWidget);
    expect(find.text('$end$lacking'), findsOneWidget);
    expect(headings(), ['Team Storage, 498 open', 'Team Network']);
    await showChanges(tester);
    expect(headings(), [
      'Team Storage, 498 open',
      'Team Network, 2 of 4 shown',
    ]);

    // With all five in one group none is missing.
    await next(tester, limited([n98, n00], 5));
    expect(headings(), [
      'Team Storage, 498 open',
      'Team Network, 2 of 5 shown',
    ]);
    await expectEnds(top, end);

    // One team can fill the window alone, and ended ones prove nothing.
    api.initial = grouped(
      .team,
      many(500, 'storage'),
      sizes: {'storage': 501},
      more: 1,
    );
    controller.show(choices(status: .open, group: .team));
    await tester.pumpAndSettle();
    expect(headings(), ['Team Storage, 500 of 501 shown']);
    expect(find.textContaining('group is missing'), findsNothing);
    api.initial = grouped(.team, [storage42], moreEnded: 12);
    controller.show(choices(group: .team));
    await tester.pumpAndSettle();
    expect(says('are missing.'), findsOneWidget);
    expect(find.textContaining('group is missing'), findsNothing);
    // Without every count the list does not guess.
    final unknown = grouped(.team, [storage42, network41], more: 1);
    api.initial = unknown.copyWith(groupCounts: {'1042': 1});
    controller.show(choices(status: .open, group: .team));
    await tester.pumpAndSettle();
    expect(headings(), ['Team Storage, 1 open', 'Team Network']);
    expect(find.textContaining('group is missing'), findsNothing);
  });

  testWidgets('SG17 Groups change while reading', (tester) async {
    final semantics = tester.ensureSemantics();
    const past = {'1042': false, '1041': true};
    controller.show(choices(status: .open, group: .team));
    await show(
      tester,
      grouped(.team, [storage42, network41, storage40], reasons: past),
      height: 2000,
    );
    api.details.add(() async => members([member('10')]));
    await expand(tester, '1042');
    expect(rowSpeech(tester, '1042'), endsWith(' Found in a past alert.'));

    // One leaves and one arrives. Both groups lose their count where the rows
    // are not the current ones, and the leaving row loses its reason.
    await next(tester, grouped(.team, [storage42, storage40, nobody39]));
    expect(
      says('1 new incident, highest info. 1 would leave the list.'),
      findsOneWidget,
    );
    expect(outline(tester), [
      'Team Storage, 2 open',
      '1042',
      '1040',
      'Team Network',
      '1041',
    ]);
    expect(find.textContaining('Found in'), findsNothing);
    expect(rowSpeech(tester, '1041'), isNot(contains('Found in')));
    await showChanges(tester);
    const settled = [
      'Team Storage, 2 open',
      '1042',
      '1040',
      'No team, 1 open',
      '1039',
    ];
    expect(outline(tester), settled);
    // The first new row gets the focus.
    expect(focusedIncident(), '1039');

    // Whole groups swap their places. One row fewer moves than stays.
    final risen = nobody39.copyWith(currentSeverity: 'critical');
    Offset place() =>
        tester.getTopLeft(row('1042')) -
        tester.getTopLeft(find.byType(CustomScrollView));
    final before = place();
    await next(tester, grouped(.team, [risen, storage42, storage40]));
    expect(says('1 incident would move.'), findsOneWidget);
    expect(outline(tester), settled);
    expect(place(), before);
    // A swap back needs nothing any more.
    await next(tester, grouped(.team, [storage42, storage40, nobody39]));
    expect(find.text('Show changes'), findsNothing);
    await next(tester, grouped(.team, [risen, storage42, storage40]));
    await showChanges(tester);
    expect(outline(tester), [
      'No team, 1 open',
      '1039',
      'Team Storage, 2 open',
      '1042',
      '1040',
    ]);
    expect(focusedIncident(), '1039');
    expect(find.text('Alert on node'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('SG17 a new owner at the same place is one move', (tester) async {
    controller.show(choices(group: .owner));
    await show(
      tester,
      grouped(.owner, [storage42, storage40, network41, nobody39]),
    );
    await expand(tester, '1042');
    const marta = 'marta@example.test';
    final taken = nobody39.copyWith(owner: marta, version: '2');
    await next(
      tester,
      grouped(.owner, [storage42, storage40, network41, taken]),
    );
    expect(says('1 incident would move.'), findsOneWidget);
    expect(outline(tester), [
      'Owner $alex, 2 open',
      '1042',
      '1040',
      'Not acknowledged',
      '1041',
      '1039',
    ]);
    // Speech has the old place first and then the facts of now.
    expect(
      rowSpeech(tester, '1039'),
      allOf(
        startsWith('Group owner Not acknowledged. Incident 1039, Open.'),
        contains('Acknowledged by $marta.'),
      ),
    );
    await showChanges(tester);
    expect(outline(tester).skip(3), [
      'Not acknowledged, 1 open',
      '1041',
      'Owner $marta, 1 open',
      '1039',
    ]);
  });

  testWidgets('SG17 a returned incident is not announced as frozen', (
    tester,
  ) async {
    controller.show(choices(group: .team));
    final all = [storage42, network41, storage40];
    await show(tester, grouped(.team, all), height: 2000);
    await expand(tester, '1042');
    now = now.add(const Duration(seconds: 4));
    await next(tester, grouped(.team, [network41, storage40]));
    expect(find.textContaining('no longer in this list'), findsOneWidget);
    await next(tester, grouped(.team, all));
    expect(find.textContaining('no longer in this list'), findsNothing);
    now = now.add(const Duration(seconds: 6));
    timers.timers
        .singleWhere(
          (t) => t.isActive && t.duration == const Duration(seconds: 6),
        )
        .fire();
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            (w.properties.liveRegion ?? false) &&
            (w.properties.label ?? '').contains('no longer in this list'),
      ),
      findsNothing,
    );
  });

  testWidgets('SG17 a frozen incident keeps its group', (tester) async {
    const reasons = {'1042': false, '1041': true, '1040': true};
    controller.show(choices(group: .team));
    await show(
      tester,
      grouped(.team, [
        storage42,
        network41,
        storage40,
        ended38,
      ], reasons: reasons),
      height: 2000,
    );
    api.details.add(() async => members([member('10')]));
    await expand(tester, '1042');
    now = now.add(const Duration(seconds: 4));
    await next(
      tester,
      grouped(
        .team,
        [network41, storage40, ended38],
        reasons: {'1041': true, '1040': true},
      ),
    );
    // The open incident is neither a move nor an exit.
    expect(says('1 incident would move.'), findsOneWidget);
    // Both facts are said, although the first answer was announced just now.
    now = now.add(const Duration(seconds: 6));
    timers.timers
        .singleWhere(
          (t) => t.isActive && t.duration == const Duration(seconds: 6),
        )
        .fire();
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            (w.properties.liveRegion ?? false) &&
            RegExp(
              r'^Incident 1042 is no longer in this list\. .* '
              r'1 incident would move\.$',
            ).hasMatch(w.properties.label ?? ''),
      ),
      findsOneWidget,
    );
    expect(find.text('Open 2'), findsOneWidget);
    expect(find.textContaining('no longer in this list'), findsOneWidget);
    expect(rowSpeech(tester, '1042'), endsWith(' Found in a past alert.'));
    expect(outline(tester), [
      'Team Storage',
      '1042',
      '1040',
      'Team Network, 1 open',
      '1041',
      '1038',
    ]);
    await showChanges(tester);
    expect(outline(tester), [
      'Team Network, 1 open',
      '1041',
      'Team Storage',
      '1042',
      '1040',
      '1038',
    ]);
    expect(find.text('Alert on node'), findsOneWidget);
    await tester.tap(row('1042'));
    await tester.pumpAndSettle();
    expect(outline(tester), [
      'Team Network, 1 open',
      '1041',
      'Team Storage, 1 open',
      '1040',
      '1038',
    ]);
  });

  testWidgets('SG17 a group of frozen incidents alone', (tester) async {
    controller.show(choices(status: .open, group: .team));
    final storage39 = placed('1039', 'info', team: 'storage');
    await show(
      tester,
      grouped(.team, [network41, storage42, storage40, storage39]),
      height: 2000,
    );
    await expand(tester, '1042');
    await expand(tester, '1039');
    await next(tester, grouped(.team, [network41]));
    expect(says('1 incident would leave the list.'), findsOneWidget);
    await showChanges(tester);
    // Both keep their order, and no other group lies between them.
    const alone = [
      'Team Network, 1 open',
      '1041',
      'Team Storage',
      '1042',
      '1039',
    ];
    expect(outline(tester), alone);
    await next(tester, grouped(.team, [nobody39.copyWith(id: '7'), network41]));
    await showChanges(tester);
    expect(outline(tester), [
      'No team, 1 open',
      '7',
      'Team Storage',
      '1042',
      '1039',
      'Team Network, 1 open',
      '1041',
    ]);

    // It returns as the same row, and collapsing the last one ends its group.
    await next(tester, grouped(.team, [network41, storage42]));
    expect(find.textContaining('no longer in this list'), findsOneWidget);
    await showChanges(tester);
    expect(outline(tester).where((line) => line == '1042'), hasLength(1));
    await next(tester, grouped(.team, []));
    await showChanges(tester);
    expect(find.text('Open 0'), findsOneWidget);
    expect(outline(tester), ['Team Storage', '1042', '1039']);
    await tester.ensureVisible(row('1039'));
    await tester.tap(row('1039'));
    await tester.pumpAndSettle();
    expect(outline(tester), ['Team Storage', '1042']);
    await tester.tap(row('1042'));
    await tester.pumpAndSettle();
    expect(outline(tester), isEmpty);
    expect(find.text('No incident matches the filters'), findsOneWidget);
  });

  testWidgets('SG16 text and times restrict every total', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final terms in [
      'q=disk',
      'from=2026-11-12T13:05:00Z',
      'until=2026-11-12T13:05:00Z',
    ]) {
      api.initial = window(
        [incident('1'), incident('2', status: 'resolved', firing: 0)],
        open: 600,
        ended: 700,
        matchedOpen: 3,
        matchedEnded: 3,
        reasons: {},
        hiddenOpen: 3,
        hiddenResolved: 1,
      );
      await open(tester, '/incidents?$terms');
      expect(
        status(
          '2 of 6 matching incidents shown. '
          '2 open and 2 resolved and closed incidents are missing.',
        ),
        findsOneWidget,
        reason: terms,
      );
      expect(announced('3 open incidents, highest warning.'), findsOneWidget);
      expect(find.textContaining('that match are not shown.'), findsOneWidget);
      expect(find.textContaining("rule's threshold"), findsNothing);
      // Only a chosen severity goes by the peak of an ended incident.
      expect(find.textContaining('matched by peak'), findsNothing);
    }
    semantics.dispose();
  });

  testWidgets('IQ16 collapsing the last row returns to the choices', (
    tester,
  ) async {
    api.initial = window([incident('1')], matchedOpen: 1, matchedEnded: 0);
    final browser = await open(tester, '/incidents?st=open');
    await expand(tester, '1');
    api.initial = window([], matchedOpen: 0, matchedEnded: 0);
    api.streams.last.add(FeedWakeUp());
    await tester.pump();
    timers.fireLatest();
    await tester.pumpAndSettle();
    expect(find.textContaining('no longer in this list'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('No incident matches the filters'), findsOneWidget);
    expect(hasFocus(choice('Open only')), isTrue);
    expect('${browser.value.uri}', '/incidents?st=open');
  });

  testWidgets('IQ16 only the pointer holds a leaving row for five seconds', (
    tester,
  ) async {
    await show(tester, window([incident('1'), incident('2')]));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(row('1')));
    await mouse.moveBy(const Offset(1, 1));
    await update(tester, window([incident('1')]));
    expect(find.text('1 incident would leave the list.'), findsOneWidget);
    expect(row('2'), findsOneWidget);
    now = now.add(const Duration(seconds: 5));
    timers.timers
        .lastWhere(
          (timer) =>
              timer.isActive && timer.duration == const Duration(seconds: 5),
        )
        .fire();
    await tester.pump();
    expect(row('2'), findsNothing);
    expect(find.textContaining('would leave'), findsNothing);
  });

  testWidgets('UI4 a filtered list names each empty section', (tester) async {
    controller.show(choices(severity: .error));
    ConsoleIncidentSnapshot only(String status) => window(
      [incident('1', status: status)],
      open: 4,
      ended: 2,
      matchedOpen: status == 'open' ? 1 : 0,
      matchedEnded: status == 'open' ? 0 : 1,
    );
    await show(tester, only('open'));
    expect(
      find.text('No resolved or closed incident matches the filters.'),
      findsOneWidget,
    );
    expect(find.text('Resolved and closed 0'), findsOneWidget);
    await update(tester, only('resolved'));
    expect(find.text('No open incident matches the filters.'), findsOneWidget);
    expect(find.text('Open 0'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(focusedIncident(), '1');
  });

  const diskView =
      '/incidents?st=open&severity=error&sort=new&q=full'
      '&from=2026-11-12T13%3A05%3A00Z&until=2026-11-12T13%3A10%3A00Z&group=team';
  final longName = 'Weekend ${'abcdefgh' * 7}';

  /// One incident for any choices, and the person's [views].
  ConsoleIncidentSnapshot keeping(List<ConsoleSavedView>? views) => window(
    [incident('1')],
    matchedOpen: 1,
    matchedEnded: 0,
    reasons: {},
    groupCounts: {'1': 1},
    names: [],
    views: views,
  );
  final tenViews = [
    view('Cleared', '/incidents?st=ended'),
    for (final name in ['d', 'e', 'f', 'g', 'h', 'i', 'j', 'k'])
      view('View $name', '/incidents?q=$name'),
    view(longName, '/incidents?sort=chg'),
  ];
  Finder viewButton([String shown = '.*']) =>
      find.bySemanticsLabel(RegExp('^View: $shown\$'));
  Finder saveAs() => find.bySemanticsLabel('Save as view');
  Finder boxButton(String label) => inside(
    find.ancestor(
      of: find.text(label),
      matching: find.bySubtype<ButtonStyleButton>(),
    ),
  );
  Future<void> tapOn(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('PV15 Same criteria twice', (tester) async {
    final semantics = tester.ensureSemantics();
    api.initial = keeping([
      view('Heartbeats', '/incidents?rule=heartbeat'),
      view('Night shift', '/incidents?view=7'),
      view('Opened', '/incidents?st=open&owner=me'),
      view('Pulse', '/incidents?sort=sev&rule=heartbeat'),
    ]);
    final browser = await open(tester, '/incidents?rule=heartbeat');
    expect(viewButton('Heartbeats'), findsOneWidget);
    expect(saveAs(), findsNothing);
    await tapOn(tester, viewButton());
    const unreadable =
        'This version of the console cannot open it. '
        'You can still remove it.';
    expect(offered(tester), [
      'All incidents',
      'Waiting for my teams, not acknowledged',
      'Acknowledged by me, open only',
      'Heartbeats',
      'Night shift, $unreadable',
      'Opened\nSame choices as Acknowledged by me',
      'Pulse\nSame choices as Heartbeats',
    ]);
    expect(
      tester
          .widgetList<Semantics>(inside(find.byType(Semantics)))
          .where((widget) => widget.properties.checked ?? false),
      hasLength(1),
    );
    expect(
      tester.getSemantics(item('Heartbeats')),
      isSemantics(isChecked: true, isFocused: true),
    );
    // A browser gives the focus only to what is not disabled yet.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final night = find.bySemanticsLabel(RegExp('^Night shift')).first;
    for (final enabled in [true, false]) {
      expect(
        tester.getSemantics(night),
        isSemantics(
          hasEnabledState: true,
          isEnabled: enabled,
          isFocused: true,
          isChecked: false,
        ),
      );
      await tester.pumpAndSettle();
    }
    await press(tester, LogicalKeyboardKey.enter);
    expect(dialog, findsOneWidget);
    // A matching saved view can be kept a second time.
    expect(boxButton('Save as view'), findsOneWidget);

    // What the reader types says nothing about the list.
    await press(tester, LogicalKeyboardKey.escape);
    await tester.enterText(field('Search incidents'), 'x');
    await tester.pumpAndSettle();
    expect(viewButton('Heartbeats'), findsOneWidget);

    for (final (path, shown) in [
      ('/incidents?st=open&owner=me', 'Acknowledged by me'),
      ('/incidents', 'All incidents'),
    ]) {
      await browser.didPushRouteInformation(
        RouteInformation(uri: Uri.parse(path)),
      );
      await tester.pumpAndSettle();
      expect(viewButton(shown), findsOneWidget);
      await tapOn(tester, viewButton());
      expect(find.text('Save as view'), findsNothing);
      expect(
        inside(find.text('Change a filter to save a view of your own.')),
        findsOneWidget,
      );
      await press(tester, LogicalKeyboardKey.escape);
    }
    await pick(tester, 'Any severity', 'Warning and above');
    expect(viewButton('none of your views'), findsOneWidget);
    expect(find.text('No view'), findsOneWidget);
    expect(saveAs(), findsOneWidget);
    semantics.dispose();
  });

  for (final (width, height, scale, dark) in [
    (1440.0, 900.0, 1.0, false),
    (390.0, 844.0, 1.0, true),
    (320.0, 700.0, 1.0, false),
    (1440.0, 900.0, 2.0, true),
    (320.0, 568.0, 2.0, false),
  ]) {
    testWidgets('PV16 Reach every action at $width px and scale $scale', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final first = Completer<ConsoleIncidentSnapshot>();
      api
        ..initial = keeping(tenViews)
        ..nextSnapshot = () => first.future;
      final browser = await open(
        tester,
        '/incidents?q=no',
        width: width,
        height: height,
        scale: scale,
        dark: dark,
      );
      expect(viewButton('loading'), findsOneWidget);
      await tapOn(tester, viewButton());
      expect(inside(find.text('Loading your views.')), findsOneWidget);
      expect(offered(tester), hasLength(3));
      await press(tester, LogicalKeyboardKey.escape);
      first.complete(api.initial);
      api.nextSnapshot = null;
      await tester.pumpAndSettle();

      // The title line goes first. Only a phone needs a target of 44 px.
      expect(viewButton('none of your views'), findsOneWidget);
      expect(
        tester
            .getSize(
              find
                  .descendant(
                    of: find.byType(IncidentViews),
                    matching: find.byType(OutlinedButton),
                  )
                  .first,
            )
            .height,
        scale == 2
            ? 52
            : width < 700
            ? 44
            : 32,
      );
      Focus.of(tester.element(find.text('No view'))).requestFocus();
      await press(tester, LogicalKeyboardKey.tab);
      expect(hasFocus(saveAs()), isTrue);
      await press(tester, LogicalKeyboardKey.tab);
      expect(hasFocus(field('Search incidents')), isTrue);
      await shiftTab(tester);
      await shiftTab(tester);

      // Down opens the box at the first view. The arrows go around.
      await press(tester, LogicalKeyboardKey.arrowDown);
      void shows(Finder part) {
        final shown = tester.getRect(part);
        expect(shown.left, greaterThanOrEqualTo(0));
        expect(shown.right, lessThanOrEqualTo(width));
        expect(shown.bottom, lessThanOrEqualTo(height));
        expect(shown.top, greaterThanOrEqualTo(0));
      }

      for (final (key, name) in [
        (LogicalKeyboardKey.home, 'All incidents'),
        (LogicalKeyboardKey.arrowUp, longName),
        (LogicalKeyboardKey.arrowDown, 'All incidents'),
        (LogicalKeyboardKey.end, longName),
        (LogicalKeyboardKey.arrowUp, 'View k'),
      ]) {
        await press(tester, key);
        final option = find.ancestor(
          of: inside(find.textContaining(name)),
          matching: find.byType(MenuItemButton),
        );
        expect(hasFocus(option), isTrue, reason: name);
        if (name != longName) shows(option);
      }
      // Tab goes to the action, back to the same view, then out.
      await press(tester, LogicalKeyboardKey.tab);
      expect(hasFocus(boxButton('Remove a view')), isTrue);
      shows(boxButton('Remove a view'));
      await shiftTab(tester);
      expect(hasFocus(item('View k')), isTrue);
      await shiftTab(tester);
      expect(dialog, findsNothing);
      expect(hasFocus(viewButton()), isTrue);

      // The last view can be removed, by its whole name.
      await tapOn(tester, viewButton());
      await tester.ensureVisible(boxButton('Remove a view'));
      await tapOn(tester, boxButton('Remove a view'));
      await press(tester, LogicalKeyboardKey.end);
      await press(tester, LogicalKeyboardKey.enter);
      expect(
        tester.getSemantics(dialog),
        isSemantics(label: 'Remove this view? $longName'),
      );
      shows(inside(find.text('Remove this view?')));
      expect(hasFocus(boxButton('Cancel')), isTrue);
      await press(tester, LogicalKeyboardKey.tab);
      expect(hasFocus(boxButton('Remove view')), isTrue);
      shows(boxButton('Remove view'));
      // Each Escape goes back one step.
      for (final step in ['Remove a view', 'Views']) {
        await press(tester, LogicalKeyboardKey.escape);
        expect(tester.getSemantics(dialog), isSemantics(label: step));
      }
      expect(tester.takeException(), isNull);

      // Another device removes the view that has the focus.
      await press(tester, LogicalKeyboardKey.home);
      for (var line = 0; line < 4; line++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(hasFocus(item('View d')), isTrue);
      api.initial = keeping([...tenViews.skip(2)]);
      api.streams.last.add(FeedWakeUp());
      await tester.pump();
      timers.fireLatest();
      await tester.pumpAndSettle();
      expect(hasFocus(item('View e')), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(hasFocus(viewButton('View e')), isTrue);
      expect('${browser.value.uri}', '/incidents?q=e');

      // The button stays while the list cannot be read, but not on a bad link.
      await browser.didPushRouteInformation(
        RouteInformation(uri: Uri.parse('/incidents?st=x')),
      );
      await tester.pumpAndSettle();
      expect(viewButton(), findsNothing);
      semantics.dispose();
    });
  }

  for (final (width, dark) in [(1440.0, true), (390.0, false)]) {
    testWidgets('PV17 Save applied choices at $width px', (tester) async {
      final semantics = tester.ensureSemantics();
      final two = [
        view('Heartbeats', '/incidents?rule=heartbeat'),
        view('Twin', diskView),
      ];
      api.initial = keeping(two);
      final browser = await open(tester, diskView, width: width, dark: dark);
      api.details.add(() async => members([member('10')]));
      await expand(tester, '1');
      expect(find.text('Alert on node'), findsOneWidget);
      await tester.enterText(field('Search incidents'), 'db');
      await tester.pumpAndSettle();
      final reads = api.queries.length;
      await tapOn(tester, viewButton('Twin'));
      await tapOn(tester, boxButton('Save as view'));
      expect(hasFocus(typing), isTrue);
      const keeps =
          'Only you see this view. It keeps the applied filters, order and '
          'grouping. Opening times keep their dates. The search text is stored '
          'on the server. The new search is not applied, so it is not saved. '
          'Twin already keeps the same choices.';
      expect(inside(find.text(keeps)), findsOneWidget);

      for (final (name, error) in [
        ('  ', 'Enter a name.'),
        ('a\tb', 'Remove the control characters, for example a tab.'),
        ('\tDisk', 'Remove the control characters, for example a tab.'),
        ('x' * 65, 'Use at most 64 characters. This name has 65.'),
        (' HEARTBEATS ', 'There is already a view called "Heartbeats".'),
        ('all incidents', 'There is already a view called "All incidents".'),
      ]) {
        await tester.enterText(typing, name);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(hasFocus(typing), isTrue, reason: name);
        expect(inside(find.text(error)), findsOneWidget);
        expect(
          tester.getSemantics(field('View name')),
          isSemantics(hint: '$error $keeps'),
        );
        await tester.enterText(typing, 'Disk');
        await tester.pumpAndSettle();
        expect(inside(find.text(error)), findsNothing);
      }
      expect(api.viewChanges, isEmpty);

      // A click outside keeps the name. Cancel drops it.
      await tapOn(tester, find.byKey(const ValueKey('page-title')));
      expect(dialog, findsNothing);
      Future<void> openForm() async {
        await tapOn(tester, viewButton());
        await tapOn(tester, boxButton('Save as view'));
      }

      String name() => tester.widget<TextField>(typing).controller!.text;
      await openForm();
      expect(name(), 'Disk');
      await tapOn(tester, boxButton('Cancel'));
      expect(hasFocus(viewButton()), isTrue);
      await openForm();
      expect(name(), isEmpty);

      // Two refusals and a lost answer keep the name and the box.
      final full = [
        for (var n = 0; n < 10; n++) view('V$n', '/incidents?q=$n'),
      ];
      await tester.enterText(typing, 'Disk');
      for (final (code, text, views) in [
        (
          'duplicate_view_name',
          'There is already a view called "Disk".',
          two,
        ),
        (
          null,
          'Correlia could not confirm that the view was saved. '
              'Look at your views before you try again.',
          two,
        ),
        (
          'view_limit',
          'You have ten saved views, the most possible. '
              'Remove one to save another.',
          full,
        ),
      ]) {
        final answer = Completer<void>();
        api
          ..onViewChange = (() => answer.future)
          ..initial = keeping(views);
        await tapOn(tester, boxButton('Save view'));
        expect(boxButton('Saving'), findsOneWidget);
        expect(hasFocus(boxButton('Saving')), isTrue);
        final sent = api.viewChanges.length;
        await tapOn(tester, boxButton('Saving'));
        await press(tester, LogicalKeyboardKey.escape);
        expect(api.viewChanges, hasLength(sent));
        expect(api.viewChanges.last, ['Disk', diskView]);
        // Tab leaves the box also now, and the answer does not take it back.
        final search = field('Search incidents');
        if (code == null) {
          await shiftTab(tester);
          expect(hasFocus(viewButton()), isTrue);
          await press(tester, LogicalKeyboardKey.tab);
          expect(hasFocus(search), isTrue);
        }
        answer.completeError(
          code == null
              ? TimeoutException('lost')
              : IncidentConsoleException(code: code),
        );
        await tester.pumpAndSettle();
        expect(inside(find.text(text)), findsOneWidget);
        expect(name(), 'Disk');
        if (code == null) expect(hasFocus(search), isTrue);
      }

      // At the limit the form offers a removal and comes back with the name.
      api.onViewChange = null;
      expect(hasFocus(boxButton('Remove a view')), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      await tapOn(tester, item('V3'));
      api.initial = keeping([...full]..removeAt(3));
      await tapOn(tester, boxButton('Remove view'));
      expect(api.viewChanges.last, ['id-V3']);
      expect(announced('View V3 removed.'), findsOneWidget);
      expect(hasFocus(typing), isTrue);
      expect(name(), 'Disk');
      api.initial = keeping([...full.take(3), view('Disk', diskView)]);
      await tapOn(tester, boxButton('Save view'));
      expect(dialog, findsNothing);
      expect(announced('View Disk saved.'), findsOneWidget);
      expect(hasFocus(viewButton('Disk')), isTrue);

      // Nothing else moved: the same list, the open row and the typed text.
      expect('${browser.value.uri}', diskView);
      expect(api.queries.skip(reads).toSet(), {api.queries[reads - 1]});
      expect(find.text('Alert on node'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: field('Search incidents'),
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        'db',
      );

      // Other choices drop a typed name.
      await browser.didPushRouteInformation(
        RouteInformation(uri: Uri.parse('/incidents?q=x')),
      );
      await tester.pumpAndSettle();
      await tapOn(tester, saveAs());
      await tester.enterText(typing, 'Lost');
      await browser.didPushRouteInformation(
        RouteInformation(uri: Uri.parse('/incidents?q=y')),
      );
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      await tapOn(tester, saveAs());
      expect(name(), isEmpty);
      semantics.dispose();
    });
  }

  testWidgets('PV20 The list changes while a box is open', (tester) async {
    final semantics = tester.ensureSemantics();
    api.initial = keeping([]);
    await open(tester, '/incidents?q=no');
    await tapOn(tester, saveAs());
    await tester.enterText(typing, 'Disk');

    Future<void> list(List<ConsoleSavedView>? views) async {
      api.initial = keeping(views);
      api.streams.last.add(FeedWakeUp());
      await tester.pump();
      timers.fireLatest();
      await tester.pumpAndSettle();
    }

    // Another device took every place, and the list does not show them yet.
    final late = Completer<ConsoleIncidentFeed>();
    api
      ..onViewChange = (() async =>
          throw IncidentConsoleException(code: 'view_limit'))
      ..pages.add(() => late.future);
    await tapOn(tester, boxButton('Save view'));
    await tapOn(tester, boxButton('Remove a view'));
    expect(tester.takeException(), isNull);
    expect(typing, findsOneWidget);
    late.complete(changes(api.initial = keeping(tenViews)));
    await tester.pumpAndSettle();
    await tapOn(tester, boxButton('Remove a view'));
    await tapOn(tester, item('View d'));

    // An older server answers. No private name stays.
    await list(null);
    expect(dialog, findsNothing);
    expect(find.textContaining('View d'), findsNothing);
    expect(hasFocus(viewButton()), isTrue);
    await tapOn(tester, viewButton());
    expect(offered(tester), hasLength(3));
    await press(tester, LogicalKeyboardKey.escape);

    // The answer to a form that such a list closed moves no focus.
    await list([]);
    final saved = Completer<void>();
    api.onViewChange = () => saved.future;
    await tapOn(tester, saveAs());
    await tester.enterText(typing, 'Disk');
    await tapOn(tester, boxButton('Save view'));
    // Past the button for saving, which stands beside the view button.
    await press(tester, LogicalKeyboardKey.tab);
    await press(tester, LogicalKeyboardKey.tab);
    final search = field('Search incidents');
    expect(hasFocus(search), isTrue);
    await list(null);
    saved.complete();
    await tester.pumpAndSettle();
    expect(hasFocus(search), isTrue);
    semantics.dispose();
  });

  testWidgets('PV18 Remove or cancel', (tester) async {
    final semantics = tester.ensureSemantics();
    final strange = view(longName, '/incidents?view=7');
    final kept = view('Kept', '/incidents?q=full');
    api.initial = keeping([kept, strange]);
    final browser = await open(tester, '/incidents?q=full');
    api.details.add(() async => members([member('10')]));
    await expand(tester, '1');
    expect(find.text('Alert on node'), findsOneWidget);
    Future<void> openRemoval() async {
      await tapOn(tester, viewButton());
      await tapOn(tester, boxButton('Remove a view'));
    }

    await openRemoval();
    expect(inside(find.text('Remove which view?')), findsOneWidget);
    expect(offered(tester), ['Kept', longName]);
    await tapOn(tester, item('Kept'));
    expect(inside(find.text('Remove this view?')), findsOneWidget);
    expect(inside(find.text('Kept')), findsOneWidget);
    expect(hasFocus(boxButton('Cancel')), isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    expect(offered(tester), ['Kept', longName]);
    expect(api.viewChanges, isEmpty);

    // Nobody knows whether the first removal happened.
    await tapOn(tester, item(longName));
    final answer = Completer<void>();
    api.onViewChange = () => answer.future;
    await tapOn(tester, boxButton('Remove view'));
    expect(hasFocus(boxButton('Removing')), isTrue);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Removing').first),
      isSemantics(hasEnabledState: true, isEnabled: false, isFocused: true),
    );
    answer.completeError(TimeoutException('lost'));
    await tester.pumpAndSettle();
    expect(
      inside(
        find.text(
          'Correlia could not confirm that the view was removed. '
          'Look at your views before you try again.',
        ),
      ),
      findsOneWidget,
    );
    expect(hasFocus(boxButton('Cancel')), isTrue);

    // The box keeps its view, also when that is gone. The list stays.
    api
      ..onViewChange = null
      ..initial = keeping([kept]);
    api.streams.last.add(FeedWakeUp());
    await tester.pump();
    timers.fireLatest();
    await tester.pumpAndSettle();
    expect(inside(find.text(longName)), findsOneWidget);
    await tapOn(tester, boxButton('Remove view'));
    expect(api.viewChanges, [
      for (var n = 0; n < 2; n++) ['id-$longName'],
    ]);
    expect(dialog, findsNothing);
    expect(hasFocus(viewButton('Kept')), isTrue);

    await openRemoval();
    await tapOn(tester, item('Kept'));
    api.initial = keeping([]);
    await tapOn(tester, boxButton('Remove view'));
    expect(announced('View Kept removed.'), findsOneWidget);
    expect(hasFocus(viewButton('none of your views')), isTrue);
    expect('${browser.value.uri}', '/incidents?q=full');
    expect(find.text('Alert on node'), findsOneWidget);
    await tapOn(tester, viewButton());
    expect(boxButton('Remove a view'), findsNothing);
    semantics.dispose();
  });
}
