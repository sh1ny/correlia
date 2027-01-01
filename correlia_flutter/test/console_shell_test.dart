import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui'
    show SemanticsHitTestBehavior, SemanticsValidationResult, Tristate;

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/main.dart';
import 'package:correlia_flutter/src/alert_list_page.dart';
import 'package:correlia_flutter/src/console_foundation.dart';
import 'package:correlia_flutter/src/console_glyph.dart';
import 'package:correlia_flutter/src/console_source_ids.dart';
import 'package:correlia_flutter/src/incident_controls.dart';
import 'package:correlia_flutter/src/incident_list_page.dart';
import 'package:correlia_flutter/src/incident_query.dart';
import 'package:correlia_flutter/src/incident_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';
import 'session_fakes.dart';
import 'sign_in_fakes.dart';

/// The field above the incidents whose spoken name starts with [name].
Finder spokenField(String name) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      widget.child is TextField &&
      (widget.properties.label ?? '').startsWith(name),
);

bool focusedField(WidgetTester tester, String name) => tester
    .widget<TextField>(
      find.descendant(of: spokenField(name), matching: find.byType(TextField)),
    )
    .focusNode!
    .hasPrimaryFocus;

void main() {
  late FakeConsoleApi alerts;
  late FakeIncidentApi incidents;
  late FakeTimers timers;
  late FakeSessionApi session;

  setUp(() {
    // The fixed navigation needs more than the 800 px of a default test window.
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.single
          ..physicalSize = const Size(1280, 900)
          ..devicePixelRatio = 1;
    addTearDown(view.reset);
    session = FakeSessionApi(who: person('ada@example.org'));
    alerts = FakeConsoleApi()
      ..initial = AlertSnapshot(
        accessStamp: 'a',
        alerts: [
          alertView(1),
          alertView(2, summary: 'CPU high'),
        ],
        omittedCount: 0,
        cursor: 'v1.1.0',
      );
    incidents = FakeIncidentApi()..initial = window([incident('1')]);
    timers = FakeTimers();
  });
  tearDown(() async {
    await alerts.close();
    await incidents.close();
  });

  Future<PlatformRouteInformationProvider?> start(
    WidgetTester tester, {
    String? path,
    DateTime Function()? clock,
  }) async {
    final provider = path == null
        ? null
        : PlatformRouteInformationProvider(
            initialRouteInformation: RouteInformation(uri: Uri.parse(path)),
          );
    if (provider != null) addTearDown(provider.dispose);
    await tester.pumpWidget(
      CorreliaApp(
        alertsApi: alerts,
        incidentsApi: incidents,
        sessionApi: session,
        routeInformationProvider: provider,
        clock: clock ?? () => testNow,
        localClock: berlin,
        timerFactory: timers.create,
      ),
    );
    await settle(tester);
    return provider;
  }

  String browserTitle(WidgetTester tester) =>
      tester.widgetList<Title>(find.byType(Title)).last.title;

  bool hasFocus(WidgetTester tester, String key) {
    final active = FocusManager.instance.primaryFocus?.context;
    return active != null &&
        find
            .descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byElementPredicate((element) => element == active),
            )
            .evaluate()
            .isNotEmpty;
  }

  Future<void> tab(WidgetTester tester, String name) async {
    if (menuButton.evaluate().isNotEmpty) await openMenu(tester);
    await tester.tap(find.byKey(ValueKey('tab-$name')));
    await followed(tester);
    await settle(tester);
    if (menuButton.evaluate().isNotEmpty) await tester.pumpAndSettle();
  }

  Future<void> useLargeText(
    WidgetTester tester, {
    double width = 320,
    double scale = 2,
  }) async {
    await tester.runAsync(() async {
      final font = FontLoader('Atkinson Hyperlegible Next')
        ..addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'));
      await font.load();
    });
    await tester.binding.setSurfaceSize(Size(width, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.binding.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(
      tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
    );
  }

  void expectVisibleText(WidgetTester tester, Finder richText) {
    final paragraph = tester.renderObject<RenderParagraph>(richText);
    final fullText = TextPainter(
      text: paragraph.text,
      textDirection: paragraph.textDirection,
      textScaler: paragraph.textScaler,
    )..layout(maxWidth: paragraph.size.width);
    try {
      expect(paragraph.didExceedMaxLines, isFalse);
      final plain = paragraph.text.toPlainText();
      for (final word in RegExp(r'\S+').allMatches(plain)) {
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: word.start, extentOffset: word.end),
        );
        expect(
          boxes.map((box) => box.top).toSet(),
          hasLength(1),
          reason: word[0],
        );
      }
      expect(
        paragraph.size.height,
        greaterThanOrEqualTo(fullText.height),
        reason: paragraph.text.toPlainText(),
      );
      final screen = tester.getRect(find.byType(Scaffold));
      final painted = tester.getRect(richText);
      expect(painted.left, greaterThanOrEqualTo(screen.left));
      expect(painted.right, lessThanOrEqualTo(screen.right));
    } finally {
      fullText.dispose();
    }
  }

  Finder paragraphIn(Finder parent) =>
      find.descendant(of: parent, matching: find.byType(RichText));

  testWidgets('FR8 Counts and labels', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      for (final (open, firing, incidentsName, alertsName) in [
        (0, 0, 'Incidents, 0 open incidents', 'Alerts, 0 firing alerts'),
        (1, 1, 'Incidents, 1 open incident', 'Alerts, 1 firing alert'),
        (
          1204,
          3171,
          'Incidents, 1,204 open incidents',
          'Alerts, 3,171 firing alerts',
        ),
      ]) {
        incidents.initial = window([
          if (open > 0) incident('1'),
        ], open: open);
        alerts.initial = alerts.initial.copyWith(
          alerts: [if (firing > 0) alertView(1)],
          omittedCount: firing > 0 ? firing - 1 : 0,
        );
        await tester.pumpWidget(const SizedBox());
        await start(tester, path: '/incidents');
        for (final (name, count, spoken) in [
          ('incidents', '${consoleCount(open)} open', incidentsName),
          ('alerts', '${consoleCount(firing)} firing', alertsName),
        ]) {
          final link = find.byKey(ValueKey('tab-$name'));
          expect(
            find.descendant(
              of: link,
              matching: find.text(count),
            ),
            findsOneWidget,
          );
          expect(tester.getSemantics(link).getSemanticsData().label, spoken);
        }
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('FR9 Another browser language', (tester) async {
    tester.platformDispatcher
      ..localesTestValue = const [Locale('de', 'DE')]
      ..localeTestValue = const Locale('de', 'DE');
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    session.who = person('ada+night@example.org');
    for (final path in ['/incidents', '/alerts']) {
      await tester.pumpWidget(const SizedBox());
      await start(tester, path: path);
      final link = find.byKey(const ValueKey('tab-incidents'));
      expect(Localizations.localeOf(tester.element(link)).languageCode, 'en');
      expect(
        find.bySemanticsLabel('Incidents, 1 open incident'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Alerts, 2 firing alerts'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Signed in as ada+night@example.org, viewer'),
        findsOneWidget,
      );
      expect(find.text('Sign out'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    expect(session.calls.toSet(), {'restore', 'currentPerson'});
  });

  for (final (width, scale) in [
    (320.0, 1.5),
    (320.0, 2.0),
    (390.0, 1.5),
    (390.0, 2.0),
  ]) {
    testWidgets('enlarged tabs show both counts at $width px and $scale×', (
      tester,
    ) async {
      await useLargeText(tester, width: width, scale: scale);
      alerts.initial = alerts.initial.copyWith(omittedCount: 3169);
      incidents.initial = window([incident('1')], open: 12);
      await start(tester, path: '/incidents');
      await openMenu(tester);
      for (final (name, title, count) in [
        ('incidents', 'Incidents', '12 open'),
        ('alerts', 'Alerts', '3,171 firing'),
      ]) {
        final button = find.byKey(ValueKey('tab-$name'));
        for (final text in [title, count]) {
          final paragraph = paragraphIn(
            find.descendant(of: button, matching: find.text(text)),
          );
          expectVisibleText(tester, paragraph);
          expect(
            tester.getRect(button).expandToInclude(tester.getRect(paragraph)),
            tester.getRect(button),
          );
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final (width, scale) in [
    (320.0, 1.5),
    (320.0, 2.0),
    (1440.0, 1.5),
    (1440.0, 2.0),
  ]) {
    testWidgets(
      'enlarged Alerts filter and source link fit at $width px and $scale×',
      (
        tester,
      ) async {
        await useLargeText(tester, width: width, scale: scale);
        alerts.initial = alerts.initial.copyWith(
          alerts: [
            alertView(1),
            alertView(
              2,
              summary: 'CPU high',
              severity: 'critical',
              generatorUrl: 'https://monitor.example.test/alerts',
            ).copyWith(
              lastObservedAt: testNow.subtract(const Duration(days: 1)),
            ),
          ],
        );
        await start(tester, path: '/alerts');
        final field = find.byType(TextField);
        final hint = paragraphIn(
          find.text('Filter by summary, source or severity'),
        );
        expectVisibleText(tester, hint);
        await tester.enterText(field, 'cpu');
        await tester.pumpAndSettle();
        expect(
          find.text('1 of 2 loaded alerts matches the filter.'),
          findsOneWidget,
        );
        if (width == 320) {
          expectVisibleText(tester, paragraphIn(find.text('Open source')));
        }
        expectVisibleText(tester, paragraphIn(find.text('Critical')));
        if (width == 320 && scale == 2) {
          expectVisibleText(
            tester,
            paragraphIn(find.text('Last update ${consoleClock(testNow)}')),
          );
        }
        expectVisibleText(
          tester,
          paragraphIn(find.byType(ConsoleTime)),
        );
        final editing = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        expect(
          tester.getSize(field).height,
          greaterThanOrEqualTo(editing.renderEditable.preferredLineHeight),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Show changes keeps focus when Last update stacks', (
    tester,
  ) async {
    const width = 716.0;
    await useLargeText(tester, width: width, scale: 1.02);
    final waiting = ValueNotifier('1 new incident, highest warning.');
    addTearDown(waiting.dispose);
    var activated = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: consoleTheme(Brightness.light),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: ValueListenableBuilder<String>(
              valueListenable: waiting,
              builder: (context, text, _) => ConsoleStatusLine(
                width: width,
                lastRead: testNow,
                child: ConsoleMessageAction(
                  text: text,
                  label: 'Show changes',
                  action: TextButton(
                    onPressed: () => activated = true,
                    child: const Text('Show changes'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final action = find.text('Show changes');
    final stamp = find.text('Last update ${consoleClock(testNow)}');
    final focus = Focus.of(tester.element(action))..requestFocus();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(focus));
    expect(
      tester.getRect(stamp).left,
      greaterThan(tester.getRect(action).right),
    );

    waiting.value =
        '230 new incidents, highest warning. 249 others would move. '
        '21 would leave the list.';
    await tester.pump();
    expect(
      tester.getRect(stamp).top,
      greaterThan(tester.getRect(action).bottom),
    );
    expect(FocusManager.instance.primaryFocus, same(focus));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(activated, isTrue);
  });

  testWidgets('console glyphs grow with enlarged system text', (tester) async {
    await useLargeText(tester, scale: 1);
    await start(tester, path: '/alerts');
    Finder symbol(ConsoleSymbol kind) => find.byWidgetPredicate(
      (widget) => widget is ConsoleGlyph && widget.symbol == kind,
    );
    final atNormal = tester.getSize(symbol(ConsoleSymbol.search));
    tester.binding.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    expect(
      tester.getSize(symbol(ConsoleSymbol.search)).width,
      greaterThan(atNormal.width),
    );
  });

  testWidgets('enlarged connection words fit on a 320 px console', (
    tester,
  ) async {
    await useLargeText(tester);
    final first = Completer<ConsoleIncidentSnapshot>();
    incidents.nextSnapshot = () => first.future;
    await start(tester, path: '/incidents');

    void shows(String text, {int warnings = 0}) {
      expectVisibleText(tester, paragraphIn(find.text(text)));
      expect(
        find.byType(ConsoleWarning),
        findsNWidgets(warnings),
        reason: text,
      );
      expect(tester.takeException(), isNull, reason: text);
    }

    shows('Connecting');
    first.complete(incidents.initial);
    await tester.pumpAndSettle();
    shows('Live');
    incidents.streams.single.addError(TimeoutException('transport gone'));
    await tester.pumpAndSettle();
    shows('Offline', warnings: 2);

    final fresh = Completer<ConsoleIncidentSnapshot>();
    incidents.nextSnapshot = () => fresh.future;
    timers.timers
        .firstWhere(
          (t) => t.isActive && t.duration == const Duration(seconds: 1),
        )
        .fire();
    await tester.pumpAndSettle();
    shows('Reconnecting', warnings: 1);
    incidents.streams.last.add(FeedWakeUp());
    await tester.pumpAndSettle();
    shows('Catching up', warnings: 1);
    fresh.complete(incidents.initial);
    await tester.pumpAndSettle();
    shows('Live');
  });

  testWidgets('enlarged Error and its retry action fit on a 320 px console', (
    tester,
  ) async {
    await useLargeText(tester);
    incidents.nextSnapshot = () async =>
        throw ServerpodClientInternalServerError();
    await start(tester, path: '/incidents');
    expectVisibleText(tester, paragraphIn(find.text('Error')));
    expectVisibleText(
      tester,
      paragraphIn(find.widgetWithText(OutlinedButton, 'Try now')),
    );
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'Show changes fills the line below its message at 320 px and $scale×',
      (
        tester,
      ) async {
        await useLargeText(tester, scale: scale);
        final first = incident('1');
        incidents.initial = window([first]);
        incidents.details.add(() async => members([member('10')]));
        await start(tester, path: '/incidents');
        await tester.tap(find.byKey(const ValueKey('incident-1')));
        await tester.pumpAndSettle();
        incidents.pages.add(
          () async => changes(window([incident('3'), first])),
        );
        incidents.streams.single.add(FeedWakeUp());
        await tester.pump();
        timers.fireLatest();
        await tester.pumpAndSettle();
        final action = find.widgetWithText(TextButton, 'Show changes');
        final summary = find.textContaining('new incident');
        expectVisibleText(tester, paragraphIn(action));
        expectVisibleText(tester, paragraphIn(summary));
        final message = tester.getRect(summary);
        final button = tester.getRect(action);
        expect(button.top, greaterThanOrEqualTo(message.bottom));
        expect(button.left, message.left);
        expect(button.right, 320 - 16);
        expect(find.textContaining('Last update'), findsNothing);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('incident-3')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('enlarged Delayed and No access words fit on a 320 px console', (
    tester,
  ) async {
    await useLargeText(tester);
    var now = testNow;
    await start(tester, path: '/alerts', clock: () => now);
    for (var i = 0; i <= 3; i++) {
      now = testNow.add(Duration(seconds: i * 10));
      alerts.pages.add(
        page([], cursor: 'v1.2.${i + 1}').copyWith(heldBack: true),
      );
      alerts.streams.single.add(FeedWakeUp());
      await tester.pumpAndSettle();
    }
    // Successful reads are live, also while the server holds entries back.
    expectVisibleText(tester, paragraphIn(find.text('Live')));
    expect(find.byType(ConsoleWarning), findsNothing);
    expect(find.textContaining('may be missing'), findsNothing);

    final stalled = alerts.pending = Completer<FeedPage>();
    alerts.streams.single.add(FeedWakeUp());
    await tester.pump();
    for (final timer in [
      ...timers.timers.where(
        (t) => t.isActive && t.duration == const Duration(seconds: 30),
      ),
    ]) {
      timer.fire();
    }
    await tester.pumpAndSettle();
    expectVisibleText(tester, paragraphIn(find.text('Delayed')));
    expect(find.byType(ConsoleWarning), findsNWidgets(2));
    alerts.pending = null;
    stalled.complete(page([], cursor: 'v1.3.0'));
    await tester.pumpAndSettle();
    expectVisibleText(tester, paragraphIn(find.text('Live')));
    alerts.failure = ConsoleAccessDeniedException(message: 'local only');
    alerts.streams.single.add(FeedWakeUp());
    await tester.pumpAndSettle();
    expectVisibleText(tester, paragraphIn(find.text('No access')));
    expectVisibleText(
      tester,
      paragraphIn(find.widgetWithText(OutlinedButton, 'Try again')),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('enlarged outlined controls fit at 320 px and keep their text', (
    tester,
  ) async {
    await useLargeText(tester);
    const labels = [
      'Try now',
      'Try again',
      'Show them',
      'Show 200 more',
      'Collapse incident',
    ];
    final pressed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: consoleTheme(Brightness.light),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final label in labels)
                  ConsoleAction(
                    width: 320,
                    label: label,
                    onPressed: () => pressed.add(label),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    for (final label in labels) {
      final button = find.widgetWithText(OutlinedButton, label);
      expectVisibleText(tester, paragraphIn(button));
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
      await tester.tap(button);
    }
    expect(pressed, labels);
  });

  for (final screen in ['folded', 'expanded', 'error', 'empty']) {
    testWidgets('$screen text changes palette on the first theme frame', (
      tester,
    ) async {
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.light;
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      if (screen == 'empty') incidents.initial = window([]);
      if (screen == 'error') {
        incidents.nextSnapshot = () async => throw StateError('read failed');
      }
      if (screen == 'expanded') {
        incidents.details.add(
          () async => members([member('1'), member('2')]),
        );
      }
      await start(tester, path: '/incidents');
      if (screen == 'expanded') {
        await tester.tap(find.byKey(const ValueKey('incident-1')));
      }
      await tester.pumpAndSettle();
      final sample = switch (screen) {
        'folded' => 'service-down',
        'expanded' => 'Nobody yet',
        'error' => 'The incidents did not load',
        _ => 'No incidents yet',
      };

      List<(String, Color?)> ink() {
        final result = <(String, Color?)>[];
        void visit(InlineSpan span, Color? color) {
          color = span.style?.color ?? color;
          if (span is TextSpan) {
            if (span.text case final text? when text.trim().isNotEmpty) {
              result.add((text, color));
            }
            for (final child in span.children ?? const <InlineSpan>[]) {
              visit(child, color);
            }
          }
        }

        for (final paragraph in tester.widgetList<RichText>(
          find.byType(RichText).hitTestable(),
        )) {
          visit(paragraph.text, null);
        }
        return result;
      }

      final light = ink();
      expect(light, contains((sample, const Color(0xff10262a))));
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.dark;
      await tester.pumpAndSettle();
      final dark = ink();
      expect(dark, contains((sample, const Color(0xffe4eeee))));

      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.light;
      await tester.pump();
      expect(ink(), light);

      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.dark;
      await tester.pump();
      expect(ink(), dark);
    });
  }

  testWidgets(
    'connecting hides only the count of the tab that is still loading',
    (
      tester,
    ) async {
      final pending = Completer<ConsoleIncidentSnapshot>();
      incidents.nextSnapshot = () => pending.future;
      await start(tester, path: '/incidents');
      expect(find.text('Connecting'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is ConsoleGlyph &&
              widget.symbol == ConsoleSymbol.connecting,
        ),
        findsOneWidget,
      );
      expect(find.textContaining(RegExp(r'\d open')), findsNothing);
      expect(find.text('2 firing'), findsOneWidget);

      pending.complete(window([incident('1')]));
      await tester.pumpAndSettle();
      expect(find.text('Live'), findsOneWidget);
      expect(find.text('1 open'), findsOneWidget);
    },
  );

  for (final state in ['Offline', 'Error', 'No access']) {
    testWidgets('$state uses a warning marker without duplicating text', (
      tester,
    ) async {
      if (state == 'Error') {
        incidents.nextSnapshot = () async => throw StateError('read failed');
      }
      if (state == 'No access') {
        incidents.nextSnapshot = () async =>
            throw ConsoleAccessDeniedException(message: 'local only');
      }
      await start(tester, path: '/incidents');
      if (state == 'Offline') {
        incidents.streams.single.addError(TimeoutException('transport gone'));
      }
      await tester.pumpAndSettle();
      expect(find.text(state), findsOneWidget);
      expect(
        find.byType(ConsoleWarning),
        findsNWidgets(state == 'Offline' ? 2 : 1),
      );
      if (state == 'Error') {
        expect(find.widgetWithText(OutlinedButton, 'Try now'), findsOneWidget);
      } else if (state == 'No access') {
        expect(
          find.widgetWithText(OutlinedButton, 'Try again'),
          findsOneWidget,
        );
      }
    });
  }

  testWidgets('UI1 navigation preserves both live lists', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1040, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    incidents.initial = window([incident('1', members: 50)]);
    final routes = await start(tester, path: '/alerts');
    await tab(tester, 'incidents');
    incidents.details.add(
      () async => members([
        for (var index = 1; index <= 50; index++)
          member('$index', summary: 'Disk array alarm $index'),
      ]),
    );
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tester.pumpAndSettle();
    expect(find.text('Disk array alarm 1'), findsOneWidget);
    final list = find.byType(CustomScrollView).last;
    await tester.drag(list, const Offset(0, -410));
    await tester.pumpAndSettle();
    double readingOffset() => tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        )
        .position
        .pixels;
    final position = readingOffset();
    expect(position, greaterThan(0));
    alerts.pages.add(page([alertView(10, summary: 'Fired on hidden Alerts')]));
    alerts.streams.single.add(FeedWakeUp());
    await tester.pumpAndSettle();
    await tab(tester, 'alerts');
    expect(find.text('Fired on hidden Alerts'), findsOneWidget);
    expect(browserTitle(tester), 'Alerts · Correlia');
    expect(routes!.value.uri.path, '/alerts');
    Focus.of(
      tester.element(
        find
            .descendant(
              of: find.byKey(const ValueKey('tab-alerts')),
              matching: find.byType(Text),
            )
            .first,
      ),
    ).requestFocus();
    await tester.pump();
    expect(hasFocus(tester, 'tab-alerts'), isTrue);
    await routes.didPushRouteInformation(
      RouteInformation(uri: Uri.parse('/incidents')),
    );
    await tester.pumpAndSettle();
    expect(browserTitle(tester), 'Incidents · Correlia');
    expect(hasFocus(tester, 'tab-incidents'), isTrue);
    expect(readingOffset(), position);
    expect(incidents.requests, hasLength(1));
    expect((alerts.snapshots, incidents.snapshots), (1, 1));
  });

  testWidgets('ui30 keyboard traversal can leave either list', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await start(tester, path: '/incidents');
    const incidentsTab = ValueKey('tab-incidents');
    const alertsTab = ValueKey('tab-alerts');
    bool hasPrimaryFocus(Key tab) =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<TextButton>()
            ?.key ==
        tab;
    Future<void> key(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    bool onSignOut() => find
        .ancestor(
          of: find.byElementPredicate(
            (element) => element == FocusManager.instance.primaryFocus?.context,
          ),
          matching: signOut,
        )
        .evaluate()
        .isNotEmpty;

    Future<void> back() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await key(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }

    const brand = ValueKey('brand');
    for (final link in [brand, incidentsTab, alertsTab]) {
      await key(LogicalKeyboardKey.tab);
      expect(hasPrimaryFocus(link), isTrue, reason: '$link');
    }
    await key(LogicalKeyboardKey.tab);
    expect(onSignOut(), isTrue);
    const choices = [
      'Search',
      'Any opening time',
      'Not grouped',
      'Open and ended',
      'Any severity',
      'Most severe first',
      'Any team',
      'Any owner',
      'Any rule',
      'Any source',
    ];
    bool chooses(String text) => Focus.of(
      tester.element(find.text(text)),
    ).hasPrimaryFocus;
    await key(LogicalKeyboardKey.tab);
    expect(chooses('All incidents'), isTrue);
    await key(LogicalKeyboardKey.tab);
    expect(focusedField(tester, 'Search incidents'), isTrue);
    for (final text in choices) {
      await key(LogicalKeyboardKey.tab);
      expect(chooses(text), isTrue, reason: text);
    }
    await key(LogicalKeyboardKey.tab);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<IncidentRow>()
          ?.row
          .id,
      '1',
    );
    for (final text in choices.reversed) {
      await back();
      expect(chooses(text), isTrue, reason: text);
    }
    await back();
    expect(focusedField(tester, 'Search incidents'), isTrue);
    await back();
    expect(chooses('All incidents'), isTrue);
    await back();
    expect(onSignOut(), isTrue);
    await back();
    expect(hasPrimaryFocus(alertsTab), isTrue);
    await key(LogicalKeyboardKey.enter);
    await followed(tester);
    await tester.pumpAndSettle();
    expect(hasPrimaryFocus(alertsTab), isTrue);
    await key(LogicalKeyboardKey.tab);
    expect(onSignOut(), isTrue);
    await key(LogicalKeyboardKey.tab);
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText))
          .focusNode
          .hasPrimaryFocus,
      isTrue,
    );
    await back();
    expect(onSignOut(), isTrue);
    await key(LogicalKeyboardKey.tab);
    bool inAlerts() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<AlertListPage>() !=
        null;
    final visited = <FocusNode>{};
    while (inAlerts()) {
      expect(
        visited.add(FocusManager.instance.primaryFocus!),
        isTrue,
        reason: 'Tab revisited a control without leaving Alerts',
      );
      await key(LogicalKeyboardKey.tab);
    }
    expect(visited, isNotEmpty);
  });

  testWidgets('UI29 the empty Alerts list can be read in a short window', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(640, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    alerts.initial = alerts.initial.copyWith(alerts: []);
    await start(tester, path: '/alerts');
    Future<void> expectReadable(String message) async {
      final text = find.text(message);
      await tester.ensureVisible(text);
      await tester.pumpAndSettle();
      expect(tester.getSize(text).height, greaterThanOrEqualTo(15));
      expect(text.hitTestable(), findsOneWidget);
    }

    await expectReadable('No firing alerts');
    await tester.enterText(find.byType(TextField), 'unmatched');
    await tester.pumpAndSettle();
    await expectReadable('No alerts match');
  });

  testWidgets('UI3 a lost first connection keeps the alert placeholders', (
    tester,
  ) async {
    alerts.failure = TimeoutException('transport gone');
    await start(tester, path: '/alerts');
    expect(find.textContaining('Connection lost.'), findsOneWidget);
    expect(find.byKey(const ValueKey('alert-skeletons')), findsOneWidget);
  });

  // On the web a selection area adds a browser element that takes focus.
  testWidgets('ui30 selectable text is not a stop for Tab', (tester) async {
    final inside = FocusNode();
    addTearDown(inside.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ConsoleTextSelection(
          child: Focus(
            focusNode: inside,
            child: const Text('mira@example.org'),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(inside.hasFocus, isFalse);
  });

  testWidgets('ui2_direct_navigation_and_the_existing_alert_list', (
    tester,
  ) async {
    for (final path in ['/', '/incidents']) {
      await tester.pumpWidget(const SizedBox());
      final browser = await start(tester, path: path);
      expectList(tester, browser!, path);
      expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
      expect(find.text('CPU high'), findsNothing);
    }
    await tester.pumpWidget(const SizedBox());
    final unknown = await start(tester, path: '/no-such-page');
    expectList(tester, unknown!, '/alerts');
    await tester.pumpWidget(const SizedBox());
    final browser = await start(tester, path: '/alerts');
    expectList(tester, browser!, '/alerts');
    final filter = find.byType(TextField);
    final status = find.text('2 firing alerts shown, most severe first');
    expect(
      tester.getRect(filter).bottom,
      lessThan(tester.getRect(status).top),
    );
    await tester.enterText(filter, 'cpu');
    await tester.pump();
    expect(find.text('CPU high'), findsOneWidget);
    expect(find.text('Disk full'), findsNothing);
    expect(
      find.text('1 of 2 loaded alerts matches the filter.'),
      findsOneWidget,
    );

    alerts.initial = alerts.initial.copyWith(omittedCount: 498);
    await tester.pumpWidget(const SizedBox());
    await start(tester, path: '/alerts');
    await tester.enterText(filter, 'cpu');
    await tester.pump();
    expect(
      find.text(
        '1 of 2 loaded alerts matches the filter. 500 firing alerts in total.',
      ),
      findsOneWidget,
    );
    expect(find.text('500 firing'), findsOneWidget);
  });

  for (final (width, headers) in [(1280.0, true), (390.0, false)]) {
    testWidgets(
      'UI2 loading shows the header and skeletons without a filter at $width px',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final first = alerts.pendingSnapshot = Completer<AlertSnapshot>();
        await start(tester, path: '/alerts');
        final skeletons = find.byKey(const ValueKey('alert-skeletons'));
        expect(find.text('Loading alerts'), findsOneWidget);
        expect(skeletons, findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(
          find.text('Last observed'),
          headers ? findsOneWidget : findsNothing,
        );

        first.complete(alerts.initial);
        await tester.pumpAndSettle();
        expect(skeletons, findsNothing);
        expect(find.byType(TextField), findsOneWidget);
        expect(find.text('Disk full'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('FR1 A reader switches lists', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final semantics = tester.ensureSemantics();
    try {
      session.who = person(
        'ada@example.org',
        role: PersonRole.incidentOperator,
      );
      incidents.initial = window([]);
      final browser = (await start(tester, path: '/alerts'))!;
      alerts.streams.single.addError(TimeoutException('transport gone'));
      await tester.pumpAndSettle();
      final main = find.byKey(const ValueKey('navigation'));
      Finder inMain(Finder finder) =>
          find.descendant(of: main, matching: finder);
      SemanticsNode heading(String text) => tester.getSemantics(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              (widget.properties.headingLevel ?? 0) > 0 &&
              (widget.child is Text && (widget.child! as Text).data == text),
        ),
      );
      void expectSelected(String current) {
        for (final name in ['incidents', 'alerts']) {
          final link = tester.getSemantics(find.byKey(ValueKey('tab-$name')));
          expect(link.flagsCollection.isLink, isTrue);
          expect(
            link.flagsCollection.isSelected,
            name == current ? Tristate.isTrue : Tristate.isFalse,
            reason: name,
          );
        }
        final title = current == 'alerts' ? 'Alerts' : 'Incidents';
        expect(heading(title).headingLevel, 1);
        expectList(tester, browser, '/$current');
      }

      expect(
        tester.getSemantics(main).role,
        SemanticsRole.navigation,
      );
      expect(tester.getSemantics(main).label, 'Main');
      expect(tester.getSize(main).width, 216);
      expect(menuButton, findsNothing);
      expect(inMain(find.text('Watch')), findsOneWidget);
      expect(heading('Watch').headingLevel, 2);
      expect(inMain(find.byType(TextButton)), findsNWidgets(4));
      expect(
        tester.getRect(find.byKey(const ValueKey('tab-incidents'))).bottom,
        lessThanOrEqualTo(
          tester.getRect(find.byKey(const ValueKey('tab-alerts'))).top,
        ),
      );
      expectSelected('alerts');
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Live'), findsNothing);

      await tab(tester, 'incidents');
      expectSelected('incidents');
      expect(find.text('Live'), findsOneWidget);
      expect(find.text('Offline'), findsNothing);
      expect(heading('No incidents yet').headingLevel, 2);

      await tab(tester, 'alerts');
      await tester.tap(find.byKey(const ValueKey('brand')));
      await followed(tester);
      await settle(tester);
      expectSelected('incidents');

      final shown = find.byKey(const ValueKey('person'));
      expect(inMain(shown), findsOneWidget);
      expect(account('ada@example.org', 'operator'), findsOneWidget);
      expect(
        tester.getSemantics(shown).label,
        'Signed in as ada@example.org, operator',
      );
      expect(
        tester.getRect(shown).top,
        greaterThan(700),
        reason: 'the account stands at the bottom',
      );
      expect(
        tester.getRect(signOut).top,
        greaterThanOrEqualTo(tester.getRect(shown).bottom),
      );
    } finally {
      semantics.dispose();
    }
  });

  for (final first in ['alerts', 'incidents']) {
    for (final fails in [false, true]) {
      testWidgets(
        'FR2 Lists load independently: $first first, the other ${fails ? 'fails' : 'waits'}',
        (tester) async {
          final firing = Completer<AlertSnapshot>();
          final open = Completer<ConsoleIncidentSnapshot>();
          if (first == 'incidents') {
            if (fails) {
              alerts.failure = ServerpodClientInternalServerError();
            } else {
              alerts.pendingSnapshot = firing;
            }
          } else {
            incidents.nextSnapshot = () => fails
                ? Future.error(ServerpodClientInternalServerError())
                : open.future;
          }
          await start(tester, path: '/$first');
          final counts = {
            'alerts': find.text('2 firing'),
            'incidents': find.text('1 open'),
          };
          for (final MapEntry(key: name, value: count) in counts.entries) {
            expect(count, name == first ? findsOneWidget : findsNothing);
          }
          expect(
            find.textContaining(RegExp(r'^0 (open|firing)$')),
            findsNothing,
          );

          alerts.failure = null;
          if (!fails && first == 'incidents') firing.complete(alerts.initial);
          alerts.pendingSnapshot = null;
          if (!fails && first == 'alerts') open.complete(incidents.initial);
          incidents.nextSnapshot = null;
          if (fails) {
            for (final timer in [
              ...timers.timers.where(
                (t) => t.isActive && t.duration == const Duration(seconds: 10),
              ),
            ]) {
              timer.fire();
            }
          }
          await tester.pumpAndSettle();
          for (final count in counts.values) {
            expect(count, findsOneWidget);
          }

          alerts.streams.last.addError(TimeoutException('transport gone'));
          incidents.streams.last.addError(TimeoutException('transport gone'));
          await tester.pumpAndSettle();
          expect(find.text('Offline'), findsOneWidget);
          for (final count in counts.values) {
            expect(count, findsOneWidget);
          }
        },
      );
    }
  }

  /// Opens the console at [path] in a phone window.
  Future<PlatformRouteInformationProvider> onPhone(
    WidgetTester tester,
    String path, {
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    return (await start(tester, path: path))!;
  }

  final navigation = find.byKey(const ValueKey('navigation'));
  final closeMenu = find.byKey(const ValueKey('close-navigation'));

  testWidgets('FR3 Open and dismiss the phone menu', (tester) async {
    final semantics = tester.ensureSemantics();
    final reported = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      (call) async {
        // Only an update that replaces nothing adds a browser history entry.
        if (call.arguments case {
          'uri': final uri,
          'replace': false,
        } when call.method == 'routeInformationUpdated') {
          reported.add('$uri');
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation,
        null,
      ),
    );
    try {
      final browser = await onPhone(tester, '/incidents');
      reported.clear();
      Tristate expanded() =>
          tester.getSemantics(menuButton).flagsCollection.isExpanded;
      expect(
        tester.getSemantics(menuButton).getSemanticsData().label,
        'Open navigation',
      );
      expect(expanded(), Tristate.isFalse);
      expect(navigation, findsNothing);
      expect(signOut, findsNothing);

      for (final dismiss in ['Escape', 'Close navigation']) {
        await openMenu(tester);
        expect(
          tester
              .widget<Semantics>(
                find
                    .ancestor(of: menuButton, matching: find.byType(Semantics))
                    .first,
              )
              .properties
              .expanded,
          isTrue,
        );
        expect(tester.getSize(navigation).width, 390 * .75);
        expect(hasFocus(tester, 'tab-incidents'), isTrue);
        // Focus goes round the menu and never reaches what it covers.
        for (final key in [
          'tab-alerts',
          'sign-out',
          'brand',
          'tab-incidents',
        ]) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          expect(hasFocus(tester, key), isTrue, reason: key);
        }
        expect(find.semantics.byLabel('Open navigation'), findsNothing);
        final close = tester.getSemantics(closeMenu);
        expect(close.label, 'Close navigation');
        expect(close.flagsCollection.isButton, isTrue);

        if (dismiss == 'Escape') {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          await tester.tap(closeMenu);
        }
        await tester.pumpAndSettle();
        expect(navigation, findsNothing);
        expect(hasFocus(tester, 'menu-button'), isTrue, reason: dismiss);
        expect(expanded(), Tristate.isFalse);
        expectList(tester, browser, '/incidents');
        expect(reported, isEmpty, reason: dismiss);
      }

      await tab(tester, 'alerts');
      expect(reported, ['/alerts']);
      expect(navigation, findsNothing);
      expect(hasFocus(tester, 'menu-button'), isTrue);
      expectList(tester, browser, '/alerts');

      await openMenu(tester);
      expect(hasFocus(tester, 'tab-alerts'), isTrue);
      await browseTo(tester, browser, '/incidents');
      await tester.pumpAndSettle();
      expect(navigation, findsNothing);
      expectList(tester, browser, '/incidents');
      await browseTo(tester, browser, '/alerts');
      await tester.pumpAndSettle();
      expect(navigation, findsNothing);
      expectList(tester, browser, '/alerts');
      expect(reported, ['/alerts'], reason: 'no entry of its own');

      // Choosing the list on screen only closes the menu.
      await tab(tester, 'alerts');
      expect(reported, ['/alerts']);
      expect(navigation, findsNothing);
      expect((alerts.snapshots, incidents.snapshots), (1, 1));
    } finally {
      semantics.dispose();
    }
  });

  for (final loss in [
    'sign-out',
    'lost sign-out',
    'session',
    'refusal',
    'role',
  ]) {
    testWidgets('FR4 The reader loses access in the menu: $loss', (
      tester,
    ) async {
      session
        ..who = person('ada@example.org', role: PersonRole.admin)
        ..stored = accepted();
      final browser = await onPhone(tester, '/incidents');
      final late = alerts.pending = Completer<FeedPage>();
      alerts.streams.single.add(FeedWakeUp());
      await tester.pump();
      await openMenu(tester);
      final focus = FocusManager.instance.primaryFocus!;
      expect(find.text('2 firing'), findsOneWidget);

      switch (loss) {
        case 'sign-out' || 'lost sign-out':
          if (loss == 'lost sign-out') {
            session.failures['signOutDevice'] = lostReply;
          }
          final reply = session.hold('signOutDevice');
          await tester.tap(signOut);
          await settle(tester);
          expect(find.text('Signing out'), findsOneWidget);
          expect(menuButton, findsNothing);
          expect(find.text('Correlia'), findsOneWidget);
          expect(find.byKey(const ValueKey('person')), findsNothing);
          reply.complete();
        case 'session':
          incidents.streams.single.addError(noSession);
        case 'refusal':
          incidents.streams.single.addError(
            ConsoleAccessDeniedException(message: 'Console access denied'),
          );
        case 'role':
          session.who = person('ada@example.org');
          alerts.initial = AlertSnapshot(
            accessStamp: 'b',
            alerts: [alertView(1)],
            omittedCount: 0,
            cursor: 'v1.b.0',
          );
          incidents
            ..initial = window([], stamp: 'b')
            ..pages.add(() async => changes(window([], stamp: 'b')));
          alerts.pending = null;
          timers.timers
              .lastWhere(
                (t) => t.isActive && t.duration == const Duration(seconds: 10),
              )
              .fire();
      }
      await tester.pumpAndSettle();
      late.complete(page([alertView(9, summary: 'Late alert')]));
      alerts.pending = null;
      await tester.pumpAndSettle();

      expect(focus.context?.mounted, isNot(true));
      expect(navigation, findsNothing);
      expect(find.byKey(const ValueKey('incident-1')), findsNothing);
      switch (loss) {
        case 'role':
          expectList(tester, browser, '/incidents');
          expect((alerts.snapshots, incidents.snapshots), (2, 2));
          await openMenu(tester);
          expect(find.text('1 firing'), findsOneWidget);
          expect(find.text('0 open'), findsOneWidget);
          expect(account('ada@example.org', 'viewer'), findsOneWidget);
        case 'refusal':
          expect(
            textFocused(tester, 'This console does not have access'),
            isTrue,
          );
          await openMenu(tester);
          expect(find.byKey(const ValueKey('tab-incidents')), findsOneWidget);
          expect(find.textContaining(RegExp(r'\d')), findsNothing);
          expect(find.byKey(const ValueKey('person')), findsNothing);
          expect(signOut, findsNothing);
        case _:
          expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
          expect(find.textContaining('ada@example.org'), findsNothing);
          expect(
            find.textContaining('did not confirm the sign-out'),
            loss == 'lost sign-out' ? findsOneWidget : findsNothing,
          );
          expect(session.count('signOutDevice'), loss == 'session' ? 0 : 1);
          expect(timers.timers.where((t) => t.isActive), isEmpty);
      }
      expect(find.textContaining('Late alert'), findsNothing);
    });
  }

  testWidgets('FR5 The window changes size', (tester) async {
    const email =
        'maximiliana.featherstonehaugh-cholmondeley+night@operations.example.org';
    session.who = person(email);
    incidents.initial = window([incident('1', members: 50)]);
    const phoneSize = Size(900, 420);
    final browser = await onPhone(tester, '/incidents', size: phoneSize);
    incidents.details.add(
      () async => members([
        for (var index = 1; index <= 50; index++)
          member('$index', summary: 'Disk array alarm $index'),
      ]),
    );
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tester.pumpAndSettle();
    final list = find.byType(CustomScrollView).last;
    await tester.drag(list, const Offset(0, -1500));
    await tester.pumpAndSettle();
    final reading = tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(reading.pixels, greaterThan(0));

    Future<void> expectAccount() async {
      expect(navigation, findsOneWidget);
      await tester.ensureVisible(signOut);
      await tester.pumpAndSettle();
      final screen = tester.getRect(find.byType(Scaffold));
      for (final part in [account(email, 'viewer'), signOut]) {
        final box = tester.getRect(part);
        expect(screen.expandToInclude(box), screen, reason: '$part');
      }
      expect(tester.takeException(), isNull);
    }

    Future<void> resize(double width) async {
      await tester.binding.setSurfaceSize(Size(width, 420));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(reading.pixels, greaterThan(0), reason: 'reading at $width');
      expect(find.textContaining('Disk array alarm'), findsWidgets);
      expect((alerts.snapshots, incidents.snapshots), (1, 1));
      expect(incidents.requests, hasLength(1));
      expectList(tester, browser, '/incidents');
    }

    await openMenu(tester);
    await expectAccount();
    await resize(901);
    expect(menuButton, findsNothing);
    expect(closeMenu, findsNothing);
    await expectAccount();
    expect(hasFocus(tester, 'tab-incidents'), isTrue);
    expect(tester.getSize(navigation).width, 216);
    await resize(900);
    expect(navigation, findsNothing);
    expect(menuButton, findsOneWidget);
    expect(hasFocus(tester, 'menu-button'), isTrue);

    // Enlarged text needs the menu in a wider window, and a wider column.
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await resize(1350);
    expect(menuButton, findsOneWidget);
    await resize(1440);
    expect(menuButton, findsNothing);
    expect(tester.getSize(navigation).width, 216 * 1.5);
    await expectAccount();
  });

  testWidgets('the menu stays usable while both lists are offline', (
    tester,
  ) async {
    final browser = await onPhone(tester, '/incidents');
    alerts.streams.single.addError(TimeoutException('transport gone'));
    incidents.streams.single.addError(TimeoutException('transport gone'));
    await tester.pumpAndSettle();
    await openMenu(tester);
    expect(find.text('1 open'), findsOneWidget);
    expect(find.text('2 firing'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tab-alerts')));
    await followed(tester);
    await tester.pumpAndSettle();
    expectList(tester, browser, '/alerts');
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Disk full'), findsOneWidget);
  });

  testWidgets('ui29_console_and_table_text_use_the_shipped_legible_font', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    incidents.details.add(
      () async => members([member('1', summary: 'Alert on 0O1lI')]),
    );
    await start(tester, path: '/alerts');
    const font = 'Atkinson Hyperlegible Next';
    String? family(String label) => tester
        .widget<RichText>(
          find.descendant(
            of: find.text(label),
            matching: find.byType(RichText),
          ),
        )
        .text
        .style
        ?.fontFamily;
    expect(family('Disk full'), font);
    expect(family('Last observed'), font);
    await tab(tester, 'incidents');
    expect(family('service-down'), font);
    expect(family('Severity now'), font);
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tester.pumpAndSettle();
    expect(family('Alert on 0O1lI'), font);
    expect(family('Joined'), font);
  });

  for (final (place, routeName) in [
    ('navigation link', 'incidents'),
    ('incident row', 'incidents'),
    ('incident link', 'incidents'),
    ('Show full', 'incidents'),
    ('Show changes', 'incidents'),
    ('Alerts filter', 'alerts'),
  ]) {
    testWidgets('ui27 refusal moves focus from $place to the heading', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final first = incident('1');
      final other = incident('2');
      incidents.initial = window([first, other]);
      incidents.details.add(
        () async => members(
          [member('10')],
          related: [
            ConsoleIncidentRelation(
              incidentId: '2',
              kind: 'manual',
              outgoing: true,
              crossed: true,
              occurredAt: testNow,
              openedAt: testNow,
            ),
          ],
        ),
      );
      await start(tester, path: '/$routeName');
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('incident-1'));
      if (['incident link', 'Show full', 'Show changes'].contains(place)) {
        await tester.tap(row);
        await tester.pumpAndSettle();
        if (place == 'Show changes') {
          incidents.pages.add(
            () async => changes(window([incident('3'), first, other])),
          );
          incidents.streams.single.add(FeedWakeUp());
          await tester.pump();
          timers.fireLatest();
          await tester.pumpAndSettle();
        }
      }
      final target = switch (place) {
        'navigation link' => find.byKey(const ValueKey('tab-incidents')),
        'incident row' => row,
        'incident link' => find.ancestor(
          of: find.text('incident 2'),
          matching: find.byType(InkWell),
        ),
        'Alerts filter' => find.byType(TextField),
        _ => find.ancestor(
          of: find.text(place),
          matching: find.byWidgetPredicate(
            (widget) => widget is ButtonStyleButton,
          ),
        ),
      };
      final scope = tester.element(target.first);
      bool hasFocus() {
        final active = FocusManager.instance.primaryFocus?.context;
        if (place == 'incident row') {
          return active?.findAncestorWidgetOfExactType<IncidentRow>()?.row.id ==
              '1';
        }
        if (active == scope) return true;
        var found = false;
        active?.visitAncestorElements((ancestor) {
          found = ancestor == scope;
          return !found;
        });
        return found;
      }

      for (var i = 0; i < 20 && !hasFocus(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(hasFocus(), isTrue, reason: 'keyboard reached $place');

      final denied = ConsoleAccessDeniedException(
        message: 'Console access denied',
      );
      if (routeName == 'alerts') {
        alerts.streams.single.addError(denied);
      } else {
        incidents.streams.single.addError(denied);
      }
      await tester.pumpAndSettle();

      final heading = find.text('This console does not have access');
      expect(heading, findsOneWidget);
      expect(Focus.of(tester.element(heading)).hasPrimaryFocus, isTrue);
    });
  }

  testWidgets('ui27_refusal_clears_the_whole_console_session', (tester) async {
    await start(tester);
    final alertReply = Completer<FeedPage>();
    alerts.pending = alertReply;
    alerts.streams.single.add(FeedWakeUp());
    await tester.pump();
    await tab(tester, 'incidents');
    incidents.details.add(
      () async =>
          throw ConsoleAccessDeniedException(message: 'Console access denied'),
    );
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tester.pump();
    expect(find.text('This console does not have access'), findsOneWidget);
    expect(find.byKey(const ValueKey('incident-1')), findsNothing);
    alertReply.complete(page([alertView(9, summary: 'Late alert')]));
    await tester.pump();
    expect(find.text('Late alert'), findsNothing);
    expect(timers.timers.where((t) => t.isActive), isEmpty);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect((alerts.snapshots, incidents.snapshots), (2, 2));
    expect(find.text('Late alert'), findsNothing);
  });

  const signedOut = 'You are signed out.';
  const signOutUnconfirmed =
      'Correlia did not confirm the sign-out. Your session may still be active, and reloading the page may show you as signed in again.';
  const unknownPerson =
      'Correlia could not check who is signed in. Reload the page to check again.';
  final ada = person('ada@example.org', role: PersonRole.admin);

  Future<PlatformRouteInformationProvider> reload(
    WidgetTester tester,
    String path,
  ) async {
    await tester.pumpWidget(const SizedBox());
    final browser = await start(tester, path: path);
    await tester.pumpAndSettle();
    return browser!;
  }

  testWidgets('reload shows the current role on both live lists', (
    tester,
  ) async {
    for (final path in ['/alerts', '/incidents']) {
      for (final (role, word) in [
        (PersonRole.viewer, 'viewer'),
        (PersonRole.incidentOperator, 'operator'),
        (PersonRole.admin, 'admin'),
      ]) {
        session.who = person('ada@example.org', role: role);
        await reload(tester, path);
        expect(account('ada@example.org', word), findsOneWidget);
        expect(signOut, findsOneWidget);
      }
      alerts.pages.add(page([alertView(7, summary: 'Fired after $path')]));
      alerts.streams.last.add(FeedWakeUp());
      await tester.pumpAndSettle();
      await tab(tester, 'alerts');
      expect(find.text('Fired after $path'), findsOneWidget);
      expect(account('ada@example.org', 'admin'), findsOneWidget);

      incidents.pages.add(
        () async => changes(window([incident('1', rule: 'after$path')])),
      );
      incidents.streams.last.add(FeedWakeUp());
      await tester.pump();
      timers.fireLatest();
      await tester.pumpAndSettle();
      await tab(tester, 'incidents');
      expect(
        find.textContaining('after$path', findRichText: true),
        findsWidgets,
      );
      expect(account('ada@example.org', 'admin'), findsOneWidget);
    }
    expect(session.count('requestCode') + session.count('signIn'), 0);
  });

  void expectNoListWork() {
    expect((alerts.snapshots, incidents.snapshots), (0, 0));
    expect([...alerts.streams, ...incidents.streams], isEmpty);
    expect(timers.timers, isEmpty);
    expect(find.text('Offline'), findsNothing);
    expect(find.byKey(const ValueKey('person')), findsNothing);
  }

  testWidgets('direct list links require a confirmed person', (tester) async {
    session.who = null;
    for (final (path, heading) in [
      ('/sign-in', 'Sign in'),
      ('/first-admin', 'Create the first admin'),
      ('/', 'Sign in'),
      ('/alerts', 'Sign in'),
      ('/incidents', 'Sign in'),
    ]) {
      final browser = await reload(tester, path);
      expect(browser.value.uri.path, path);
      expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
      expect(find.text(heading), findsWidgets);
      expect(find.byKey(const ValueKey('tab-alerts')), findsNothing);
      expectNoListWork();
    }
    await reload(tester, '/first-admin');
    await press(tester, 'Sign in');
    expect(find.text(signInAddress), findsOneWidget);

    // A confirmed entry opens Incidents, also from the Alerts address.
    final browser = await reload(tester, '/alerts');
    await typeInto(tester, signInAddress, 'ada@example.org');
    await press(tester, 'Send me a code');
    session.failures['signIn'] = lostReply;
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Sign in');
    expect(find.text('Not confirmed'), findsOneWidget);
    expectNoListWork();
    session.failures.clear();
    await press(tester, 'Start again');
    await press(tester, 'Send me a code');
    session.who = ada;
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Sign in');
    expectList(tester, browser, '/incidents');
    expect((alerts.snapshots, incidents.snapshots), (1, 1));
  });

  testWidgets('no list work before confirmation', (tester) async {
    session
      ..who = ada
      ..stored = accepted();
    final answer = session.hold('currentPerson');
    await reload(tester, '/alerts');
    expect(find.text('Checking who is signed in'), findsOneWidget);
    expectNoListWork();
    answer.complete();
    await tester.pumpAndSettle();
    expect(account('ada@example.org', 'admin'), findsOneWidget);
    expect(find.text('Disk full'), findsOneWidget);
    expect((alerts.snapshots, incidents.snapshots), (1, 1));
  });

  for (final (name, failure, text) in [
    ('unanswered', lostReply, unknownPerson),
    (
      'too early',
      ConsoleAccessDeniedException(message: 'server_starting'),
      unknownPerson,
    ),
    ('missing', noSession, signInAddress),
    (
      'refused',
      ConsoleAccessDeniedException(message: 'Console access denied'),
      'This console does not have access',
    ),
  ]) {
    testWidgets('no list work after a check that is $name', (tester) async {
      session
        ..stored = accepted()
        ..failures['currentPerson'] = failure;
      final browser = await reload(tester, '/incidents');
      expect(find.text(text), findsOneWidget);
      expect(find.textContaining('server_starting'), findsNothing);
      expect(find.text(signedOut), findsNothing);
      expectNoListWork();
      if (name != 'refused') return;

      expect(textFocused(tester, text), isTrue);
      expect(find.text('No access'), findsOneWidget);
      session.failures.clear();
      await press(tester, 'Try again');
      expectList(tester, browser, '/incidents');
      expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
    });
  }

  /// Runs the retry that both lists scheduled after losing their streams.
  Future<void> retryAfter(WidgetTester tester, int seconds) async {
    for (final timer in [
      ...timers.timers.where(
        (timer) =>
            timer.isActive && timer.duration == Duration(seconds: seconds),
      ),
    ]) {
      timer.fire();
    }
    await tester.pumpAndSettle();
  }

  for (final place in ['check', 'list read', 'open panel', 'stream']) {
    testWidgets('ui25 a starting server is retried, not refused: $place', (
      tester,
    ) async {
      session.who = ada;
      incidents.details.add(() async => members([member('10')]));
      await reload(tester, '/incidents');
      await tester.tap(find.byKey(const ValueKey('incident-1')));
      await tester.pumpAndSettle();

      final starting = ConsoleAccessDeniedException(message: 'server_starting');
      switch (place) {
        case 'check':
          session.failures['currentPerson'] = starting;
          incidents.streams.last.addError(lostReply);
          await tester.pumpAndSettle();
          await retryAfter(tester, 1);
        case 'list read':
          incidents.pages.add(() async => throw starting);
          await retryAfter(tester, 10);
        case 'open panel':
          incidents.pages.add(
            () async => changes(window([incident('1', version: 2)])),
          );
          incidents.pendingRefreshes.add(() async => throw starting);
          await retryAfter(tester, 10);
        case 'stream':
          incidents.streams.last.addError(starting);
          await tester.pumpAndSettle();
      }
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Alert on node'), findsOneWidget);
      expect(account('ada@example.org', 'admin'), findsOneWidget);
      expect(find.text('This console does not have access'), findsNothing);
      expect(find.textContaining('server_starting'), findsNothing);

      session.failures.clear();
      await retryAfter(tester, place == 'check' ? 2 : 1);
      expect(find.text('Live'), findsOneWidget);
      expect(find.text('Alert on node'), findsOneWidget);
      expect(session.count('signOutDevice'), 0);
    });
  }

  testWidgets('two broken streams share one check before they reopen', (
    tester,
  ) async {
    session.who = ada;
    await reload(tester, '/alerts');
    final answer = session.hold('currentPerson');
    alerts.streams.single.addError(lostReply);
    incidents.streams.single.addError(lostReply);
    await tester.pumpAndSettle();
    await retryAfter(tester, 1);
    expect(session.count('currentPerson'), 2);
    expect((alerts.streams.length, incidents.streams.length), (1, 1));
    answer.complete();
    await tester.pumpAndSettle();
    expect(session.count('currentPerson'), 2);
    expect((alerts.streams.length, incidents.streams.length), (2, 2));
    expect(find.text('Live'), findsOneWidget);

    // Another tab may have signed in someone else in the meantime.
    session.who = person(
      'grace@example.org',
    ).copyWith(id: const Uuid().v4obj());
    await tester.enterText(find.byType(TextField), 'CPU');
    alerts.streams.last.addError(lostReply);
    await tester.pumpAndSettle();
    await retryAfter(tester, 1);
    expect(account('grace@example.org', 'viewer'), findsOneWidget);
    expect(find.text('Disk full'), findsOneWidget, reason: 'no old filter');
    expect(alerts.streams, hasLength(3), reason: 'only the new list opened');
  });

  for (final place in [
    'Alerts read',
    'Alerts stream',
    'Incidents read',
    'panel',
    'check after a broken stream',
  ]) {
    testWidgets('either list can end the session for both: $place', (
      tester,
    ) async {
      session
        ..who = ada
        ..stored = accepted();
      final browser = await reload(tester, '/alerts');
      await tab(tester, 'incidents');
      final late = Completer<FeedPage>();
      if (!place.startsWith('Alerts')) {
        alerts.pending = late;
        alerts.streams.single.add(FeedWakeUp());
        await tester.pump();
      }
      switch (place) {
        case 'Alerts read':
          alerts.failure = noSession;
          alerts.streams.single.add(FeedWakeUp());
        case 'Alerts stream':
          alerts.streams.single.addError(noSession);
        case 'Incidents read':
          incidents.pages.add(() async => throw noSession);
          await retryAfter(tester, 10);
        case 'panel':
          incidents.details.add(() async => throw noSession);
          await tester.tap(find.byKey(const ValueKey('incident-1')));
        case 'check after a broken stream':
          session.failures['currentPerson'] = noSession;
          incidents.streams.single.addError(lostReply);
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
          await retryAfter(tester, 1);
      }
      await tester.pumpAndSettle();

      Future<void> expectEnded() async {
        expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
        expect(find.text(signedOut), findsOneWidget);
        expect(find.byKey(const ValueKey('person')), findsNothing);
        expect(find.byKey(const ValueKey('incident-1')), findsNothing);
        expect(timers.timers.where((timer) => timer.isActive), isEmpty);
        expect((alerts.streams.length, incidents.streams.length), (1, 1));
        expect((alerts.snapshots, incidents.snapshots), (1, 1));
      }

      await expectEnded();
      expect(browser.value.uri.path, '/incidents');
      expect(session.stored, isNull);
      expect(session.count('signOutDevice'), 0);
      if (!late.isCompleted) {
        late.complete(page([alertView(9, summary: 'Late alert')]));
      }
      await browseTo(tester, browser, '/alerts');
      expect(find.text('Late alert'), findsNothing);
      await expectEnded();
    });
  }

  /// Makes the server answer both lists with the rights called [stamp].
  void rights(
    String stamp, {
    List<AlertView>? firing,
    List<ConsoleIncidentView>? open,
    int omitted = 0,
  }) {
    alerts.initial = AlertSnapshot(
      accessStamp: stamp,
      alerts: firing ?? alerts.initial.alerts,
      omittedCount: omitted,
      cursor: 'v1.$stamp.0',
    );
    incidents.initial = window(
      open ?? incidents.initial.rows,
      stamp: stamp,
      cursor: 'v1.$stamp.0',
    );
  }

  /// The next ten-second check of Alerts and of Incidents.
  var checks = <FakeTimer>[];

  /// Runs the ten-second check of [list], which needs no wake-up.
  Future<void> check(WidgetTester tester, String list) async {
    bool due(FakeTimer t) =>
        t.isActive && t.duration == const Duration(seconds: 10);
    if (checks.isEmpty || !checks.every(due)) {
      // Fresh lists start together, Alerts first.
      checks = [...timers.timers.where(due).take(2)];
    }
    final index = list == 'alerts' ? 0 : 1;
    final known = timers.timers.length;
    checks[index].fire();
    checks[index] = timers.timers.skip(known).firstWhere(due);
    await settle(tester);
  }

  Future<void> useTallWindow(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  (int, int) snapshots() => (alerts.snapshots, incidents.snapshots);
  final live = find.text('Live');

  testWidgets('SR3 A view ends or loses contact', (tester) async {
    for (final end in ['sign-out', 'denial', 'other rights', 'lost contact']) {
      session.who = ada;
      rights('1', firing: [alertView(1)], open: [incident('1')]);
      await reload(tester, '/incidents');
      incidents.streams.last.add(FeedWakeUp());
      await tester.pump();
      final waiting = timers.timers.last;
      expect(waiting.isActive, isTrue);
      final (alertReads, incidentReads) = snapshots();
      final feeds = incidents.feeds.length;
      switch (end) {
        case 'sign-out':
          await tester.tap(signOut);
        case 'denial':
          alerts.streams.last.addError(ServerpodClientForbidden());
        case 'other rights':
          rights('2');
          await check(tester, 'alerts');
        case _:
          incidents.streams.last.addError(lostReply);
          await tester.pumpAndSettle();
          await retryAfter(tester, 1);
      }
      await tester.pumpAndSettle();
      expect(waiting.isActive, isFalse, reason: end);
      // Fresh lists and a restored one read without a wait.
      expect(snapshots(), switch (end) {
        'other rights' => (alertReads + 1, incidentReads + 1),
        'lost contact' => (alertReads, incidentReads + 1),
        _ => (alertReads, incidentReads),
      }, reason: end);
      expect(incidents.feeds.length, feeds, reason: end);
    }
  });

  testWidgets('LV10 Old cursors cannot hide a grant', (tester) async {
    for (final path in ['/alerts', '/incidents']) {
      for (final reporter in ['alerts', 'incidents']) {
        final reason = '$reporter reports on $path';
        session.who = person('ada@example.org');
        rights('1', firing: [alertView(1)], open: [incident('1')]);
        final browser = await reload(tester, path);
        final before = snapshots();
        final people = session.count('currentPerson');
        alerts.cursors.clear();
        incidents.feeds.clear();

        // The team's work is older than both cursors, so no feed has it.
        session.who = person('ada@example.org', role: .incidentOperator);
        rights(
          '2',
          firing: [
            alertView(1),
            alertView(5, summary: 'Older team alert'),
          ],
          open: [incident('1'), incident('5')],
        );
        alerts.pages.add(
          page([alertView(8, summary: 'Refused reply')], stamp: '2'),
        );
        await check(tester, reporter);
        alerts.pages.clear();
        expect(
          [...alerts.cursors, ...incidents.feeds],
          ['v1.1.0'],
          reason: reason,
        );
        expect(snapshots(), (before.$1 + 1, before.$2 + 1), reason: reason);
        expect(session.count('currentPerson'), people + 1);
        expectList(tester, browser, path);
        expect(account('ada@example.org', 'operator'), findsOneWidget);
        expect(live, findsOneWidget);
        for (final (name, row) in [
          ('alerts', find.text('Older team alert')),
          ('incidents', find.byKey(const ValueKey('incident-5'))),
        ]) {
          await tab(tester, name);
          expect(row, findsOneWidget, reason: reason);
        }
        expect(find.text('Refused reply'), findsNothing);

        // A team role may change what is allowed without changing a row.
        rights('3');
        await check(tester, reporter);
        expect(snapshots(), (before.$1 + 2, before.$2 + 2), reason: reason);

        // A partial Alerts list reads snapshots, which carry the stamp too.
        rights('4', omitted: 3);
        await check(tester, reporter);
        rights('5');
        await check(tester, 'alerts');
        // The refused snapshot of the old list counts as well.
        expect(snapshots(), (before.$1 + 5, before.$2 + 4), reason: reason);
        for (final list in ['alerts', 'incidents']) {
          await check(tester, list);
        }
        expect(alerts.cursors.last, 'v1.5.0');
        expect(incidents.feeds.last, 'v1.5.0');
        expect(snapshots(), (before.$1 + 5, before.$2 + 4), reason: reason);
      }
    }
  });

  testWidgets('LV11 No frozen exception', (tester) async {
    await useTallWindow(tester);
    final semantics = tester.ensureSemantics();
    const twin = '00000000-0000-0000-0000-6fc248fa0183';
    final stays = incident('1');
    rights(
      '1',
      firing: [
        alertView(1),
        alertView(2, summary: 'CPU high'),
      ],
      open: [stays, incident('2'), incident('3')],
    );
    alerts.initial.alerts.last.sourceInstance = twin;
    final browser = await reload(tester, '/alerts');
    expect(find.textContaining('6fc248fa0183'), findsWidgets);
    await tester.enterText(find.byType(TextField), 'CPU');
    await tester.pumpAndSettle();
    expect(find.text('Disk full'), findsNothing);

    await tab(tester, 'incidents');
    incidents.details.addAll([
      () async => members([member('10', summary: 'Alert in 1')]),
      () async => members([member('20', summary: 'Alert in 2')]),
      () async => throw ServerpodClientInternalServerError(),
    ]);
    for (final id in ['1', '2', '3']) {
      final row = find.byKey(ValueKey('incident-$id'));
      if (row.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          row,
          100,
          scrollable: find
              .descendant(
                of: find.byType(IncidentListPage),
                matching: find.byType(Scrollable),
              )
              .first,
        );
      }
      await tester.ensureVisible(row);
      await tester.pump();
      await tester.tap(row);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const ValueKey('incident-3')));
    await tester.pumpAndSettle();

    // With the same rights, a row that leaves the 500 keeps its open details.
    rights('1', open: [incident('4'), stays, incident('3')]);
    await check(tester, 'incidents');
    expect(find.textContaining('no longer in this list'), findsOneWidget);
    expect(find.text('Alert in 2'), findsOneWidget);
    expect(find.text('Show changes'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final focus = FocusManager.instance.primaryFocus!;
    expect(focus.context, isNotNull);
    final speech = timers.timers.lastWhere((t) => t.isActive);
    expect(speech.duration, const Duration(seconds: 10));

    final old = [...timers.timers.where((t) => t.isActive)];
    final requests = incidents.requests.length;
    rights('2', firing: [alertView(1)], open: [stays]);
    final firing = alerts.pendingSnapshot = Completer<AlertSnapshot>();
    final open = Completer<ConsoleIncidentSnapshot>();
    incidents.nextSnapshot = () => open.future;
    await check(tester, 'alerts');

    void expectNothingOld(String when) {
      final shown = [
        for (final text in tester.widgetList<RichText>(find.byType(RichText)))
          text.text.toPlainText(),
        tester.binding.renderViews.single.debugSemantics!.toStringDeep(),
      ].join('\n');
      for (final word in [
        'Alert in',
        'CPU',
        'host-2',
        'host-3',
        'host-4',
        'no longer among',
        'Show changes',
        'new incident',
        '6fc248fa0183',
      ]) {
        expect(shown, isNot(contains(word)), reason: when);
      }
      expect(find.byKey(const ValueKey('sign-in-card')), findsNothing);
      expect(account('ada@example.org', 'viewer'), findsOneWidget);
    }

    expectList(tester, browser, '/incidents');
    expect(focus.context?.mounted, isNot(true), reason: 'focused row');
    expect(old.where((t) => t.isActive), isEmpty);
    expect(speech.isActive, isFalse, reason: 'queued speech');
    for (final name in ['alerts', 'incidents']) {
      await tab(tester, name);
      expectNothingOld('$name before loading');
      expect(find.text('Disk full'), findsNothing);
      expect(find.textContaining('host-'), findsNothing);
      expect(find.text('Connecting'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(ValueKey('tab-$name')),
          matching: find.textContaining(RegExp(r'\d')),
        ),
        findsNothing,
      );
    }

    firing.complete(alerts.initial);
    open.complete(incidents.initial);
    await tester.pumpAndSettle();
    expectNothingOld('with the new list');
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
    expect(incidents.requests, hasLength(requests), reason: 'closed');
    await tab(tester, 'alerts');
    expectNothingOld('on the other tab');
    expect(find.text('Disk full'), findsOneWidget, reason: 'no old filter');
    semantics.dispose();
  });

  testWidgets('LV12 Late replies, refusals and a lost identity check', (
    tester,
  ) async {
    final denied = ConsoleAccessDeniedException(message: 'no longer allowed');
    final outcomes = <String, Object?>{
      'success': null,
      'no session': noSession,
      'denied': denied,
      'lost': lostReply,
      'busy': IncidentConsoleException(code: 'console_read_busy'),
    };
    void finish<T>(Completer<T> call, T value, Object? error) =>
        error == null ? call.complete(value) : call.completeError(error);

    for (final late in ['feed', 'snapshot', 'members', 'refresh', 'check']) {
      for (final MapEntry(key: name, value: error) in outcomes.entries) {
        final reason = '$late: $name';
        session.who = ada;
        rights(
          '1',
          firing: [alertView(1)],
          open: [incident('1')],
          omitted: late == 'snapshot' ? 1 : 0,
        );
        await reload(tester, '/incidents');

        // One call of the old lists stays open while the other list reports.
        late void Function() answer;
        final reporter = switch (late) {
          'feed' || 'snapshot' || 'check' => 'incidents',
          _ => 'alerts',
        };
        switch (late) {
          case 'feed':
            final call = alerts.pending = Completer<FeedPage>();
            final old = page([alertView(9, summary: 'Late')], stamp: '3');
            answer = () => finish(call, old, error);
            await check(tester, 'alerts');
          case 'snapshot':
            final call = alerts.pendingSnapshot = Completer<AlertSnapshot>();
            final old = alerts.initial.copyWith(
              accessStamp: '3',
              alerts: [alertView(9, summary: 'Late')],
            );
            answer = () => finish(call, old, error);
            await check(tester, 'alerts');
          case 'members':
            final call = Completer<ConsoleIncidentMembers>();
            incidents.details.add(() => call.future);
            await tester.tap(find.byKey(const ValueKey('incident-1')));
            final old = members([member('10', summary: 'Late')]);
            answer = () => finish(call, old, error);
          case 'refresh':
            incidents.details.add(() async => members([member('10')]));
            await tester.tap(find.byKey(const ValueKey('incident-1')));
            await tester.pumpAndSettle();
            final call = Completer<ConsoleIncidentMemberRefresh>();
            incidents.pendingRefreshes.add(() => call.future);
            await check(tester, 'incidents');
            final old = ConsoleIncidentMemberRefresh(
              rows: [member('10', summary: 'Late')],
            );
            answer = () => finish(call, old, error);
          case 'check':
            if (error != null) session.failures['currentPerson'] = error;
            final call = session.hold('currentPerson');
            answer = call.complete;
            alerts.streams.last.addError(lostReply);
            await settle(tester);
            await retryAfter(tester, 1);
            session.failures.clear();
        }
        await settle(tester);
        final before = snapshots();
        final people = session.count('currentPerson');
        final streams = (alerts.streams.length, incidents.streams.length);
        alerts
          ..pending = null
          ..pendingSnapshot = null;
        rights('2', firing: [alertView(2, summary: 'New rights')]);
        await check(tester, reporter);
        void expectFresh() {
          expect(snapshots(), (before.$1 + 1, before.$2 + 1), reason: reason);
          expect(session.count('currentPerson'), people + 1, reason: reason);
          expect(
            (alerts.streams.length, incidents.streams.length),
            (streams.$1 + 1, streams.$2 + 1),
            reason: reason,
          );
          expect(live, findsOneWidget, reason: reason);
          expect(account('ada@example.org', 'admin'), findsOneWidget);
          expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
          expect(find.text('Late'), findsNothing, reason: reason);
        }

        expectFresh();
        answer();
        await tester.pumpAndSettle();
        expectFresh();
        await tab(tester, 'alerts');
        expect(find.text('New rights'), findsOneWidget, reason: reason);
        expect(find.text('Late'), findsNothing, reason: reason);
      }
    }

    // The new lists load while the header still waits for its own answer.
    for (final outcome in ['lost', 'refused', 'another person', 'obsolete']) {
      session.who = ada;
      rights('1', firing: [alertView(1)], open: [incident('1')]);
      final browser = await reload(tester, '/incidents');
      final before = snapshots();
      session.who = person('ada@example.org');
      session.failures.addAll({
        if (outcome == 'lost') 'currentPerson': lostReply,
        if (outcome case 'refused' || 'obsolete') 'currentPerson': noSession,
      });
      if (outcome == 'another person') {
        session.who = person(
          'grace@example.org',
        ).copyWith(id: const Uuid().v4obj());
      }
      final answer = session.hold('currentPerson');
      rights('2');
      await check(tester, 'incidents');
      expect(snapshots(), (before.$1 + 1, before.$2 + 1));
      expect(live, findsOneWidget);
      expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
      expect(account('ada@example.org', 'admin'), findsOneWidget);
      session.failures.clear();
      if (outcome == 'obsolete') {
        rights('3');
        await check(tester, 'alerts');
        expect(account('ada@example.org', 'viewer'), findsOneWidget);
      }
      answer.complete();
      await tester.pumpAndSettle();
      if (outcome == 'refused') {
        expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
        expect(find.byKey(const ValueKey('incident-1')), findsNothing);
        expect(timers.timers.where((t) => t.isActive), isEmpty);
        continue;
      }
      expectList(tester, browser, '/incidents');
      expect(find.text(unknownPerson), findsNothing);
      expect(live, findsOneWidget);
      expect(
        switch (outcome) {
          'lost' => account('ada@example.org', 'admin'),
          'another person' => account('grace@example.org', 'viewer'),
          _ => account('ada@example.org', 'viewer'),
        },
        findsOneWidget,
      );
      final replaced = outcome == 'lost' ? 1 : 2;
      expect(snapshots(), (before.$1 + replaced, before.$2 + replaced));
      if (outcome != 'lost') continue;

      // The new lists still obey a refusal, and it clears both.
      alerts.failure = denied;
      await check(tester, 'alerts');
      expect(find.text('This console does not have access'), findsOneWidget);
      expect(find.byKey(const ValueKey('incident-1')), findsNothing);
      expect(timers.timers.where((t) => t.isActive), isEmpty);
      alerts.failure = null;
    }
  });

  testWidgets('LV13 Reconnect after a change', (tester) async {
    await useTallWindow(tester);
    for (final ending in [
      'short outage',
      'same rights',
      'other rights',
      'ended session',
    ]) {
      for (final path in ['/alerts', '/incidents']) {
        final reason = '$ending on $path';
        session.who = ada;
        rights('1', firing: [alertView(1)], open: [incident('1')]);
        final browser = await reload(tester, '/incidents');
        incidents.details.add(() async => members([member('10')]));
        await tester.tap(find.byKey(const ValueKey('incident-1')));
        await tester.pumpAndSettle();
        await browseTo(tester, browser, path);
        final row = path == '/alerts'
            ? find.text('Disk full')
            : find.text('Alert on node');
        final before = snapshots();
        final refreshes = incidents.refreshes.length;
        alerts.cursors.clear();

        session.failures['currentPerson'] = lostReply;
        alerts.streams.last.addError(lostReply);
        incidents.streams.last.addError(lostReply);
        await tester.pumpAndSettle();
        // The waits add up to more than a minute, except in a short outage.
        for (final seconds in [
          1,
          if (ending != 'short outage') ...[2, 4, 10, 10, 10, 10, 10, 10],
        ]) {
          expect(find.text('Offline'), findsOneWidget, reason: reason);
          expect(
            find.textContaining('This is the list as of'),
            findsOneWidget,
            reason: reason,
          );
          expect(row, findsOneWidget, reason: reason);
          await retryAfter(tester, seconds);
        }
        expect(snapshots(), before);
        expect(alerts.cursors, isEmpty);

        session.failures.clear();
        final firing = Completer<AlertSnapshot>();
        final open = Completer<ConsoleIncidentSnapshot>();
        if (ending == 'ended session') session.who = null;
        if (ending == 'other rights') {
          session.who = person('ada@example.org');
          rights('2', firing: [], open: []);
          // Only the old Incidents list gets its answer.
          alerts.pendingSnapshot = firing;
          var recovered = false;
          incidents.nextSnapshot = () async {
            if (recovered) return open.future;
            recovered = true;
            return incidents.initial;
          };
        }
        await retryAfter(tester, ending == 'short outage' ? 2 : 10);
        switch (ending) {
          case 'short outage' || 'same rights':
            // A long outage makes a full Alerts snapshot due.
            final due = ending == 'same rights';
            expect(live, findsOneWidget, reason: reason);
            expect(row, findsOneWidget, reason: reason);
            expect(alerts.cursors, due ? isEmpty : ['v1.1.0'], reason: reason);
            expect(snapshots(), (
              before.$1 + (due ? 1 : 0),
              before.$2 + 1,
            ), reason: reason);
            expect(incidents.refreshes.length, refreshes + 1, reason: reason);
          case 'other rights':
            expect(live, findsNothing, reason: reason);
            expect(row, findsNothing, reason: reason);
            expect(find.text('Connecting'), findsOneWidget);
            firing.complete(alerts.initial);
            open.complete(incidents.initial);
            await tester.pumpAndSettle();
            expect(live, findsOneWidget, reason: reason);
            expect(row, findsNothing, reason: reason);
            expect(account('ada@example.org', 'viewer'), findsOneWidget);
            alerts.pendingSnapshot = null;
            incidents.nextSnapshot = null;
          case 'ended session':
            expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
            expect(row, findsNothing);
            expect(snapshots(), before);
        }
      }
    }
  });

  ConsoleIncidentQuery choices({
    ConsoleIncidentStatus status = .all,
    ConsoleIncidentSeverity severity = .any,
    ConsoleIncidentSort sort = .severity,
    String? q,
    String? from,
    String? until,
    ConsoleIncidentGroup? group,
    String? team,
    String? owner,
    String? rule,
    String? source,
  }) => ConsoleIncidentQuery(
    status: status,
    severity: severity,
    sort: sort,
    q: q,
    from: from,
    until: until,
    group: group,
    team: team,
    owner: owner,
    rule: rule,
    source: source,
  );

  /// Records what the console asks the browser to do with its history.
  List<(String, bool)> recordHistory(WidgetTester tester, String path) {
    final reports = <(String, bool)>[];
    tester.platformDispatcher.defaultRouteNameTestValue = path;
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.navigation, (call) async {
      if (call.method == 'routeInformationUpdated') {
        final arguments = call.arguments as Map<Object?, Object?>;
        reports.add((
          arguments['uri']! as String,
          arguments['replace']! as bool,
        ));
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.navigation, null),
    );
    return reports;
  }

  const badLink = 'This link does not work';

  /// The number behind [list] in the navigation, if it shows one.
  Finder navigationCount(String list) => find.descendant(
    of: find.byKey(ValueKey('tab-$list')),
    matching: find.textContaining(RegExp(r'\d')),
  );

  /// Enters the code for the person that the server then knows.
  Future<void> enterAs(WidgetTester tester, CurrentPerson who) async {
    await typeInto(tester, signInAddress, who.email);
    await press(tester, 'Send me a code');
    await typeInto(tester, 'Code', '123456');
    session.who = who;
    await press(tester, 'Sign in');
  }

  testWidgets('IQ5 Canonical address', (tester) async {
    // The square test font needs more room than the real one.
    tester.view.physicalSize = const Size(1600, 900);
    for (final (path, query, link) in [
      ('/', choices(), '/incidents'),
      ('/incidents', choices(), '/incidents'),
      ('/incidents?sort=sev&st=all', choices(), '/incidents'),
      (
        '/?sort=new&severity=error&st=open',
        choices(status: .open, severity: .error, sort: .newest),
        '/incidents?st=open&severity=error&sort=new',
      ),
      (
        '/incidents?sort=chg&severity=warning',
        choices(severity: .warning, sort: .changed),
        '/incidents?severity=warning&sort=chg',
      ),
      (
        '/incidents?severity=critical#here',
        choices(severity: .critical),
        '/incidents?severity=critical',
      ),
      (
        '/incidents?%73t=ended&sort=new',
        choices(status: .ended, sort: .newest),
        '/incidents?st=ended&sort=new',
      ),
    ]) {
      final ended = query.status == ConsoleIncidentStatus.ended;
      incidents.initial = window(
        [incident('1', status: ended ? 'resolved' : 'open')],
        matchedOpen: ended ? 0 : 1,
        matchedEnded: ended ? 1 : 0,
      );
      final reports = recordHistory(tester, path);
      final before = incidents.queries.length;
      final browser = await reload(tester, path);
      expect(incidents.queries.skip(before), [query], reason: path);
      expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
      // One Back leaves, because the console adds no entry of its own.
      final received = '${Uri.parse(path)}';
      expect(reports.toSet(), {(received, true)});

      await browseTo(tester, browser, '/alerts');
      await browseTo(tester, browser, path);
      expect(browser.value.uri, Uri.parse(path));
      expect(reports.last, (received, true));

      await tab(tester, 'alerts');
      reports.clear();
      await tab(tester, 'incidents');
      expect(browser.value.uri, Uri.parse(link), reason: path);
      expect(reports.where((report) => !report.$2), [(link, false)]);
      expect(incidents.queries.skip(before), [query], reason: 'same choices');
    }
  });

  /// Loads the shipped font, because a range must fit beside the search.
  Future<void> useRealFont(WidgetTester tester) => tester.runAsync(() async {
    await (FontLoader('Atkinson Hyperlegible Next')..addFont(
          rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'),
        ))
        .load();
  });

  testWidgets('SG1 A link keeps its meaning', (tester) async {
    await useRealFont(tester);
    incidents.initial = window(
      [incident('1')],
      matchedOpen: 1,
      matchedEnded: 0,
      reasons: {},
    );
    const received =
        '/?q=%20Disk%25_%20&from=2026-12-30T14%3A10%3A00%2B01%3A00&sort=sev';
    const chosen =
        '/incidents?st=open&q=Disk%25_&from=2026-12-30T13%3A10%3A00Z';
    final reports = recordHistory(tester, received);
    final browser = await reload(tester, received);
    final query = choices(q: 'Disk%_', from: '2026-12-30T13:10:00Z');
    expect(incidents.queries, [query]);
    expect(reports.toSet(), {(received, true)});
    await tester.tap(find.bySemanticsLabel(RegExp('^Status: ')));
    await tester.pumpAndSettle();
    reports.clear();
    await tester.tap(find.byType(MenuItemButton).at(1));
    await tester.pumpAndSettle();
    expect(reports, [(chosen, false)]);
    for (final (path, wanted) in [
      (received, query),
      (chosen, query.copyWith(status: .open)),
    ]) {
      await browseTo(tester, browser, path);
      expect(browser.value.uri, Uri.parse(path));
      expect(reports.last, (path, true));
      expect(incidents.queries.last, wanted);
    }
    // The same choices in another spelling are no reason to read again.
    final reads = incidents.queries.length;
    const other = '/incidents?from=2026-12-30T13:10:00.0Z&q=Disk%25_&st=open';
    await browseTo(tester, browser, other);
    expect(browser.value.uri, Uri.parse(other));
    expect(reports.where((report) => !report.$2), hasLength(1));
    expect(incidents.queries.length, reads);
  });

  testWidgets('SG1-G Grouped links and bad choices', (tester) async {
    await useRealFont(tester);
    for (final (path, query, link) in [
      ('/incidents?group=none', choices(), '/incidents'),
      ('/?group=team', choices(group: .team), '/incidents?group=team'),
      (
        '/incidents?%67roup=rule&sort=sev&st=all',
        choices(group: .rule),
        '/incidents?group=rule',
      ),
      (
        '/incidents?group=owner&until=2026-12-30T14%3A10%3A00%2B01%3A00'
            '&q=%20disk%20&sort=new&severity=error&st=open',
        choices(
          status: .open,
          severity: .error,
          sort: .newest,
          q: 'disk',
          until: '2026-12-30T13:10:00Z',
          group: .owner,
        ),
        '/incidents?st=open&severity=error&sort=new&q=disk'
            '&until=2026-12-30T13%3A10%3A00Z&group=owner',
      ),
      // A group stays in the link while only ended incidents show.
      (
        '/incidents?group=team&st=ended',
        choices(status: .ended, group: .team),
        '/incidents?st=ended&group=team',
      ),
    ]) {
      final open = query.status != .ended;
      incidents.initial = window(
        [incident('1', status: open ? 'open' : 'resolved')],
        matchedOpen: open ? 1 : 0,
        matchedEnded: open ? 0 : 1,
        reasons: {},
        groupCounts: query.group == null ? null : {if (open) '1': 1},
      );
      // The choices last through the sign-in, and nothing reads before it.
      session.who = null;
      final reports = recordHistory(tester, path);
      final before = incidents.queries.length;
      final browser = await reload(tester, path);
      expect(incidents.queries.length, before, reason: path);
      await enterAs(tester, ada);
      await tester.pumpAndSettle();
      expect(incidents.queries.skip(before), [query], reason: path);
      expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
      expect(reports.toSet(), {('${Uri.parse(path)}', true)});
      await tab(tester, 'alerts');
      await tab(tester, 'incidents');
      expect('${browser.value.uri}', link, reason: path);
      expect(incidents.queries.skip(before), [query], reason: 'same choices');

      // Back shows the received spelling and the same list again.
      await browseTo(tester, browser, path);
      expect(browser.value.uri, Uri.parse(path));
      expect(incidents.queries.skip(before), [query], reason: 'same choices');
      await browseTo(tester, browser, '/incidents?group=other');
      expect(textFocused(tester, badLink), isTrue, reason: path);
      expect(find.byType(IncidentListPage), findsNothing);
      await browseTo(tester, browser, path);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
      expect(incidents.queries.last, query, reason: path);
    }
  });

  testWidgets('NF1 Share exact identities', (tester) async {
    await useRealFont(tester);
    const id = '0190a6f0-1111-7000-8000-00000000000a';
    const every =
        '/?source=$id&rule=Disk.full_1-a&owner=$id&team=key%3Astorage'
        '&group=rule&from=2026-12-30T14%3A10%3A00%2B01%3A00&q=disk';
    for (final (path, query, link) in [
      (
        '/?team=key%3Astorage&group=rule&owner=free',
        choices(group: .rule, team: 'key:storage', owner: 'free'),
        '/incidents?st=open&group=rule&team=key%3Astorage&owner=free',
      ),
      (
        '/incidents?%74eam=mine&owner=me',
        choices(team: 'mine', owner: 'me'),
        '/incidents?st=open&team=mine&owner=me',
      ),
      (
        '/incidents?team=none&sort=sev&group=none',
        choices(team: 'none'),
        '/incidents?st=open&team=none',
      ),
      for (final key in ['mine', 'none', 'key:', ' A b:C+d ', 'Zoë', '٣' * 128])
        (
          '/incidents?team=key:${Uri.encodeQueryComponent(key)}',
          choices(team: 'key:$key'),
          '/incidents?st=open&team=key%3A${Uri.encodeQueryComponent(key)}',
        ),
      (
        every,
        choices(
          q: 'disk',
          from: '2026-12-30T13:10:00Z',
          group: .rule,
          team: 'key:storage',
          owner: id,
          rule: 'Disk.full_1-a',
          source: id,
        ),
        '/incidents?st=open&q=disk&from=2026-12-30T13%3A10%3A00Z&group=rule'
            '&team=key%3Astorage&owner=$id&rule=Disk.full_1-a&source=$id',
      ),
    ]) {
      // Nothing the link names exists any more, and the list still obeys it.
      incidents.initial = window(
        [incident('1')],
        matchedOpen: 1,
        matchedEnded: 0,
        reasons: {},
        groupCounts: query.group == null ? null : {'1': 1},
        names: [],
      );
      session.who = null;
      final reports = recordHistory(tester, path);
      final before = incidents.queries.length;
      final browser = await reload(tester, path);
      expect(incidents.queries.length, before, reason: path);
      await enterAs(tester, ada);
      await tester.pumpAndSettle();
      expect(incidents.queries.skip(before), [query], reason: path);
      expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
      expect(reports.toSet(), {('${Uri.parse(path)}', true)});

      await tester.tap(find.bySemanticsLabel(RegExp('^Status: ')));
      await tester.pumpAndSettle();
      reports.clear();
      await tester.tap(find.byType(MenuItemButton).at(1));
      await tester.pumpAndSettle();
      expect(reports, [(link, false)]);
      final open = query.copyWith(status: .open);
      expect(incidents.queries.last, open, reason: path);
      await tab(tester, 'alerts');
      await tab(tester, 'incidents');
      expect('${browser.value.uri}', link);
      for (final (path, wanted) in [(path, query), (link, open)]) {
        await browseTo(tester, browser, path);
        expect(browser.value.uri, Uri.parse(path));
        expect(incidents.queries.last, wanted, reason: path);
      }
    }
  });

  test('SG1 The server and the console read text and times alike', () {
    final cases =
        jsonDecode(
              File(
                '../correlia_server/test/fixtures/incident_search.json',
              ).readAsStringSync(),
            )
            as Map<String, Object?>;
    Iterable<Map<String, Object?>> rows(String name) =>
        (cases[name]! as List<Object?>).cast();
    IncidentLink? read(Map<String, Object?> terms) => readIncidentLink(
      Uri(path: '/incidents', queryParameters: terms.cast<String, String>()),
    );
    for (final row in rows('text')) {
      final raw = '${row['raw']}' * (row['times'] as int? ?? 1);
      final text = raw.trim();
      final wanted = row['text'] == null ? null : text;
      expect(
        text.isEmpty || searchFault(text) != null ? null : text,
        wanted,
        reason: jsonEncode(raw),
      );
      if (wanted != null) expect(read({'q': raw})!.query.q, wanted);
    }
    for (final MapEntry(key: raw, value: utc) in {
      for (final row in rows('times')) row['raw']: row['utc'],
    }.entries) {
      for (final field in ['from', 'until']) {
        final (:query, :valid) = read({field: raw})!;
        expect(valid, utc != null, reason: '$raw');
        expect(field == 'from' ? query.from : query.until, utc ?? raw);
      }
    }
    for (final row in rows('ranges')) {
      final link = read({'from': row['from'], 'until': row['until']})!;
      expect(link.valid, row['valid'], reason: '$row');
    }
  });

  /// The text in the field that speech calls [name].
  String typed(WidgetTester tester, String name) => tester
      .widget<TextField>(
        find.descendant(
          of: spokenField(name),
          matching: find.byType(TextField),
        ),
      )
      .controller!
      .text;
  Future<void> enter(WidgetTester tester, String name, String text) async {
    await tester.enterText(
      find.descendant(of: spokenField(name), matching: find.byType(TextField)),
      text,
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapOn(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Finder openingButton() => find.bySemanticsLabel(RegExp('^Opening time: '));
  final reader = DateTime.utc(2026, 12, 30, 14, 20);

  /// Whether the button [label] marks something that is not applied.
  bool solid(WidgetTester tester, String label) =>
      tester
          .widget<ButtonStyleButton>(signInButton(label))
          .style!
          .backgroundColor!
          .resolve({}) ==
      ConsoleColors.of(tester.element(signInButton(label))).action;

  testWidgets('SG14 A broken time link', (tester) async {
    await useRealFont(tester);
    const title = 'This link has a wrong opening time';
    const path = '/incidents?st=open&q=disk&from=2026-12-30T14:10';
    session.who = null;
    final reports = recordHistory(tester, path);
    final browser = await reload(tester, path);
    await enterAs(tester, ada);
    void expectCorrection() {
      expect(find.text(title), findsOneWidget);
      expect(find.byType(IncidentListPage), findsNothing);
      expect(navigationCount('incidents'), findsNothing);
      expect(find.text('Live'), findsOneWidget);
      expect(browser.value.uri, Uri.parse(path));
    }

    expectCorrection();
    incidents.streams.last.add(FeedWakeUp());
    timers.fireSafety();
    await settle(tester);
    expect(incidents.queries, isEmpty);
    expect(reports.toSet(), {(path, true)});
    await tab(tester, 'alerts');
    await browseTo(tester, browser, path);
    expectCorrection();
    // The whole list also drops what was typed into the other field.
    await enter(tester, 'Before', '14:10');
    await press(tester, 'Show all incidents');
    expect(incidents.queries, [choices()]);
    expect(find.textContaining('not applied yet'), findsNothing);
    await browseTo(tester, browser, path);
    expectCorrection();
    expect(reports.where((report) => !report.$2), hasLength(2));

    // A correction keeps the other choices, and Back shows the error once.
    final kept = choices(status: .open, q: 'disk');
    await enter(tester, 'From', '2026-12-30 14:10');
    await press(tester, 'Apply');
    await tester.pumpAndSettle();
    final corrected = kept.copyWith(from: '2026-12-30T13:10:00Z');
    expect(incidents.queries.last, corrected);
    expect(find.text(title), findsNothing);
    expect(find.byType(IncidentListPage), findsOneWidget);
    await browseTo(tester, browser, path);
    await tester.pumpAndSettle();
    expectCorrection();
    await press(tester, 'Clear filters');
    await tester.pumpAndSettle();
    expect(incidents.queries.last, choices());
    expect(find.byType(IncidentListPage), findsOneWidget);

    // From here to a link that cannot be read at all, its heading gets focus.
    await browseTo(tester, browser, path);
    await browseTo(tester, browser, '/incidents?group=other');
    await tester.pumpAndSettle();
    expect(textFocused(tester, badLink), isTrue);
  });

  testWidgets('SG14 the correction page at both sides of the fold', (
    tester,
  ) async {
    await useRealFont(tester);
    final semantics = tester.ensureSemantics();
    for (final (width, terms, field, error) in [
      (390.0, 'from=2026-12-30T14:10', 'From', 'Enter a real date and time'),
      (1280.0, 'until=soon', 'Before', 'Enter a real date and time'),
      (
        390.0,
        'from=2026-12-30T14:10:00Z&until=2026-12-30T14:10:00Z',
        'Before',
        'Before must be later than From.',
      ),
    ]) {
      tester.view.physicalSize = Size(width, 1200);
      await reload(tester, '/incidents?st=open&$terms');
      expect(focusedField(tester, field), isTrue, reason: terms);
      expect(find.textContaining(error), findsWidgets, reason: terms);
      expect(
        find.textContaining('Correct it and press Apply'),
        findsOneWidget,
      );
      for (final name in ['Status', 'Severity', 'Order']) {
        expect(
          tester.getSemantics(find.bySemanticsLabel(RegExp('^$name: '))),
          isSemantics(hasEnabledState: true, isEnabled: false),
          reason: '$terms $name',
        );
      }
      expect(
        tester.widget<ButtonStyleButton>(signInButton('Search')).enabled,
        isFalse,
      );
      for (final name in ['Apply', 'Clear filters', 'Show all incidents']) {
        expect(
          tester.widget<ButtonStyleButton>(signInButton(name)).enabled,
          isTrue,
        );
      }
      if (width == 390) {
        for (final _ in ['times', 'Filters']) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(spokenField(field), findsNothing);
        }
        expect(find.text('Correct the opening time'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      expect(incidents.queries, isEmpty);
    }
    semantics.dispose();
  });

  testWidgets('SG18 Busy, offline and lost access', (tester) async {
    await useRealFont(tester);
    incidents.initial = window(
      [incident('1')],
      matchedOpen: 1,
      matchedEnded: 0,
      reasons: {},
    );
    final browser = await start(
      tester,
      path: '/incidents',
      clock: () => reader,
    );
    await tester.pumpAndSettle();

    // A first answer that fails leaves only the button to mark a draft.
    incidents.nextSnapshot = () async => throw StateError('slow');
    await enter(tester, 'Search incidents', 'disk');
    await press(tester, 'Search');
    await tester.pumpAndSettle();
    expect(find.text('Error'), findsOneWidget);
    expect(find.byKey(const ValueKey('incident-1')), findsNothing);
    await enter(tester, 'Search incidents', 'db');
    expect(solid(tester, 'Search'), isTrue);
    expect(find.textContaining('not applied yet'), findsNothing);
    incidents.nextSnapshot = null;
    await press(tester, 'Try now');
    await tester.pumpAndSettle();
    expect(incidents.queries.last, choices(q: 'disk'));
    expect(
      find.textContaining('Search is not applied yet.', findRichText: true),
      findsOneWidget,
    );

    // Other rights drop the drafts, but not the address.
    incidents.initial = incidents.initial.copyWith(accessStamp: 'b');
    alerts.initial = alerts.initial.copyWith(accessStamp: 'b');
    await check(tester, 'incidents');
    await tester.pumpAndSettle();
    expect(typed(tester, 'Search incidents'), 'disk');
    expect(find.textContaining('not applied yet'), findsNothing);
    expect(incidents.queries.last, choices(q: 'disk'));
    expect(browser!.value.uri, Uri.parse('/incidents?q=disk'));

    // A change while offline waits for the identity check.
    for (final list in [alerts.streams, incidents.streams]) {
      list.last.addError(TimeoutException('transport gone'));
    }
    await settle(tester);
    expect(find.text('Offline'), findsOneWidget);
    final reads = incidents.queries.length;
    await enter(tester, 'Search incidents', 'offline');
    expect(
      find.textContaining('Search is not applied yet.', findRichText: true),
      findsOneWidget,
    );
    await press(tester, 'Search');
    await tester.pumpAndSettle();
    expect(browser.value.uri, Uri.parse('/incidents?q=offline'));
    expect(find.byKey(const ValueKey('incident-1')), findsNothing);
    expect(incidents.queries.length, reads);
    await retryAfter(tester, 1);
    expect(incidents.queries.skip(reads).toSet(), {choices(q: 'offline')});
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);

    // A busy server is not an error. The search goes on after the wait.
    incidents.nextSnapshot = () async =>
        throw IncidentConsoleException(code: 'console_read_busy');
    await enter(tester, 'Search incidents', 'busy');
    await press(tester, 'Search');
    await tester.pumpAndSettle();
    expect(find.text('Loading incidents'), findsOneWidget);
    expect(find.text('Error'), findsNothing);
    incidents
      ..nextSnapshot = null
      ..initial = incidents.initial.copyWith(summaryMatches: {'1': true});
    timers.fireLatest();
    await tester.pumpAndSettle();
    expect(incidents.queries.last, choices(q: 'busy'));
    expect(find.text('Found in a current alert'), findsOneWidget);

    // Signing out keeps the address and nothing that the search found.
    final late = Completer<ConsoleIncidentSnapshot>();
    incidents.nextSnapshot = () => late.future;
    await enter(tester, 'Search incidents', 'late');
    await press(tester, 'Search');
    await tester.tap(signOut);
    await tester.pumpAndSettle();
    late.complete(incidents.initial);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('incident-1')), findsNothing);
    expect(find.textContaining('Found in'), findsNothing);
    expect(browser.value.uri, Uri.parse('/incidents?q=late'));
  });

  testWidgets('SG18-G Recovery and replacement', (tester) async {
    await useRealFont(tester);
    ConsoleIncidentView of(String id, String? team, String? name) =>
        incident(id).copyWith(teamKey: team, teamName: name);
    final rest = [
      of('1041', 'net', 'Network'),
      of('1039', null, null),
      of('1037', null, null),
    ];
    ConsoleIncidentSnapshot answer(
      List<ConsoleIncidentView> rows, {
      String stamp = 'a',
    }) => window(
      rows,
      matchedOpen: rows.length,
      matchedEnded: 0,
      reasons: {},
      groupCounts: {for (final row in rows) row.id: 1},
      stamp: stamp,
    );
    final all = answer([of('1042', 'storage', 'Storage'), ...rest]);
    incidents.initial = all;
    const path = '/incidents?group=team';
    final browser = await start(tester, path: path, clock: () => reader);
    await tester.pumpAndSettle();
    final headings = find.byType(IncidentGroupHeading);
    expect(headings, findsNWidgets(3));
    Future<void> disconnect() async {
      for (final list in [alerts.streams, incidents.streams]) {
        list.last.addError(TimeoutException('transport gone'));
      }
      await settle(tester);
      expect(find.text('Offline'), findsOneWidget);
    }

    // Unchanged choices keep the headings until the answer after the check.
    await disconnect();
    expect(headings, findsNWidgets(3));
    await retryAfter(tester, 1);
    expect(find.text('Live'), findsOneWidget);
    expect(headings, findsNWidgets(3));

    // Another choice clears them at once and reads only after the check.
    await disconnect();
    var reads = incidents.queries.length;
    for (final index in [2, 3]) {
      await tapOn(tester, find.bySemanticsLabel(RegExp('^Group: ')));
      await tapOn(tester, find.byType(MenuItemButton).at(index));
      expect(headings, findsNothing);
    }
    expect('${browser!.value.uri}', '/incidents?group=owner');
    expect(incidents.queries.length, reads);
    await retryAfter(tester, 1);
    expect(incidents.queries.skip(reads).toSet(), {choices(group: .owner)});
    expect(find.text('Live'), findsOneWidget);

    // Other rights drop names, drafts, selection and focus before the reload.
    await browseTo(tester, browser, path);
    await tester.pumpAndSettle();
    await enter(tester, 'Search incidents', 'draft');
    await tapOn(tester, find.byKey(const ValueKey('incident-1042')));
    final storage = find.textContaining('Storage', findRichText: true);
    expect(storage, findsOneWidget);
    tester
        .state<SelectableRegionState>(find.byType(SelectableRegion).first)
        .selectAll();
    await tester.pumpAndSettle();
    final fresh = Completer<ConsoleIncidentSnapshot>();
    incidents
      ..initial = answer(rest, stamp: 'b')
      ..nextSnapshot = () => fresh.future;
    alerts.initial = alerts.initial.copyWith(accessStamp: 'b');
    await check(tester, 'incidents');
    expect(headings, findsNothing);
    expect(storage, findsNothing);
    expect(find.byType(IncidentRow), findsNothing);
    expect(typed(tester, 'Search incidents'), isEmpty);
    fresh.complete(incidents.initial);
    await tester.pumpAndSettle();
    expect(
      [
        for (final row in tester.widgetList<IncidentRow>(
          find.byType(IncidentRow),
        ))
          row.row.id,
      ],
      ['1041', '1039', '1037'],
    );
    expect('${browser.value.uri}', path);
    expect(incidents.queries.last, choices(group: .team));

    // A late answer after signing out shows nothing, also through history.
    incidents.nextSnapshot = null;
    final late = Completer<ConsoleIncidentSnapshot>();
    await tapOn(tester, find.bySemanticsLabel(RegExp('^Group: ')));
    incidents.nextSnapshot = () => late.future;
    await tapOn(tester, find.byType(MenuItemButton).at(2));
    reads = incidents.queries.length;
    await tester.tap(signOut);
    await tester.pumpAndSettle();
    late.complete(incidents.initial);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
    expect('${browser.value.uri}', '/incidents?group=rule');
    await browseTo(tester, browser, path);
    expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
    expect(headings, findsNothing);
    expect(incidents.queries.length, reads);
  });

  testWidgets('SG12 Draft, submit and clear', (tester) async {
    await useRealFont(tester);
    incidents.initial = window(
      [incident('1')],
      matchedOpen: 1,
      matchedEnded: 0,
      reasons: {},
    );
    const path = '/incidents?q=disk';
    final reports = recordHistory(tester, path);
    final browser = await start(tester, path: path, clock: () => reader);
    await tester.pumpAndSettle();
    incidents.details.add(() async => members([member('10')]));
    await tapOn(tester, find.byKey(const ValueKey('incident-1')));
    expect(find.text('Alert on node'), findsOneWidget);
    expect(solid(tester, 'Search'), isFalse);
    reports.clear();
    final start_ = incidents.queries.length;
    void expectNoWork() {
      expect(reports.where((report) => !report.$2), isEmpty);
      expect(incidents.queries.length, start_);
    }

    void expectStatus(String? change, [String still = '']) {
      final live = tester
          .widgetList<Semantics>(
            find.descendant(
              of: find.byType(ConsoleStatusLine),
              matching: find.byType(Semantics),
            ),
          )
          .where((node) => node.properties.liveRegion ?? false)
          .map((node) => node.properties.label)
          .nonNulls;
      expect(live, [if (change != null) '$change $still'.trim()]);
      expect(
        find.textContaining('$change', findRichText: true),
        change == null ? findsNothing : findsOneWidget,
      );
    }

    // Typing is local. The mark and its announcement come once.
    await enter(tester, 'Search incidents', 'd');
    const search = 'Search is not applied yet.';
    const both = 'Search and opening times are not applied yet.';
    const disk = 'The list still uses "disk".';
    expectStatus(search, disk);
    await enter(tester, 'Search incidents', ' db ');
    expectStatus(search, disk);
    expect(solid(tester, 'Search'), isTrue);
    expectNoWork();
    expect(find.text('Alert on node'), findsOneWidget);

    // A menu applies its own choice with the text that is in use.
    // The note lies over the menus while the field has the focus.
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    await tapOn(tester, find.bySemanticsLabel(RegExp('^Severity: ')));
    await tapOn(tester, find.byType(MenuItemButton).at(1));
    expect(incidents.queries.last, choices(severity: .critical, q: 'disk'));
    expect(find.text('Alert on node'), findsNothing);
    expect(typed(tester, 'Search incidents'), ' db ');
    expectStatus(search, disk);

    // Times that wait do not go out with the text, or the text with them.
    await tapOn(tester, openingButton());
    await enter(tester, 'From', '14:05');
    expectStatus(both, disk);
    await enter(tester, 'Before', '14:10');
    expect(solid(tester, 'Apply'), isTrue);
    await press(tester, 'Search');
    await tester.pumpAndSettle();
    expect(incidents.queries.last, choices(severity: .critical, q: 'db'));
    expect(
      reports.where((report) => !report.$2).last.$1,
      '/incidents?severity=critical&q=db',
    );
    expectStatus('Opening times are not applied yet.');
    // The press outside closed the box and kept what was typed in it.
    expect(spokenField('From'), findsNothing);
    await enter(tester, 'Search incidents', 'dbx');
    await tapOn(tester, openingButton());
    expect(find.bySemanticsLabel('Opening time'), findsOneWidget);
    expect(typed(tester, 'From'), '2026-12-30 14:05');
    await press(tester, 'Apply');
    await tester.pumpAndSettle();
    final ranged = choices(
      severity: .critical,
      q: 'db',
      from: '2026-12-30T13:05:00Z',
      until: '2026-12-30T13:10:00Z',
    );
    expect(incidents.queries.last, ranged);
    expect(find.text('Opened 14:05 to 14:10'), findsOneWidget);
    expect(
      browser!.value.uri,
      Uri.parse(
        '/incidents?severity=critical&q=db'
        '&from=2026-12-30T13%3A05%3A00Z&until=2026-12-30T13%3A10%3A00Z',
      ),
    );
    expectStatus(search, 'The list still uses "db".');

    // A submit without a change only tidies the text.
    final (reads, steps) = (incidents.queries.length, reports.length);
    await enter(tester, 'Search incidents', '  db ');
    expectStatus(null);
    await press(tester, 'Search');
    expect(typed(tester, 'Search incidents'), 'db');
    expect((incidents.queries.length, reports.length), (reads, steps));

    // Deleting the letters by hand still needs the button.
    await enter(tester, 'Search incidents', '');
    expectStatus(search, 'The list still uses "db".');
    expect(incidents.queries.length, reads);
    await enter(tester, 'Search incidents', 'other');
    await tapOn(tester, find.bySemanticsLabel('Clear search'));
    expect(typed(tester, 'Search incidents'), isEmpty);
    expect(incidents.queries.last, ranged.copyWith(q: null));

    // Each clear drops its own part, applied and typed.
    await enter(tester, 'Search incidents', 'kept');
    await tapOn(tester, openingButton());
    await enter(tester, 'Before', '14:30');
    expectStatus(both, 'The list still uses opening times 14:05 to 14:10.');
    await press(tester, 'Remove times');
    await tester.pumpAndSettle();
    expect(incidents.queries.last, choices(severity: .critical));
    expect(typed(tester, 'Search incidents'), 'kept');
    await tapOn(tester, find.bySemanticsLabel(RegExp('^Order: ')));
    await tapOn(tester, find.byType(MenuItemButton).at(1));
    await tapOn(tester, openingButton());
    await enter(tester, 'From', '14:05');
    await press(tester, 'Clear filters');
    await tester.pumpAndSettle();
    expect(incidents.queries.last, choices(sort: .newest));
    expect(typed(tester, 'Search incidents'), isEmpty);
    await tapOn(tester, openingButton());
    expect(typed(tester, 'From'), isEmpty);
    expectStatus(null);
  });

  testWidgets('NF17 Count and clear', (tester) async {
    await useRealFont(tester);
    final semantics = tester.ensureSemantics();
    const id = '0190a6f0-1111-7000-8000-00000000000a';
    const names = {
      ConsoleChoiceKind.team: ('Team', 'storage', 'Storage'),
      ConsoleChoiceKind.owner: ('Owner', id, 'alexandra.long@example.test'),
      ConsoleChoiceKind.rule: ('Rule', 'disk-pressure', 'disk-pressure'),
      ConsoleChoiceKind.source: ('Source', id, 'monitor-east'),
    };
    ConsoleIncidentSnapshot answer(Iterable<ConsoleChoiceKind> chosen) =>
        window(
          [incident('1042')],
          open: 4,
          ended: 2,
          matchedOpen: 1,
          matchedEnded: 0,
          hiddenOpen: 2,
          reasons: {'1042': false},
          groupCounts: {'1042': 1},
          names: [
            for (final kind in chosen)
              ConsoleNameChoice(
                kind: kind,
                id: names[kind]!.$2,
                label: names[kind]!.$3,
              ),
          ],
        );
    incidents
      ..initial = answer([])
      ..names = (kind, _) async =>
          nameResult(kind, {names[kind]!.$2: names[kind]!.$3});
    const times = 'from=2026-12-30T13:05:00Z&until=2026-12-30T13:11:00Z';
    final browser = await start(
      tester,
      path:
          '/incidents?st=open&severity=error&sort=new&q=full&group=team&$times',
      clock: () => reader,
    );
    await tester.pumpAndSettle();
    await enter(tester, 'Search incidents', 'draft');
    await tapOn(tester, openingButton());
    await enter(tester, 'Before', '14:30');

    // Each choice applies at once and leaves both drafts alone.
    final applied = <ConsoleChoiceKind>[];
    for (final MapEntry(key: kind, value: (name, _, label)) in names.entries) {
      final reads = incidents.queries.length;
      incidents.initial = answer(applied..add(kind));
      await tapOn(tester, find.bySemanticsLabel(RegExp('^$name: ')));
      await tapOn(tester, find.widgetWithText(MenuItemButton, label));
      expect(incidents.queries.length, reads + 1, reason: name);
    }
    final all = incidents.queries.last;
    expect(
      all,
      choices(
        status: .open,
        severity: .error,
        sort: .newest,
        group: .team,
        q: 'full',
        from: '2026-12-30T13:05:00Z',
        until: '2026-12-30T13:11:00Z',
        team: 'key:storage',
        owner: id,
        rule: 'disk-pressure',
        source: id,
      ),
    );
    expect(typed(tester, 'Search incidents'), 'draft');
    expect(find.textContaining('Filtered: 1 of 4'), findsOneWidget);
    expect(find.text('4 open'), findsOneWidget);
    expect(find.text('Found in a past alert'), findsOneWidget);
    expect(find.textContaining("rule's threshold"), findsNothing);

    // Filters counts each name once and cuts long ones only for the eye.
    tester.view.physicalSize = const Size(390, 900);
    await tester.pumpAndSettle();
    const summary =
        'Open only, error and above, opened 14:05 to 14:11, Storage, '
        'alexandra.long@example.test, disk-pressure, monitor-east, '
        'by\u00a0team, newest first';
    final filters = find.bySemanticsLabel('Filters, 7 set, $summary');
    final line = find.text(
      summary.replaceFirst('example.test', 'example.t…'),
    );
    expect(line, findsOneWidget);
    expect(
      tester.getTopLeft(line).dy,
      greaterThan(tester.getBottomLeft(find.text('Filters, 7 set')).dy),
    );

    // Any drops one kind. Ended incidents keep the names.
    await tapOn(tester, filters);
    await tapOn(tester, find.bySemanticsLabel(RegExp('^Rule: ')));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Any rule'));
    expect(incidents.queries.last, all.copyWith(rule: null));
    await tapOn(tester, find.bySemanticsLabel(RegExp('^Team: ')));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'No team'));
    expect(find.text('Filters, 6 set'), findsOneWidget);
    await tapOn(tester, find.bySemanticsLabel(RegExp('^Status: ')));
    await tapOn(tester, find.byType(MenuItemButton).at(2));
    expect(find.bySemanticsLabel('Team: No team'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Group: ')), findsNothing);
    expect(find.bySemanticsLabel('Order: Last change first'), findsOneWidget);
    await press(tester, 'Clear filters');
    await tester.pumpAndSettle();
    expect('${browser!.value.uri}', '/incidents?sort=new&group=team');
    expect(typed(tester, 'Search incidents'), isEmpty);

    // A wrong time locks the names until it is corrected.
    await browseTo(tester, browser, '/incidents?from=soon&team=none');
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Team: No team')),
      isSemantics(hasEnabledState: true, isEnabled: false),
    );
    semantics.dispose();
  });

  testWidgets('NF21 Rights and recovery', (tester) async {
    await useRealFont(tester);
    final semantics = tester.ensureSemantics();
    Finder button(String name) => find.bySemanticsLabel(RegExp('^$name: '));
    Finder option(String text) => find.widgetWithText(MenuItemButton, text);
    const storage = {'storage': 'Storage'};
    final held = window(
      [incident('1')],
      matchedOpen: 1,
      matchedEnded: 0,
      names: nameResult(.team, storage).items,
    );
    incidents
      ..initial = held
      ..names = (kind, _) async => nameResult(kind, {...storage, 'net': 'Net'});
    const path = '/incidents?team=key%3Astorage&owner=free';
    final browser = await start(tester, path: path, clock: () => reader);
    await tester.pumpAndSettle();

    // Offline the names go. The choices made can still be undone.
    await tapOn(tester, button('Team'));
    expect(option('Net'), findsOneWidget);
    for (final list in [alerts.streams, incidents.streams]) {
      list.last.addError(TimeoutException('transport gone'));
    }
    await settle(tester);
    expect(option('Net'), findsNothing);
    expect(option('Storage'), findsOneWidget);
    expect(
      find.text('Names appear when the connection is back.'),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final (reads, asked) = (incidents.queries.length, incidents.lookups.length);
    await tapOn(tester, button('Owner'));
    await tapOn(tester, option('Any owner'));
    expect('${browser!.value.uri}', '/incidents?team=key%3Astorage');
    expect(find.byKey(const ValueKey('incident-1')), findsNothing);
    expect(
      (incidents.queries.length, incidents.lookups.length),
      (reads, asked),
    );
    await retryAfter(tester, 1);
    expect(incidents.queries.last, choices(team: 'key:storage'));
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);

    // Losing the team closes the menu and looks like a team that never was.
    await tapOn(tester, button('Team'));
    final late = Completer<ConsoleNameResult>();
    incidents.names = (_, _) => late.future;
    await tester.enterText(
      find.descendant(
        of: spokenField('Find a team'),
        matching: find.byType(TextField),
      ),
      'é',
    );
    timers.fireLatest();
    incidents.initial = window(
      [],
      matchedOpen: 0,
      matchedEnded: 0,
      stamp: 'b',
      names: [],
    );
    alerts.initial = alerts.initial.copyWith(accessStamp: 'b');
    final fresh = Completer<ConsoleIncidentSnapshot>();
    incidents.nextSnapshot = () => fresh.future;
    await check(tester, 'incidents');
    expect(find.byType(MenuItemButton), findsNothing);
    expect(find.textContaining('Storage'), findsNothing);
    expect(find.bySemanticsLabel('Team: Chosen team'), findsOneWidget);
    fresh.complete(incidents.initial);
    late.complete(nameResult(.team, storage));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Team: Team not available'), findsOneWidget);
    expect(find.textContaining('Storage'), findsNothing);
    expect('${browser.value.uri}', '/incidents?team=key%3Astorage');

    // A refusal leaves no data, and signing out keeps only the address.
    incidents
      ..nextSnapshot = null
      ..names = (_, _) async => throw noSession;
    await tapOn(tester, button('Team'));
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    expect(find.byKey(const ValueKey('incident-1')), findsNothing);
    semantics.dispose();
  });

  testWidgets('SG12-G Choose and clear', (tester) async {
    await useRealFont(tester);
    final semantics = tester.ensureSemantics();
    incidents.initial = window(
      [incident('1')],
      matchedOpen: 1,
      matchedEnded: 0,
      hiddenOpen: 2,
      hiddenResolved: 1,
      reasons: {},
      groupCounts: {'1': 1},
    );
    Finder button(String name) => find.bySemanticsLabel(RegExp('^$name: '));
    Finder shown(String name, String value) =>
        find.bySemanticsLabel('$name: $value');
    final hidden = find.textContaining("rule's threshold");
    const pasted = '2026-12-30T13:05:00.123Z';
    const path = '/incidents?sort=new&q=full&from=$pasted';
    final reports = recordHistory(tester, path);
    final browser = await start(tester, path: path, clock: () => reader);
    await tester.pumpAndSettle();
    incidents.details.add(() async => members([member('10')]));
    await tapOn(tester, find.byKey(const ValueKey('incident-1')));
    expect(find.text('Alert on node'), findsOneWidget);
    await enter(tester, 'Search incidents', 'db');
    await tapOn(tester, openingButton());
    await enter(tester, 'Before', '14:10');
    reports.clear();
    var reads = incidents.queries.length;

    // The menu takes the place of the box. Both drafts wait on.
    await tapOn(tester, button('Group'));
    expect(spokenField('Before'), findsNothing);
    await tapOn(tester, find.byType(MenuItemButton).at(1));
    final chosen = choices(
      sort: .newest,
      q: 'full',
      from: pasted,
      group: .team,
    );
    expect(incidents.queries.skip(reads), [chosen]);
    expect(reports.where((report) => !report.$2), hasLength(1));
    expect(
      browser!.value.uri.queryParameters,
      {'sort': 'new', 'q': 'full', 'from': pasted, 'group': 'team'},
    );
    expect(find.text('Alert on node'), findsNothing);
    expect(typed(tester, 'Search incidents'), 'db');
    await tapOn(tester, openingButton());
    expect(typed(tester, 'Before'), endsWith('14:10'));
    expect(
      find.textContaining('not applied yet', findRichText: true),
      findsOneWidget,
    );

    // The same choice again is no work.
    await tapOn(tester, button('Group'));
    await tapOn(tester, find.byType(MenuItemButton).at(1));
    expect(incidents.queries.length, reads + 1);
    expect(reports.where((report) => !report.$2), hasLength(1));

    await press(tester, 'Clear filters');
    await tester.pumpAndSettle();
    expect(incidents.queries.last, choices(sort: .newest, group: .team));
    expect('${browser.value.uri}', '/incidents?sort=new&group=team');
    expect(typed(tester, 'Search incidents'), isEmpty);
    expect(signInButton('Clear filters'), findsNothing);
    expect(hidden, findsNWidgets(2));
    await tapOn(tester, openingButton());
    expect(typed(tester, 'Before'), isEmpty);

    // Ended incidents have neither choice. Both come back unchanged.
    await tapOn(tester, button('Status'));
    await tapOn(tester, find.byType(MenuItemButton).at(2));
    expect('${browser.value.uri}', '/incidents?st=ended&sort=new&group=team');
    expect(find.text('Ordered by last change'), findsOneWidget);
    expect(button('Group'), findsNothing);
    expect(button('Order'), findsNothing);
    await tapOn(tester, button('Status'));
    await tapOn(tester, find.byType(MenuItemButton).at(0));
    expect('${browser.value.uri}', '/incidents?sort=new&group=team');
    expect(shown('Group', 'By team'), findsOneWidget);
    expect(shown('Order', 'Newest first'), findsOneWidget);

    // A wrong time locks the group until it is corrected.
    await browseTo(tester, browser, '/incidents?from=soon&group=team');
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(shown('Group', 'By team')),
      isSemantics(hasEnabledState: true, isEnabled: false),
    );
    await enter(tester, 'From', '14:05');
    await press(tester, 'Apply');
    await tester.pumpAndSettle();
    await tapOn(tester, button('Group'));
    await tapOn(tester, find.byType(MenuItemButton).at(0));
    expect(incidents.queries.last, choices(from: '2026-12-30T13:05:00Z'));

    // Filters says what Clear keeps, and stays open after it.
    tester.view.physicalSize = const Size(390, 900);
    final filters = find.bySemanticsLabel(RegExp('^Filters'));
    for (final (terms, note) in [
      ('', null),
      ('&group=team', 'Keeps the group'),
      ('&sort=new', 'Keeps the order'),
      ('&sort=new&group=team', 'Keeps order and group'),
      ('&sort=new&group=team&st=ended', null),
    ]) {
      await browseTo(tester, browser, '/incidents?q=full$terms');
      await tester.pumpAndSettle();
      if (button('Status').evaluate().isEmpty) await tapOn(tester, filters);
      final notes = find.textContaining(RegExp('^Keeps '));
      expect(notes, note == null ? findsNothing : findsOneWidget);
      if (note != null) expect(find.text(note), findsOneWidget);
      await press(tester, 'Clear filters');
      await tester.pumpAndSettle();
      expect(notes, findsNothing);
      expect(signInButton('Clear filters'), findsNothing);
      expect(
        tester.getSemantics(shown('Status', 'Open and ended')),
        isSemantics(isFocused: true),
        reason: terms,
      );
    }

    // From the list, a closed Filters takes the focus.
    reads = incidents.queries.length;
    final found = incidents.initial;
    incidents.initial = window(
      [],
      open: 1,
      matchedOpen: 0,
      matchedEnded: 0,
      reasons: {},
      groupCounts: {},
    );
    await browseTo(tester, browser, '/incidents?q=none&group=team');
    await tester.pumpAndSettle();
    if (button('Status').evaluate().isNotEmpty) await tapOn(tester, filters);
    incidents.initial = found;
    await press(tester, 'Clear filters');
    await tester.pumpAndSettle();
    expect(incidents.queries.skip(reads), [
      choices(q: 'none', group: .team),
      choices(group: .team),
    ]);
    expect(tester.getSemantics(filters), isSemantics(isFocused: true));
    semantics.dispose();
  });

  testWidgets('SG12 a click reaches the field under its open note', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await start(tester, path: '/incidents', clock: () => reader);
    await tester.pumpAndSettle();
    await tapOn(tester, spokenField('Search incidents'));
    // A browser gives a click to the topmost speech node that takes one.
    final page = tester.getSemantics(find.byType(CorreliaApp));
    final covers = <SemanticsNode>[];
    bool visit(SemanticsNode node) {
      if (node.childrenCount == 0 && node.rect.size == page.rect.size) {
        covers.add(node);
      }
      node.visitChildren(visit);
      return true;
    }

    visit(page);
    expect(covers, isNotEmpty);
    expect(
      covers.map((node) => node.getSemanticsData().hitTestBehavior),
      everyElement(SemanticsHitTestBehavior.transparent),
    );
    semantics.dispose();
  });

  testWidgets('SG12 history and leaving drop what was typed', (tester) async {
    await useRealFont(tester);
    final browser = await start(
      tester,
      path: '/incidents?q=disk',
      clock: () => reader,
    );
    await tester.pumpAndSettle();
    for (final path in [
      '/incidents?q=%20disk',
      '/incidents?q=disk',
      '/incidents',
    ]) {
      await enter(tester, 'Search incidents', 'draft');
      await tapOn(tester, openingButton());
      await enter(tester, 'From', '14:05');
      await browseTo(tester, browser!, path);
      await tester.pumpAndSettle();
      expect(spokenField('From'), findsNothing, reason: path);
      expect(
        typed(tester, 'Search incidents'),
        path == '/incidents' ? '' : 'disk',
      );
      expect(find.textContaining('not applied yet'), findsNothing);
      // The same values are no new step, however the link spells them.
      await press(tester, 'Search');
      expect(browser.value.uri, Uri.parse(path));
      await tapOn(tester, openingButton());
      expect(typed(tester, 'From'), isEmpty, reason: path);
      await tapOn(tester, openingButton());
    }
    await enter(tester, 'Search incidents', 'draft');
    await tab(tester, 'alerts');
    await tab(tester, 'incidents');
    expect(typed(tester, 'Search incidents'), isEmpty);
    expect(find.textContaining('not applied yet'), findsNothing);
  });

  testWidgets('SG12 typing leaves a wait alone and a submit ends it', (
    tester,
  ) async {
    await useRealFont(tester);
    incidents.initial = window(
      [incident('1')],
      matchedOpen: 1,
      matchedEnded: 0,
      reasons: {},
    );
    await start(tester, path: '/incidents', clock: () => reader);
    await tester.pumpAndSettle();
    for (final busy in [false, true]) {
      for (final times in [false, true]) {
        final reason = 'busy: $busy, times: $times';
        incidents.streams.last.add(FeedWakeUp());
        await settle(tester);
        if (busy) {
          incidents.pages.add(
            () async =>
                throw IncidentConsoleException(code: 'console_read_busy'),
          );
          timers.fireLatest();
          await settle(tester);
        }
        final wait = timers.timers.last;
        expect(wait.isActive, isTrue, reason: reason);
        final (reads, waits) = (incidents.queries.length, timers.timers.length);
        if (times) await tapOn(tester, openingButton());
        for (final text in ['1', '14:0', busy ? '14:05' : '14:06']) {
          await enter(tester, times ? 'From' : 'Search incidents', text);
        }
        expect(
          (wait.isActive, incidents.queries.length, timers.timers.length),
          (true, reads, waits),
          reason: reason,
        );
        await press(tester, times ? 'Apply' : 'Search');
        await tester.pumpAndSettle();
        expect(wait.isActive, isFalse, reason: reason);
        expect(incidents.queries.length, reads + 1, reason: reason);
      }
    }
  });

  testWidgets('SG13 Local time and correction', (tester) async {
    await useRealFont(tester);
    final semantics = tester.ensureSemantics();
    var now = reader;
    final browser = await start(tester, path: '/incidents', clock: () => now);
    await tester.pumpAndSettle();
    const example = 'for example 2026-12-30\u00a0';
    Future<void> apply({String from = '', String until = ''}) async {
      if (spokenField('From').evaluate().isEmpty) {
        await tapOn(tester, openingButton());
      }
      await enter(tester, 'From', from);
      await enter(tester, 'Before', until);
      await press(tester, 'Apply');
      await tester.pumpAndSettle();
    }

    // Each wrong value keeps the address and says how to correct it.
    final gap =
        'The clocks skipped 02:30 on 29 March 2026. '
        'Enter a time before 02:00 or from 03:00.';
    for (final (from, until, field, error) in [
      ('25:00', '', 'From', 'Enter a real date and time, ${example}14:05.'),
      ('', 'soon', 'Before', 'Enter a real date and time, ${example}14:10.'),
      ('2026-02-30 10:00', '', 'From', 'Enter a real date and time, '),
      ('2026-03-29 02:30', '', 'From', gap),
      ('14:10', '14:10', 'Before', 'Before must be later than From.'),
      ('14:10', '14:05', 'Before', 'Before must be later than From.'),
      (
        '2026-10-25 02:30',
        '',
        'From',
        'Choose the first or the second 02:30.',
      ),
    ]) {
      final reads = incidents.queries.length;
      await apply(from: from, until: until);
      expect(find.textContaining(error), findsWidgets, reason: from + until);
      expect(incidents.queries.length, reads, reason: from + until);
      expect(browser!.value.uri, Uri.parse('/incidents'));
      expect(focusedField(tester, field), isTrue, reason: from + until);
      final data = tester.getSemantics(spokenField(field)).getSemanticsData();
      expect(data.hint, startsWith(error));
      expect(data.validationResult, SemanticsValidationResult.invalid);
      // The first edit takes the error away.
      await enter(tester, field, '14:0');
      expect(find.textContaining(error), findsNothing);
    }

    // The date and the offset show once the reader leaves the field.
    await apply(from: '14:05');
    expect(incidents.queries.last, choices(from: '2026-12-30T13:05:00Z'));
    expect(find.text('Opened from 14:05'), findsOneWidget);
    await tapOn(tester, openingButton());
    expect(typed(tester, 'From'), '2026-12-30 14:05');
    await enter(tester, 'Before', '2026-03-29T02:30:00+01:00');
    expect(typed(tester, 'Before'), '2026-03-29T02:30:00+01:00');
    await tester.showKeyboard(
      find.descendant(
        of: spokenField('From'),
        matching: find.byType(TextField),
      ),
    );
    await tester.pumpAndSettle();
    expect(typed(tester, 'Before'), '2026-03-29 03:30');
    expect(spokenField('Before, UTC+2'), findsOneWidget);
    expect(spokenField('From, UTC+1'), findsOneWidget);

    // A repeated hour needs an answer in either field, by its question.
    for (final (field, first, second) in [
      ('From', '2026-10-25T00:30:00Z', '2026-10-25T01:30:00Z'),
      ('Before', '2026-10-25T00:30:00Z', '2026-10-25T01:30:00Z'),
    ]) {
      for (final (label, moment) in [
        ('First, UTC+2', first),
        ('Second, UTC+1', second),
      ]) {
        await apply(
          from: field == 'From' ? '2026-10-25 02:30' : '',
          until: field == 'From' ? '' : '2026-10-25 02:30',
        );
        final question = find.bySemanticsLabel(
          '02:30 came twice on 25 October 2026. Which one?',
        );
        expect(question, findsOneWidget);
        expect(
          find.descendant(of: question, matching: find.text(label)),
          findsOneWidget,
        );
        await tapOn(tester, find.text(label));
        expect(
          spokenField('$field, ${label.split(', ').last}'),
          findsOneWidget,
        );
        await press(tester, 'Apply');
        await tester.pumpAndSettle();
        expect(
          incidents.queries.last,
          field == 'From' ? choices(from: moment) : choices(until: moment),
        );
        expect(
          find.textContaining('25\u00a0Oct\u00a002:30\u00a0(UTC+'),
          findsOneWidget,
        );
        // Another end does not ask again.
        final reads = incidents.queries.length;
        await tapOn(tester, openingButton());
        await press(tester, 'Apply');
        await tester.pumpAndSettle();
        expect(incidents.queries.length, reads);
        await tapOn(tester, openingButton());
        await press(tester, 'Remove times');
      }
    }

    // A link keeps nine digits, whatever happens to the other end.
    const exact = '2026-12-30T13:05:00.123456789Z';
    await browseTo(tester, browser!, '/incidents?from=$exact');
    await tester.pumpAndSettle();
    await tapOn(tester, openingButton());
    expect(typed(tester, 'From'), '2026-12-30 14:05:00.123456789');
    await enter(tester, 'Before', '14:10');
    // Midnight passes before the reader applies what was typed today.
    await tester.showKeyboard(
      find.descendant(
        of: spokenField('From'),
        matching: find.byType(TextField),
      ),
    );
    await tester.pumpAndSettle();
    now = now.add(const Duration(days: 1));
    await press(tester, 'Apply');
    await tester.pumpAndSettle();
    expect(
      incidents.queries.last,
      choices(from: exact, until: '2026-12-30T13:10:00Z'),
    );
    expect(find.text('Opened 30\u00a0Dec\u00a014:05 to 14:10'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('SG13 a short phone shows the error of a time', (tester) async {
    await useRealFont(tester);
    tester.view.physicalSize = const Size(390, 420);
    await start(tester, path: '/incidents', clock: () => reader);
    await tester.pumpAndSettle();
    await tapOn(tester, find.bySemanticsLabel(RegExp('^Filters')));
    await tapOn(tester, openingButton());
    await enter(tester, 'From', '14:10');
    await enter(tester, 'Before', '14:05');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    // The help below the error shows too.
    final help = find.textContaining('A time without a date means today.');
    expect(tester.getRect(help).bottom, lessThan(420));
  });

  testWidgets('IQ6 No partial parse', (tester) async {
    for (final terms in [
      'st',
      'st=',
      '=open',
      'st=Open',
      'st=open&st=open',
      'st=open&%73t=ended',
      'severity=any',
      'sort=',
      'st=%ZZ',
      'st=%FF',
      'st=open&team=storage',
      'q=',
      'q=%20%09',
      'q=a%00b',
      'q=${'a' * 129}',
      'q=a&%71=b',
      'q=a&q=%FF',
      'group',
      'group=',
      'group=Team',
      'group=team&group=team',
      'group=rule&%67roup=owner',
      'group=other&from=yesterday',
      'from=2026-12-30&from=2026-12-31',
      'from=yesterday&team=storage',
      for (final name in [
        'team',
        'team=',
        'team=Mine',
        'team=key:',
        'team=key:%20%09',
        'team=key:a%00',
        'team=key:${'a' * 129}',
        'team=mine&%74eam=none',
        'owner=',
        'owner=Free',
        'owner=person:0190a6f0-1111-7000-8000-00000000000a',
        'owner=0190A6F0-1111-7000-8000-00000000000A',
        'owner=0190a6f0111170008000000000000000a',
        'rule=',
        'rule=.disk',
        'rule=disk%20full',
        'rule=${'a' * 65}',
        'source=free',
        'source=me',
        'source=icinga',
      ]) ...[
        name,
        if (name.endsWith('=')) '$name&from=yesterday',
      ],
    ]) {
      final path = '/incidents?$terms';
      final decodes = !terms.endsWith('%FF');
      final reports = recordHistory(tester, path);
      final before = incidents.snapshots;
      final browser = await reload(tester, path);
      void expectBadLink() {
        expect(textFocused(tester, badLink), isTrue, reason: path);
        expect(find.byType(IncidentListPage), findsNothing);
        expect(navigationCount('incidents'), findsNothing);
        expect(navigationCount('alerts'), findsOneWidget);
        expect(find.textContaining('storage'), findsNothing);
        if (terms.contains('=')) {
          expect(find.textContaining(terms), findsNothing);
        }
        expect(tester.takeException(), isNull);
      }

      expectBadLink();
      expect(find.text('Live'), findsOneWidget);
      incidents.streams.last.add(FeedWakeUp());
      for (final timer in timers.timers.where((t) => t.isActive).toList()) {
        timer.fire();
      }
      await settle(tester);
      expect(incidents.snapshots, before);
      expect(incidents.feeds, isEmpty);
      expect(
        reports.toSet(),
        decodes ? {('${Uri.parse(path)}', true)} : isEmpty,
      );

      await tab(tester, 'alerts');
      expect(find.text('Disk full'), findsOneWidget);
      await browseTo(tester, browser, path);
      expectBadLink();
      await tab(tester, 'alerts');
      await tab(tester, 'incidents');
      expect(
        browser.value.uri,
        Uri.parse(decodes ? path : '/incidents'),
        reason: path,
      );
      if (decodes) {
        expectBadLink();
        reports.clear();
        await press(tester, 'Show all incidents');
        expect(reports, [('/incidents', false)]);
      }
      expectList(tester, browser, '/incidents');
      expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
      expect(navigationCount('incidents'), findsOneWidget);
      // Without a link to restore, each visit to Alerts reads the default list.
      expect(incidents.snapshots, before + (decodes ? 1 : 2));
      expect(incidents.queries.last, choices());
    }
  });

  testWidgets('IQ6 a bad link follows the connection of Alerts', (
    tester,
  ) async {
    await reload(tester, '/incidents?st=');
    alerts.streams.single.addError(TimeoutException('transport gone'));
    incidents.streams.single.addError(TimeoutException('transport gone'));
    await settle(tester);
    expect(find.text('Offline'), findsOneWidget);
    await retryAfter(tester, 1);
    expect(find.text('Live'), findsOneWidget);
    incidents.streams.last.add(FeedWakeUp());
    await settle(tester);

    final first = Completer<ConsoleIncidentSnapshot>();
    incidents.nextSnapshot = () => first.future;
    await press(tester, 'Show all incidents');
    expect(find.text('Catching up'), findsOneWidget);
    expect(find.text('Live'), findsNothing);
    first.complete(incidents.initial);
    await settle(tester);
    expect(find.text('Live'), findsOneWidget);
  });

  testWidgets('IQ6 the phone menu leaves focus on a bad link', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await reload(tester, '/incidents?st=');
    expect(textFocused(tester, badLink), isTrue);
    await tab(tester, 'alerts');
    await tab(tester, 'incidents');
    expect(textFocused(tester, badLink), isTrue);
    await openMenu(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(hasFocus(tester, 'menu-button'), isTrue);
  });

  testWidgets('IQ14 Shared address and history', (tester) async {
    incidents.initial = window(
      [incident('1')],
      matchedOpen: 1,
      matchedEnded: 0,
    );
    session.who = null;
    const shared = '/incidents?severity=error&st=open';
    var reports = recordHistory(tester, shared);
    var browser = await reload(tester, shared);
    expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
    expectNoListWork();
    await enterAs(tester, ada);
    expect(browser.value.uri, Uri.parse(shared));
    expect(reports.toSet(), {(shared, true)});
    expect(incidents.queries, [choices(status: .open, severity: .error)]);

    // An open incident survives a visit to Alerts, but not another choice.
    incidents.details.add(() async => members([member('10')]));
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tester.pumpAndSettle();
    await tab(tester, 'alerts');
    await browseTo(tester, browser, shared);
    expect(find.text('Alert on node'), findsOneWidget);
    expect(incidents.snapshots, 1);
    const later = '/incidents?st=ended';
    Future<void> openStatus() async {
      await tester.tap(find.bySemanticsLabel(RegExp('^Status: ')));
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNWidgets(3));
    }

    for (final (path, query) in [
      (later, choices(status: .ended)),
      (shared, choices(status: .open, severity: .error)),
      (later, choices(status: .ended)),
    ]) {
      await openStatus();
      await browseTo(tester, browser, path);
      expect(find.byType(MenuItemButton), findsNothing);
      expect(incidents.queries.last, query);
      expect(find.text('Alert on node'), findsNothing);
      expect(reports.last, (path, true));
    }
    await openStatus();
    await browseTo(tester, browser, '/alerts');
    expect(find.byType(MenuItemButton), findsNothing);
    expect(incidents.snapshots, 4);
    browser = await reload(tester, later);
    expect(incidents.queries.last, choices(status: .ended));

    // Other rights on Alerts replace both lists but not the way back.
    await tab(tester, 'alerts');
    incidents.initial = incidents.initial.copyWith(accessStamp: 'b');
    alerts.initial = alerts.initial.copyWith(accessStamp: 'b');
    await check(tester, 'alerts');
    expect(incidents.queries.last, choices(status: .ended));
    await tab(tester, 'incidents');
    expect(browser.value.uri, Uri.parse(later));

    // Another person and a signed-out reader do not inherit it.
    for (final leave in ['another person', 'sign-out', 'expiry']) {
      session.who = ada;
      browser = await reload(tester, later);
      await tab(tester, 'alerts');
      switch (leave) {
        case 'another person':
          session.who = person('grace@example.org')
            ..id = UuidValue.fromString('5cb8d1a0-9d2f-4c80-9d0c-4d1e6a3f7b12');
          alerts.streams.last.addError(TimeoutException('transport gone'));
          await settle(tester);
          await retryAfter(tester, 1);
          expect(account('grace@example.org', 'viewer'), findsOneWidget);
        case 'sign-out':
          await tester.tap(signOut);
        case _:
          alerts.failure = noSession;
          await check(tester, 'alerts');
          alerts.failure = null;
          session.who = null;
      }
      await settle(tester);
      expect(browser.value.uri.path, '/alerts', reason: leave);
      if (leave != 'another person') {
        await browseTo(tester, browser, '/sign-in');
        await enterAs(tester, ada);
        await tab(tester, 'alerts');
      }
      await tab(tester, 'incidents');
      expect(browser.value.uri, Uri.parse('/incidents'), reason: leave);
      expect(incidents.queries.last, choices(), reason: leave);
    }

    // A bad link stays bad after signing in.
    session.who = null;
    browser = await reload(tester, '/incidents?st=');
    final reads = incidents.snapshots;
    await enterAs(tester, ada);
    expect(browser.value.uri, Uri.parse('/incidents?st='));
    expect(find.text(badLink), findsOneWidget);
    expect(incidents.snapshots, reads);

    // A code that arrives late does not move the reader.
    session.who = null;
    browser = await reload(tester, '/sign-in');
    await typeInto(tester, signInAddress, 'ada@example.org');
    await press(tester, 'Send me a code');
    await typeInto(tester, 'Code', '123456');
    final answer = session.hold('signIn');
    await press(tester, 'Sign in');
    await browseTo(tester, browser, later);
    session.who = ada;
    answer.complete();
    await tester.pumpAndSettle();
    expect(browser.value.uri, Uri.parse(later));
    expect(incidents.queries.last, choices(status: .ended));
  });

  /// Asks for [query] as a control on the page does.
  Future<void> choose(WidgetTester tester, ConsoleIncidentQuery query) async {
    tester
        .widget<IncidentControls>(find.byType(IncidentControls))
        .onChoose(query);
    await tester.pumpAndSettle();
  }

  testWidgets('PV7 Lost choice', (tester) async {
    await useRealFont(tester);
    final semantics = tester.ensureSemantics();
    const id = '0190a6f0-1111-7000-8000-00000000000a';
    const kinds = [
      (ConsoleChoiceKind.team, 'key:storage', 'storage', 'Team', 'Team'),
      (ConsoleChoiceKind.owner, id, id, 'Owner', 'Person'),
      (
        ConsoleChoiceKind.rule,
        'disk-pressure',
        'disk-pressure',
        'Rule',
        'Rule',
      ),
      (ConsoleChoiceKind.source, id, id, 'Source', 'Source'),
    ];
    for (final (kind, value, known, button, gone) in kinds) {
      final query = withName(defaultIncidentQuery, kind, value);
      final saved = view('My $button', '${incidentAddress(query)}');
      for (final (names, label) in [
        // Hidden and missing read alike. A new name takes the old one's place.
        (const <ConsoleNameChoice>[], '$gone not available'),
        (
          [ConsoleNameChoice(kind: kind, id: known, label: 'renamed')],
          'renamed',
        ),
      ]) {
        // The list obeys the choice, and history may still match it.
        incidents
          ..initial = window(
            [incident('1')],
            matchedOpen: 1,
            matchedEnded: 0,
            names: names,
            views: [saved],
          )
          ..queries.clear();
        final reports = recordHistory(tester, '/incidents');
        final browser = await start(tester, path: '/incidents');
        reports.clear();
        await choose(tester, readSavedView(saved.description)!);
        expect(incidents.queries.last, query, reason: '$kind $label');
        expect(reports, [(saved.description, false)]);
        expect(
          find.bySemanticsLabel(RegExp('^$button: $label')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
        // The link does the same, and says the same.
        await browseTo(tester, browser!, '/incidents');
        await browseTo(tester, browser, saved.description);
        expect(incidents.queries.last, query);
        expect(
          find.bySemanticsLabel(RegExp('^$button: $label')),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
    semantics.dispose();
  });

  testWidgets('PV13 Built-in queries', (tester) async {
    await useRealFont(tester);
    session.who = person('ada@example.org', role: .admin);
    incidents.initial = window(
      [incident('1')],
      matchedOpen: 1,
      matchedEnded: 0,
      views: [view('Private words', '/incidents?q=secret')],
    );
    const full =
        '/incidents?st=ended&severity=error&sort=new&q=full&group=team'
        '&from=2026-12-30T13%3A05%3A00Z&team=none&rule=disk-pressure';
    final all = choices();
    final waiting = choices(status: .open, team: 'mine', owner: 'free');
    final mine = choices(status: .open, owner: 'me');
    final reports = recordHistory(tester, full);
    final browser = await start(tester, path: full);
    reports.clear();
    final wanted = [
      (all, '/incidents'),
      (waiting, '/incidents?st=open&team=mine&owner=free'),
      (mine, '/incidents?st=open&owner=me'),
    ];
    expect(builtInQueries, [for (final (query, _) in wanted) query]);
    for (final (query, address) in wanted) {
      // Nothing of the earlier choices stays, whatever they were.
      await browseTo(tester, browser!, full);
      reports.clear();
      final reads = incidents.queries.length;
      await choose(tester, query);
      expect(incidents.queries.skip(reads), [query]);
      expect(reports, [(address, false)]);
      expect('${browser.value.uri}', address);
    }
  });

  Finder viewButton([String shown = '.*']) =>
      find.bySemanticsLabel(RegExp('^View: $shown\$'));
  Finder viewItem(String name) => find.widgetWithText(MenuItemButton, name);
  Future<void> openView(WidgetTester tester, String name) async {
    await tapOn(tester, viewButton());
    await tapOn(tester, viewItem(name));
  }

  testWidgets('PV14 History and edits', (tester) async {
    await useRealFont(tester);
    final semantics = tester.ensureSemantics();
    const disk = '/incidents?st=open&severity=error&sort=new&q=full&group=team';
    ConsoleIncidentSnapshot answer(List<String> names) => window(
      [for (var n = 1; n < 30; n++) incident('$n')],
      matchedOpen: 29,
      matchedEnded: 0,
      reasons: {},
      groupCounts: {'1': 29},
      names: [],
      views: [for (final name in names) view(name, disk)],
    );
    incidents
      ..initial = answer(['Disk', 'Old'])
      ..details.add(() async => members([member('10')]));
    final reports = recordHistory(tester, '/incidents');
    final browser = (await start(tester, path: '/incidents'))!;
    await tapOn(tester, find.byKey(const ValueKey('incident-1')));
    expect(find.text('Alert on node'), findsOneWidget);
    final list = find.descendant(
      of: find.byType(IncidentListPage),
      matching: find.byType(Scrollable),
    );
    await tester.drag(list.first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await enter(tester, 'Search incidents', 'draft');

    // A view replaces everything, also what was typed but not applied.
    reports.clear();
    await openView(tester, 'Disk');
    expect(reports, [(disk, false)]);
    expect(typed(tester, 'Search incidents'), 'full');
    expect(find.text('Alert on node'), findsNothing);
    expect(tester.state<ScrollableState>(list.first).position.pixels, 0);
    expect(viewButton('Disk'), findsOneWidget);

    // The same view again is no reason to read or to add an entry.
    await enter(tester, 'Search incidents', 'draft');
    final reads = incidents.queries.length;
    reports.clear();
    await openView(tester, 'Disk');
    expect(incidents.queries, hasLength(reads));
    expect(reports, isEmpty);
    expect(typed(tester, 'Search incidents'), 'draft');

    // A view with the same search still drops the draft.
    incidents.initial = incidents.initial.copyWith(
      savedViews: [
        ...answer(['Disk', 'Old']).savedViews!,
        view('Order', disk.replaceFirst('sort=new', 'sort=chg')),
      ],
    );
    await check(tester, 'incidents');
    await openView(tester, 'Order');
    expect(typed(tester, 'Search incidents'), 'full');

    for (final (path, shown) in [
      (disk, 'Disk'),
      ('/incidents', 'All incidents'),
      (disk, 'Disk'),
    ]) {
      await browseTo(tester, browser, path);
      expect(viewButton(shown), findsOneWidget);
      expect('${browser.value.uri}', path);
    }

    // An edit leaves the view. Clearing keeps the order and the group.
    await tapOn(tester, find.bySemanticsLabel(RegExp('^Severity: ')));
    await tapOn(tester, viewItem('Any severity'));
    expect(viewButton('none of your views'), findsOneWidget);
    await press(tester, 'Clear filters');
    await tester.pumpAndSettle();
    expect('${browser.value.uri}', '/incidents?sort=new&group=team');
    expect(viewButton('none of your views'), findsOneWidget);
    expect(incidents.viewChanges, isEmpty);

    // While a list loads and after it failed, the views stay and can change.
    final slow = Completer<ConsoleIncidentSnapshot>();
    incidents.nextSnapshot = () => slow.future;
    await openView(tester, 'Disk');
    expect(viewButton('Disk'), findsOneWidget);
    slow.completeError(ServerpodClientInternalServerError());
    await tester.pumpAndSettle();
    expect(find.text('Error'), findsOneWidget);
    await tapOn(tester, viewButton());
    expect(viewItem('Old'), findsOneWidget);
    await tapOn(tester, find.text('Remove a view'));
    await tapOn(tester, viewItem('Old'));
    incidents
      ..nextSnapshot = null
      ..initial = answer(['Disk']);
    await tapOn(tester, signInButton('Remove view'));
    expect(incidents.viewChanges, [
      ['id-Old'],
    ]);
    await openView(tester, 'All incidents');
    expect('${browser.value.uri}', '/incidents');
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('PV21 Offline and return', (tester) async {
    await useRealFont(tester);
    final semantics = tester.ensureSemantics();
    ConsoleIncidentSnapshot answer(List<ConsoleSavedView>? views) => window(
      [incident('1')],
      matchedOpen: 1,
      matchedEnded: 0,
      reasons: {},
      views: views,
    );
    incidents.initial = answer([view('Mine', '/incidents?q=secret')]);
    final browser = (await start(tester, path: '/incidents?q=x'))!;
    final saveAs = signInButton('Save as view');
    await tapOn(tester, saveAs);
    final name = find.descendant(
      of: spokenField('View name'),
      matching: find.byType(TextField),
    );
    await tester.enterText(name, 'Private');
    for (final list in [alerts.streams, incidents.streams]) {
      list.last.addError(TimeoutException('transport gone'));
    }
    await settle(tester);

    // Nothing can be saved now, and the form says why.
    const offline =
        'You can save and remove views when the connection is back.';
    expect(find.text(offline), findsOneWidget);
    await tapOn(tester, signInButton('Save view'));
    expect(incidents.viewChanges, isEmpty);
    await tapOn(tester, find.byKey(const ValueKey('page-title')));
    expect(tester.widget<ButtonStyleButton>(saveAs).enabled, isFalse);
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);

    // A view can be chosen, like any filter. Its list waits.
    await tapOn(tester, viewButton());
    expect(find.text(offline), findsOneWidget);
    expect(find.text('Remove a view'), findsNothing);
    await tapOn(tester, viewItem('Mine'));
    expect('${browser.value.uri}', '/incidents?q=secret');
    expect(viewButton('Mine'), findsOneWidget);
    expect(find.byKey(const ValueKey('incident-1')), findsNothing);
    await retryAfter(tester, 1);
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
    await tapOn(tester, viewButton());
    expect(find.text('Remove a view'), findsOneWidget);

    // Another person at the same address sees nothing of it.
    final answering = Completer<ConsoleIncidentSnapshot>();
    incidents.nextSnapshot = () => answering.future;
    session.who = person('grace@example.org')
      ..id = UuidValue.fromString('5cb8d1a0-9d2f-4c80-9d0c-4d1e6a3f7b12');
    alerts.streams.last.addError(TimeoutException('transport gone'));
    await settle(tester);
    await retryAfter(tester, 1);
    expect(find.text('Mine'), findsNothing);
    expect(find.text('Remove a view'), findsNothing);
    expect('${browser.value.uri}', '/incidents?q=secret');
    expect(viewButton('loading'), findsOneWidget);

    // A server without saved views still offers the three of the console.
    answering.complete(answer(null));
    await tester.pumpAndSettle();
    expect(viewButton('none'), findsOneWidget);
    expect(saveAs, findsNothing);
    await tapOn(tester, viewButton());
    expect(
      find.text('This server does not keep saved views.'),
      findsOneWidget,
    );
    expect(find.byType(MenuItemButton), findsNWidgets(3));
    expect(find.text('Remove a view'), findsNothing);

    // A broken link has its own way out.
    await browseTo(tester, browser, '/incidents?q=');
    expect(find.text(badLink), findsOneWidget);
    expect(viewButton(), findsNothing);
    semantics.dispose();
  });

  testWidgets('IQ15 Late answer and loss of access', (tester) async {
    incidents.initial = window(
      [incident('1'), incident('2')],
      open: 4,
      matchedOpen: 2,
      matchedEnded: 0,
    );
    final browser = await reload(tester, '/incidents');
    incidents.details.add(() async => members([member('10')]));
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tester.pumpAndSettle();

    Future<Completer<ConsoleIncidentSnapshot>> choose(String path) async {
      final answer = Completer<ConsoleIncidentSnapshot>();
      incidents.nextSnapshot = () => answer.future;
      await browseTo(tester, browser, path);
      expect(find.text('Alert on node'), findsNothing);
      expect(find.byKey(const ValueKey('incident-1')), findsNothing);
      expect(find.text('Loading incidents'), findsOneWidget);
      expect(find.textContaining('Last update'), findsNothing);
      return answer;
    }

    const open = '/incidents?st=open';
    final late = await choose('/incidents?st=ended');
    expect(find.text('Live'), findsOneWidget);
    expect(find.text('4 open'), findsOneWidget);
    final latest = await choose(open);
    late.complete(incidents.initial.copyWith(openTotal: 9));
    await settle(tester);
    expect(find.text('Loading incidents'), findsOneWidget);
    expect(find.text('4 open'), findsOneWidget);
    latest.complete(incidents.initial.copyWith(openTotal: 5));
    await settle(tester);
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
    expect(find.text('5 open'), findsOneWidget);

    // Other rights replace everything, but the address stays.
    final changed = await choose('/incidents?st=open&sort=new');
    alerts.initial = alerts.initial.copyWith(accessStamp: 'b');
    changed.complete(incidents.initial.copyWith(accessStamp: 'b'));
    incidents.nextSnapshot = null;
    final fresh = Completer<ConsoleIncidentSnapshot>();
    incidents.nextSnapshot = () => fresh.future;
    await settle(tester);
    expect(find.text('Connecting'), findsOneWidget);
    expect(navigationCount('incidents'), findsNothing);
    expect(browser.value.uri, Uri.parse('/incidents?st=open&sort=new'));
    expect(incidents.queries.last, choices(status: .open, sort: .newest));
    fresh.complete(incidents.initial.copyWith(accessStamp: 'b'));
    await settle(tester);
    expect(find.text('Live'), findsOneWidget);

    // So does a refusal, and then an expired session.
    await choose(open).then(
      (answer) => answer.completeError(
        ConsoleAccessDeniedException(message: 'Console access denied'),
      ),
    );
    await settle(tester);
    expect(find.text('This console does not have access'), findsOneWidget);
    expect(navigationCount('incidents'), findsNothing);
    incidents
      ..nextSnapshot = null
      ..initial = incidents.initial.copyWith(accessStamp: 'b');
    await press(tester, 'Try again');
    expect(incidents.queries.last, choices(status: .open));
    expect(browser.value.uri, Uri.parse(open));
    await choose(
      '/incidents',
    ).then((answer) => answer.completeError(noSession));
    await settle(tester);
    expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('person')), findsNothing);
    final reads = incidents.snapshots;
    await browseTo(tester, browser, open);
    expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
    expect(incidents.snapshots, reads);
  });

  testWidgets('sign-out discards both list states even on Back', (
    tester,
  ) async {
    session.who = ada;
    const filtered = '/incidents?st=open';
    incidents.initial = window(
      [incident('1')],
      matchedOpen: 1,
      matchedEnded: 0,
    );
    final browser = await reload(tester, '/alerts');
    await tester.enterText(find.byType(TextField), 'CPU');
    await tester.pumpAndSettle();
    expect(find.text('Disk full'), findsNothing);
    await browseTo(tester, browser, filtered);
    incidents.details.add(() async => members([member('10')]));
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tester.pumpAndSettle();
    expect(find.text('Alert on node'), findsOneWidget);
    final late = alerts.pending = Completer<FeedPage>();
    alerts.streams.single.add(FeedWakeUp());
    await tester.pump();

    final reply = session.hold('signOutDevice');
    await tester.tap(signOut);
    await tester.pump();
    expect(find.text('Signing out'), findsOneWidget);
    expect(find.byKey(const ValueKey('person')), findsNothing);
    expect(find.byKey(const ValueKey('tab-incidents')), findsNothing);
    late.complete(page([alertView(9, summary: 'For the old person')]));
    alerts.pending = null;
    reply.complete();
    await tester.pumpAndSettle();

    expect(find.text(signedOut), findsOneWidget);
    expect(browser.value.uri, Uri.parse(filtered));
    for (final path in [filtered, '/alerts']) {
      await browseTo(tester, browser, path);
      expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
      expect(find.text('Alert on node'), findsNothing);
      expect(find.text('For the old person'), findsNothing);
    }
    await reload(tester, '/incidents');
    expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('person')), findsNothing);
    expect(find.text(signedOut), findsNothing);
    expect((alerts.snapshots, incidents.snapshots), (1, 2));
    expect(session.count('signOutDevice'), 1);

    // Whoever signs in at the address gets its choices, and only their rows.
    final next = await reload(tester, filtered);
    incidents.initial = window(
      [incident('3')],
      matchedOpen: 1,
      matchedEnded: 0,
    );
    await enterAs(tester, person('grace@example.org'));
    expect(next.value.uri, Uri.parse(filtered));
    expect(incidents.queries.last, choices(status: .open));
    expect(find.byKey(const ValueKey('incident-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('incident-1')), findsNothing);

    // The same person comes back to fresh lists.
    session.who = ada;
    await reload(tester, '/alerts');
    expect(find.text('Disk full'), findsOneWidget);
    expect(find.text('CPU high'), findsOneWidget);
    await tab(tester, 'incidents');
    expect(find.text('Alert on node'), findsNothing);
  });

  for (final lost in [false, true]) {
    testWidgets(
      'clear locally and warn once without replay: ${lost ? 'lost reply' : 'refused'}',
      (tester) async {
        session
          ..who = ada
          ..stored = accepted()
          ..failures['signOutDevice'] = lost
              ? lostReply
              : ServerpodClientInternalServerError();
        final browser = await reload(tester, '/alerts');
        await tester.tap(signOut);
        await tester.pumpAndSettle();
        expect(find.text(signOutUnconfirmed), findsOneWidget);
        expect(find.text(signedOut), findsNothing);
        expect(find.byKey(const ValueKey('person')), findsNothing);
        expect(session.stored, isNull);

        expect(timers.timers.where((timer) => timer.isActive), isEmpty);
        expect(session.count('currentPerson'), 1);

        for (final path in ['/incidents', '/sign-in']) {
          await browseTo(tester, browser, path);
          expect(find.text(signOutUnconfirmed), findsOneWidget);
        }
        session.who = person('grace@example.org');
        await typeInto(tester, signInAddress, 'grace@example.org');
        await press(tester, 'Send me a code');
        await typeInto(tester, 'Code', '123456');
        await press(tester, 'Sign in');
        expect(account('grace@example.org', 'viewer'), findsOneWidget);
        expect(find.text(signOutUnconfirmed), findsNothing);
        expect(session.count('signOutDevice'), 1);

        // Only the cookie decides who a reload shows.
        session.who = ada;
        await reload(tester, '/alerts');
        expect(account('ada@example.org', 'admin'), findsOneWidget);
        expect(session.count('signOutDevice'), 1);
      },
    );
  }

  testWidgets('the longest address leaves room for the list on a small phone', (
    tester,
  ) async {
    await useLargeText(tester);
    const screen = Size(320, 568);
    await tester.binding.setSurfaceSize(screen);
    final longest = '${'a' * 64}@${'b' * 63}.${'c' * 63}.${'d' * 57}.org';
    expect(longest, hasLength(254));
    session.who = person(longest);
    await reload(tester, '/incidents');
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(IncidentListPage)).height,
      greaterThan(100),
    );
    await openMenu(tester);
    for (final link in ['brand', 'tab-incidents', 'tab-alerts']) {
      final box = tester.getRect(find.byKey(ValueKey(link)));
      expect((Offset.zero & screen).expandToInclude(box), Offset.zero & screen);
    }
    // The menu scrolls to the rest of the address, the role and Sign out.
    await tester.ensureVisible(signOut);
    await tester.pumpAndSettle();
    final box = tester.getRect(signOut);
    expect((Offset.zero & screen).expandToInclude(box), Offset.zero & screen);
    expect(
      tester.getRect(find.byKey(const ValueKey('person'))).bottom,
      lessThanOrEqualTo(box.top),
    );
    expect(account(longest, 'viewer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unconfirmed sign-out leaves the form usable on a phone', (
    tester,
  ) async {
    await useLargeText(tester);
    await tester.binding.setSurfaceSize(const Size(320, 568));
    session
      ..who = ada
      ..failures['signOutDevice'] = lostReply;
    await reload(tester, '/alerts');
    expect(tester.takeException(), isNull, reason: 'signed in');
    await openMenu(tester);
    await tester.ensureVisible(signOut);
    await tester.pumpAndSettle();
    await tester.tap(signOut);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'not confirmed');
    await typeInto(tester, signInAddress, 'ada@example.org');
    await press(tester, 'Send me a code');
    expect(find.text('Enter the code'), findsOneWidget);
  });

  testWidgets('Back while signing out still shows an unconfirmed sign-out', (
    tester,
  ) async {
    session.who = ada;
    final browser = await reload(tester, '/sign-in');
    await typeInto(tester, signInAddress, 'ada@example.org');
    await press(tester, 'Send me a code');
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Sign in');
    session.failures['signOutDevice'] = lostReply;
    final reply = session.hold('signOutDevice');
    await tester.tap(signOut);
    await tester.pump();

    await browseTo(tester, browser, '/sign-in');
    expect(find.text(signOutUnconfirmed), findsNothing);
    reply.complete();
    await tester.pumpAndSettle();
    expect(find.text(signOutUnconfirmed), findsOneWidget);

    await browseTo(tester, browser, '/alerts');
    expect(find.text(signOutUnconfirmed), findsOneWidget);
    expect(session.count('signOutDevice'), 1);
  });

  group('identity and sign-out fit', () {
    for (final (width, scale) in [
      (1280.0, 1.0),
      (760.0, 1.0),
      (390.0, 1.0),
      (320.0, 2.0),
    ]) {
      for (final brightness in Brightness.values) {
        testWidgets('$width px, ×$scale, ${brightness.name}', (tester) async {
          await useLargeText(tester, width: width, scale: scale);
          final platform = tester.binding.platformDispatcher
            ..platformBrightnessTestValue = brightness;
          addTearDown(platform.clearPlatformBrightnessTestValue);
          const longAddress =
              'maximiliana.featherstonehaugh-cholmondeley@operations.example.org';
          final screen = Offset.zero & Size(width, 1200);
          void expectReachable(Finder finder) {
            expect(tester.takeException(), isNull);
            final box = tester.getRect(finder);
            expect(screen.expandToInclude(box), screen, reason: '$box');
          }

          for (final role in PersonRole.values) {
            session.who = person(longAddress, role: role);
            await reload(tester, '/incidents');
            expectReachable(find.text('Correlia'));
            expectReachable(find.text('Live'));
            expect(find.text('Development only'), findsNothing);
            if (width <= 900) await openMenu(tester);
            expectReachable(find.byKey(const ValueKey('person')));
            expectReachable(signOut);
            expect(
              tester.getSize(signOut).height,
              greaterThanOrEqualTo(width <= 900 ? 44 : 24),
            );
          }
          session.failures['signOutDevice'] = lostReply;
          final reply = session.hold('signOutDevice');
          await tester.tap(signOut);
          await tester.pump();
          expectReachable(find.text('Signing out'));
          reply.complete();
          await tester.pumpAndSettle();
          expectReachable(find.text(signOutUnconfirmed));
          session.failures['currentPerson'] = lostReply;
          await reload(tester, '/alerts');
          expectReachable(find.text(unknownPerson));
        });
      }
    }
  });
}
