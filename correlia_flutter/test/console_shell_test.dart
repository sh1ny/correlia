import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/main.dart';
import 'package:correlia_flutter/src/alert_list_page.dart';
import 'package:correlia_flutter/src/incident_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';

void main() {
  late FakeConsoleApi alerts;
  late FakeIncidentApi incidents;
  late FakeTimers timers;

  setUp(() {
    alerts = FakeConsoleApi()
      ..initial = AlertSnapshot(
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
        routeInformationProvider: provider,
        clock: () => testNow,
        timerFactory: timers.create,
      ),
    );
    await tester.pump();
    return provider;
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(ValueKey('tab-$name')));
    await tester.pump();
  }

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
      expect(find.byIcon(Icons.circle_outlined), findsOneWidget);
      expect(find.text('Incidents'), findsOneWidget);
      expect(find.text('Alerts  2'), findsOneWidget);

      pending.complete(window([incident('1')]));
      await tester.pumpAndSettle();
      expect(find.text('Live'), findsOneWidget);
      expect(find.text('Incidents  1 open'), findsOneWidget);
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
      await tester.pump();
      expect(find.text(state), findsOneWidget);
      expect(
        find.byIcon(Icons.warning_amber_outlined),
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

  testWidgets('ui1_switch_tabs_and_return_to_the_same_place', (tester) async {
    await tester.binding.setSurfaceSize(const Size(820, 900));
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
    final list = find.byType(CustomScrollView);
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
    await routes!.didPushRouteInformation(
      RouteInformation(uri: Uri.parse('/incidents')),
    );
    await tester.pumpAndSettle();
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

    Future<void> back() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await key(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }

    await key(LogicalKeyboardKey.tab);
    expect(hasPrimaryFocus(alertsTab), isTrue);
    await key(LogicalKeyboardKey.tab);
    expect(hasPrimaryFocus(incidentsTab), isTrue);
    await key(LogicalKeyboardKey.tab);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<IncidentRow>()
          ?.row
          .id,
      '1',
    );
    await back();
    expect(hasPrimaryFocus(incidentsTab), isTrue);
    await key(LogicalKeyboardKey.tab);
    await key(LogicalKeyboardKey.tab);
    expect(hasPrimaryFocus(alertsTab), isTrue);
    await key(LogicalKeyboardKey.enter);
    await key(LogicalKeyboardKey.tab);
    expect(hasPrimaryFocus(incidentsTab), isTrue);
    await key(LogicalKeyboardKey.tab);
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText))
          .focusNode
          .hasPrimaryFocus,
      isTrue,
    );
    await back();
    expect(hasPrimaryFocus(incidentsTab), isTrue);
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

  testWidgets('ui2_direct_navigation_and_the_existing_alert_list', (
    tester,
  ) async {
    await start(tester, path: '/incidents');
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
    expect(find.text('CPU high'), findsNothing);
    await tab(tester, 'alerts');
    await tester.enterText(find.byType(TextField), 'cpu');
    await tester.pump();
    expect(find.text('CPU high'), findsOneWidget);
    expect(find.text('Disk full'), findsNothing);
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
    ('tab', 'incidents'),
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
          timers.timers
              .singleWhere(
                (timer) =>
                    timer.isActive &&
                    timer.duration == const Duration(milliseconds: 500),
              )
              .fire();
          await tester.pumpAndSettle();
        }
      }
      final target = switch (place) {
        'tab' => find.byKey(const ValueKey('tab-incidents')),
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

      for (var i = 0; i < 12 && !hasFocus(); i++) {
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
}
