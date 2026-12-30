import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/main.dart';
import 'package:correlia_flutter/src/console_reading_position.dart';
import 'package:correlia_flutter/src/console_source_ids.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';
import 'session_fakes.dart';
import 'sign_in_fakes.dart';

const _sourceA = '3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7';
const _sourceB = '2a089cd2-ca14-4209-bee1-7f11c9e70d02';
const _collision = 'b3309a10-ffa7-4622-98af-cc124e5c91d7';
const _digits = '11111111-2222-3333-4444-555555555555';

Finder _full(String id) => find.bySemanticsLabel('Source $id');

void main() {
  late FakeConsoleApi alerts;
  late FakeIncidentApi incidents;
  late FakeTimers timers;
  setUp(() {
    timers = FakeTimers();
    alerts = FakeConsoleApi()
      ..initial = AlertSnapshot(
        accessStamp: 'a',
        alerts: [
          alertView(
            1,
            severity: 'critical',
            summary: 'Disk array alarm',
          ).copyWith(sourceInstance: _sourceA),
          alertView(
            2,
            summary: 'Network latency',
          ).copyWith(sourceInstance: _sourceB),
        ],
        omittedCount: 0,
        cursor: 'v1.1.0',
      );
    incidents = FakeIncidentApi()
      ..initial = window([incident('1', members: 2)]);
  });
  tearDown(() async {
    await alerts.close();
    await incidents.close();
  });

  Future<void> size(WidgetTester tester, double width) async {
    await tester.binding.setSurfaceSize(Size(width, 900));
    await tester.pumpAndSettle();
  }

  Future<void> boot(WidgetTester tester, double width) async {
    await size(tester, width);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.defaultRouteNameTestValue = '/alerts';
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    await tester.pumpWidget(
      CorreliaApp(
        alertsApi: alerts,
        incidentsApi: incidents,
        sessionApi: FakeSessionApi(who: person('ada@example.org')),
        timerFactory: timers.create,
        clock: () => testNow,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String name) async {
    if (menuButton.evaluate().isNotEmpty) await openMenu(tester);
    await tester.tap(find.byKey(ValueKey('tab-$name')));
    await followed(tester);
    await settle(tester);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tester.pumpAndSettle();
  }

  group('ui36_source_ids_are_unambiguous_and_findable', () {
    testWidgets(
      'wide abbreviation is readable, selectable, searchable and honest in semantics',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await boot(tester, 1440);
          expect(find.text('4e5c91d7'), findsOneWidget);
          expect(_full(_sourceA), findsNothing);
          expect(find.byTooltip(_sourceA), findsOneWidget);
          expect(
            find.bySemanticsLabel(
              'critical: Disk array alarm; source ending 4e5c91d7',
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel('Source ending 4e5c91d7'),
            findsOneWidget,
          );
          expect(
            find.ancestor(
              of: find.text('4e5c91d7'),
              matching: find.byType(TextButton),
            ),
            findsNothing,
          );
          expect(
            find.ancestor(
              of: find.text('4e5c91d7'),
              matching: find.byType(SelectionArea),
            ),
            findsOneWidget,
          );
          await tester.enterText(find.byType(TextField), '4E5C91D7');
          await tester.pumpAndSettle();
          expect(find.text('Disk array alarm'), findsOneWidget);
          expect(find.text('Network latency'), findsNothing);
          await tester.enterText(find.byType(TextField), _sourceA);
          await tester.pumpAndSettle();
          expect(find.text('Disk array alarm'), findsOneWidget);
          expect(find.text('Network latency'), findsNothing);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'narrow layouts keep the actual ID below its summary on both lists',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          incidents.details.add(
            () async => members([
              member('1', summary: 'Storage member').copyWith(source: _sourceA),
              member('2', summary: null),
            ]),
          );
          await boot(tester, 1216);
          expect(find.text('Source'), findsNothing);
          expect(find.text('Show full'), findsNothing);
          expect(
            tester.getTopLeft(_full(_sourceA)).dy,
            greaterThan(tester.getTopLeft(find.text('Disk array alarm')).dy),
          );
          await size(tester, 1217);
          expect(find.text('Source'), findsOneWidget);
          expect(find.text('4e5c91d7'), findsOneWidget);
          await size(tester, 390);
          expect(_full(_sourceA), findsOneWidget);
          await tab(tester, 'incidents');
          await open(tester);
          await tester.scrollUntilVisible(
            _full(_sourceA),
            100,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pumpAndSettle();
          expect(find.text('Source'), findsNothing);
          expect(_full(_sourceA), findsOneWidget);
          expect(
            tester.getTopLeft(_full(_sourceA)).dy,
            greaterThan(tester.getTopLeft(find.text('Storage member')).dy),
          );
          expect(find.bySemanticsLabel('Source $_sourceA'), findsOneWidget);
          await tester.drag(
            find.byType(CustomScrollView).last,
            const Offset(0, -340),
          );
          await tester.pumpAndSettle();
          expect(
            find.text('Details of this alert have expired'),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel('Source unknown'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets('one keyboard control switches both tables and keeps focus', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        incidents.details.add(
          () async => members([
            member('1', summary: 'Storage member').copyWith(source: _sourceB),
          ]),
        );
        await boot(tester, 1440);
        final toggle = find.bySemanticsLabel('Show full source IDs');
        expect(toggle, findsOneWidget);
        final toggleButton = find.ancestor(
          of: toggle,
          matching: find.byType(TextButton),
        );
        await tester.tap(find.byType(TextField));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final focus = tester.widget<TextButton>(toggleButton).focusNode!;
        expect(focus.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(_full(_sourceA), findsOneWidget);
        expect(focus.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.text('4e5c91d7'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Show full source IDs'));
        await tester.pumpAndSettle();
        await tab(tester, 'incidents');
        await open(tester);
        expect(_full(_sourceB), findsOneWidget);
        expect(find.bySemanticsLabel('Show short source IDs'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Show short source IDs'));
        await tester.pumpAndSettle();
        expect(find.text('c9e70d02'), findsOneWidget);
        await tab(tester, 'alerts');
        expect(find.text('4e5c91d7'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets(
      'cross-tab collisions stay full after the other row leaves its list',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          incidents.details.add(
            () async => members([member('1').copyWith(source: _collision)]),
          );
          await boot(tester, 1217);
          expect(find.text('4e5c91d7'), findsOneWidget);
          await tab(tester, 'incidents');
          await open(tester);
          expect(_full(_collision), findsOneWidget);
          expect(tester.getSize(_full(_collision)).width, 160);
          expect(
            tester.getTopLeft(find.text('b3309a10-')).dy,
            lessThan(tester.getTopLeft(find.text('cc124e5c91d7')).dy),
          );
          expect(find.bySemanticsLabel('Source $_collision'), findsOneWidget);
          await open(tester);
          await tab(tester, 'alerts');
          expect(_full(_sourceA), findsOneWidget);
          expect(find.text('4e5c91d7'), findsNothing);
          expect(find.text('c9e70d02'), findsOneWidget);
          expect(
            find.bySemanticsLabel(
              'critical: Disk array alarm; source $_sourceA',
            ),
            findsOneWidget,
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets('a reply arriving after denial cannot create a collision', (
      tester,
    ) async {
      final late = Completer<ConsoleIncidentMembers>();
      incidents.details.add(() => late.future);
      await boot(tester, 1440);
      await tab(tester, 'incidents');
      await open(tester);
      alerts.failure = ConsoleAccessDeniedException(
        message: 'Console access denied',
      );
      alerts.streams.single.add(FeedWakeUp());
      await tester.pumpAndSettle();
      expect(find.text('This console does not have access'), findsOneWidget);
      alerts.failure = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      late.complete(members([member('1').copyWith(source: _collision)]));
      await tester.pumpAndSettle();
      await tab(tester, 'alerts');
      expect(find.text('4e5c91d7'), findsOneWidget);
      expect(_full(_sourceA), findsNothing);
    });

    testWidgets('the compact alert table keeps a source ID on one line', (
      tester,
    ) async {
      await tester.runAsync(
        (FontLoader('Atkinson Hyperlegible Next')..addFont(
              rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'),
            ))
            .load,
      );
      await boot(tester, 760);
      expect(
        {
          for (final part in sourceIdSegments(_sourceA))
            tester.getTopLeft(find.text(part).first).dy,
        },
        hasLength(1),
      );
    });

    testWidgets(
      'copying a wrapped all-digit ID adds no invisible characters or line breaks',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final binding =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        String? clipboard;
        binding.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
          }
          return null;
        });
        try {
          await tester.runAsync(() async {
            final font = FontLoader('Atkinson Hyperlegible Next')
              ..addFont(
                rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'),
              );
            await font.load();
          });
          incidents.details.add(
            () async => members([member('1').copyWith(source: _digits)]),
          );
          await boot(tester, 1217);
          await tab(tester, 'incidents');
          await open(tester);
          await tester.tap(find.bySemanticsLabel('Show full source IDs'));
          await tester.pumpAndSettle();
          final first = find.text('11111111-');
          final last = find.text('555555555555');
          final lines = {
            for (final part in [
              '11111111-',
              '2222-',
              '3333-',
              '4444-',
              '555555555555',
            ])
              tester.getTopLeft(find.text(part)).dy,
          };
          expect(lines, hasLength(2));
          final start = tester.getTopLeft(first) + const Offset(1, 8);
          final end = Offset(
            tester.getTopRight(_full(_digits)).dx,
            tester.getTopLeft(last).dy + 8,
          );
          expect(end.dy, greaterThan(start.dy));
          final mouse = await tester.startGesture(
            start,
            kind: PointerDeviceKind.mouse,
          );
          await mouse.moveTo(start + const Offset(20, 0));
          await tester.pump();
          await mouse.moveTo(end);
          await tester.pump();
          await mouse.up();
          await tester.pump();
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pump();
          expect(clipboard, _digits);
        } finally {
          binding.setMockMethodCallHandler(SystemChannels.platform, null);
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'mode changes preserve an alert row and the hidden tab member at their reading offsets',
      (tester) async {
        alerts.initial = AlertSnapshot(
          accessStamp: 'a',
          alerts: [
            for (var id = 1; id <= 50; id++)
              alertView(
                id,
                summary: 'Alert $id',
              ).copyWith(sourceInstance: _sourceA),
          ],
          omittedCount: 0,
          cursor: 'v1.1.0',
        );
        incidents.initial = window([incident('1', members: 50)]);
        incidents.details.add(
          () => Future.value(
            members([
              for (var id = 1; id <= 50; id++)
                member('$id', summary: 'Member $id').copyWith(source: _sourceB),
            ]),
          ),
        );
        await boot(tester, 1217);
        await tab(tester, 'incidents');
        await open(tester);
        await tester.drag(
          find.byType(CustomScrollView).last,
          const Offset(0, -630),
        );
        await tester.pumpAndSettle();
        Finder rowFor(String text) => find.ancestor(
          of: find.text(text),
          matching: find.byType(ConsoleReadingRow),
        );
        (String, double) visible(String prefix, double top) {
          (String, double)? result;
          for (final text in tester.widgetList<Text>(find.byType(Text))) {
            final label = text.data;
            if (label == null || !label.startsWith(prefix)) continue;
            final rect = tester.getRect(rowFor(label));
            if (rect.bottom > top && (result == null || rect.top < result.$2)) {
              result = (label, rect.top);
            }
          }
          return result ?? (throw TestFailure('No row visible for $prefix'));
        }

        final header = tester.getRect(find.byKey(const ValueKey('incident-1')));
        final readingMember = visible('Member ', header.bottom);
        await tab(tester, 'alerts');
        await tester.drag(find.byType(ListView), const Offset(0, -570));
        await tester.pumpAndSettle();
        final readingAlert = visible(
          'Alert ',
          tester.getTopLeft(find.byType(ListView)).dy,
        );
        await tester.tap(find.text('Show full'));
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(rowFor(readingAlert.$1)).dy,
          closeTo(readingAlert.$2, 1),
        );
        await tab(tester, 'incidents');
        expect(
          tester.getTopLeft(rowFor(readingMember.$1)).dy,
          closeTo(readingMember.$2, 1),
        );
      },
    );
  });
}
