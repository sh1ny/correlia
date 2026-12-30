import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/main.dart';
import 'package:correlia_flutter/src/console_foundation.dart';
import 'package:correlia_flutter/src/console_reading_position.dart';
import 'package:correlia_flutter/src/console_source_ids.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';
import 'session_fakes.dart';
import 'sign_in_fakes.dart';

const _sourceA = '3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7';
const _sourceB = '2a089cd2-ca14-4209-bee1-7f11c9e70d02';
const _collision = 'b3309a10-ffa7-4622-98af-cc124e5c91d7';
const _name = 'icinga-fra';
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

  Future<void> loadFont(WidgetTester tester) => tester.runAsync(
    (FontLoader('Atkinson Hyperlegible Next')..addFont(
          rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'),
        ))
        .load,
  );

  /// Selects everything around [part] and returns what Ctrl+C copies.
  Future<String?> copyAll(WidgetTester tester, Finder part) async {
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
    addTearDown(
      () => binding.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final start = tester.getTopLeft(part) + const Offset(1, 8);
    final mouse = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveTo(start + const Offset(20, 0));
    await tester.pump();
    await mouse.up();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    return clipboard;
  }

  /// The painted style of the text that starts with the first piece of [name].
  TextStyle painted(WidgetTester tester, String name) {
    final text = sourceIdSegments(name).first;
    TextStyle? style;
    for (final paragraph in tester.renderObjectList<RenderParagraph>(
      find.byType(RichText),
    )) {
      paragraph.text.visitChildren((span) {
        if (span is TextSpan && (span.text?.startsWith(text) ?? false)) {
          style = paragraph.text.style!.merge(span.style);
        }
        return style == null;
      });
    }
    return style ?? (throw TestFailure('No text starts with $text'));
  }

  ConsoleColors colorsOf(WidgetTester tester) =>
      ConsoleColors.of(tester.element(find.byType(ConsoleSourceLabel).first));

  void nameSources() {
    alerts.initial = alerts.initial.copyWith(
      alerts: [
        alerts.initial.alerts.first.copyWith(sourceName: _name),
        alerts.initial.alerts.last,
      ],
    );
  }

  group('SN9 Named source selection and speech', () {
    const spoken = 'Source $_name, ID $_sourceA';
    const rowLabel = 'critical: Disk array alarm; source $_name';

    testWidgets('a wide table shows the name alone until Show full', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        nameSources();
        await loadFont(tester);
        await boot(tester, 1440);
        final colors = colorsOf(tester);
        final cell = find.byType(ConsoleSourceLabel).first;
        void short() {
          expect(find.text(_name), findsOneWidget);
          expect(find.bySemanticsLabel('Source $_name'), findsOneWidget);
          expect(find.byTooltip('$_name, ID $_sourceA'), findsOneWidget);
          expect(find.bySemanticsLabel(RegExp(_sourceA)), findsNothing);
          expect(find.text('4e5c91d7'), findsNothing);
          expect(find.bySemanticsLabel(rowLabel), findsOneWidget);
          expect(painted(tester, _name).color, colors.ink);
          expect(tester.getSize(cell).height, lessThan(25));
        }

        short();
        await tester.tap(find.bySemanticsLabel('Show full source IDs'));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(spoken), findsOneWidget);
        expect(find.bySemanticsLabel(rowLabel), findsOneWidget);
        expect(find.byTooltip('$_name, ID $_sourceA'), findsNothing);
        expect(find.text('$_name ID'), findsOneWidget);
        final first = find.text('3f8c1d52-');
        expect(
          tester.getTopLeft(first).dy,
          greaterThan(tester.getTopLeft(find.text('$_name ID')).dy + 15),
        );
        expect(tester.getTopLeft(first).dx, tester.getTopLeft(cell).dx);
        for (final (text, color) in [
          (_name, colors.ink),
          ('ID', colors.muted),
          ('3f8c1d52-', colors.muted),
        ]) {
          expect(painted(tester, text).color, color, reason: text);
          expect(painted(tester, text).fontSize, 15, reason: text);
        }
        expect(tester.getSize(cell).height, closeTo(3 * 20, 6));
        expect(await copyAll(tester, first), _sourceA);
        await tester.tap(find.bySemanticsLabel('Show short source IDs'));
        await tester.pumpAndSettle();
        short();
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('narrow lists always show the ID with the name', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        nameSources();
        await loadFont(tester);
        await boot(tester, 1216);
        final first = find.text('3f8c1d52-');
        for (final (width, below) in [
          (1216.0, false),
          (900.0, false),
          // A list too narrow for both on one line.
          (760.0, true),
          (699.0, true),
          (390.0, true),
          (320.0, true),
        ]) {
          await size(tester, width);
          final at = 'window $width';
          final name = tester.getRect(find.text(_name));
          expect(find.bySemanticsLabel(spoken), findsOneWidget, reason: at);
          expect(find.bySemanticsLabel(rowLabel), findsOneWidget, reason: at);
          expect(find.byTooltip('$_name, ID $_sourceA'), findsNothing);
          expect(find.text('Show full'), findsNothing);
          final id = tester.getRect(first);
          final word = tester.getRect(find.text('ID\u00a0').first);
          expect(word.center.dy, closeTo(id.center.dy, 1), reason: at);
          expect(id.left, closeTo(word.right, 1), reason: at);
          if (below) {
            expect(word.top, greaterThan(name.center.dy), reason: at);
            expect(word.left, name.left, reason: at);
          } else {
            expect(word.center.dy, closeTo(name.center.dy, 1), reason: at);
            expect(word.left, closeTo(name.right + 8, 1), reason: at);
          }
          expect(
            tester.getRect(find.text('2de84e5c91d7')).center.dy,
            closeTo(id.center.dy + (width == 320 || width == 760 ? 20 : 0), 1),
            reason: at,
          );
          expect(tester.takeException(), isNull, reason: at);
        }
        expect(await copyAll(tester, first), _sourceA);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('members keep their size, links and quiet departed text', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        incidents.initial = window([
          incident('1', members: 3),
          incident('2'),
        ]);
        incidents.details.add(
          () async => members([
            member('1', summary: 'Storage member').copyWith(
              source: _sourceA,
              sourceName: _name,
              alsoIn: ['2'],
            ),
            member(
              '2',
              summary: 'Moved member',
              active: false,
              departure: 'merge',
              destination: '2',
            ).copyWith(source: _sourceB, sourceName: 'am-prod'),
            member('3', summary: null),
          ]),
        );
        await boot(tester, 1440);
        await tab(tester, 'incidents');
        await open(tester);
        final colors = colorsOf(tester);
        for (final full in [false, true]) {
          if (full) {
            await tester.tap(find.bySemanticsLabel('Show full source IDs'));
            await tester.pumpAndSettle();
          }
          for (final (name, id, color) in [
            (_name, _sourceA, colors.ink),
            ('am-prod', _sourceB, colors.muted),
          ]) {
            expect(
              find.bySemanticsLabel('Source $name${full ? ', ID $id' : ''}'),
              findsOneWidget,
            );
            final style = painted(tester, name);
            expect((style.color, style.fontSize), (color, full ? 14 : 15));
          }
          expect(find.bySemanticsLabel('Source unknown'), findsOneWidget);
          expect(find.bySemanticsLabel('Also in incident 2'), findsOneWidget);
          expect(find.bySemanticsLabel('Moved to incident 2'), findsOneWidget);
          expect(
            tester.getSize(find.byType(ConsoleSourceLabel).first).width,
            lessThanOrEqualTo(full ? 160 : 120),
          );
        }
        await size(tester, 1216);
        expect(painted(tester, _name).fontSize, 14);
        expect(painted(tester, _name).color, colors.ink);
        expect(painted(tester, 'am-prod').color, colors.muted);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('long names wrap at hyphens, then inside, in every layout', (
      tester,
    ) async {
      final stem = List.filled(63, 'W').join();
      const rack = 'icinga-frankfurt-rack-monitoring-2';
      final platform = tester.platformDispatcher;
      addTearDown(platform.clearAllTestValues);
      final names = ['${stem}A', '${stem}B', rack, 'site-1-2-3-4-5-6-7-8-9'];
      final rows = [
        for (final (i, name) in names.indexed)
          member('$i', summary: 'Member $i').copyWith(
            source: '$i$i$i$i$i$i$i$i-1111-4111-8111-11111111111$i',
            sourceName: name,
          ),
      ];
      incidents.details.add(() async => members(rows));
      await loadFont(tester);
      await boot(tester, 1440);
      await tab(tester, 'incidents');
      await open(tester);
      void whole(String at) {
        expect(tester.takeException(), isNull, reason: at);
        for (final label in find.byType(ConsoleSourceLabel).evaluate()) {
          final box = tester.getRect(find.byWidget(label.widget));
          for (final text in tester.renderObjectList<RenderParagraph>(
            find.descendant(
              of: find.byWidget(label.widget),
              matching: find.byType(RichText),
            ),
          )) {
            expect(text.didExceedMaxLines, isFalse, reason: at);
            final rect = text.localToGlobal(Offset.zero) & text.size;
            expect(rect.right, lessThanOrEqualTo(box.right + .1), reason: at);
            expect(rect.bottom, lessThanOrEqualTo(box.bottom + .1), reason: at);
          }
        }
      }

      whole('wide');
      final cell = find.byWidgetPredicate(
        (w) => w is ConsoleSourceLabel && w.name == rack,
      );
      // Two lines of 20 px: no break inside a piece, and one before the digit.
      expect(tester.getSize(cell).height, lessThan(45));
      await tester.tap(find.bySemanticsLabel('Show full source IDs'));
      await tester.pumpAndSettle();
      whole('wide, full');
      platform.platformBrightnessTestValue = Brightness.dark;
      platform.textScaleFactorTestValue = 2;
      for (final width in [1440.0, 390.0, 320.0]) {
        await size(tester, width);
        final view = find.byType(CustomScrollView).last;
        await tester.drag(view, const Offset(0, 9000));
        await tester.pumpAndSettle();
        for (final name in names) {
          await tester.scrollUntilVisible(
            find.byWidgetPredicate(
              (w) => w is ConsoleSourceLabel && w.name == name,
            ),
            100,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pumpAndSettle();
          whole('$name at $width and 200%');
          final shown = tester
              .renderObjectList<RenderParagraph>(
                find.descendant(
                  of: find.byWidgetPredicate(
                    (w) => w is ConsoleSourceLabel && w.name == name,
                  ),
                  matching: find.byType(RichText),
                ),
              )
              .map((p) => p.text.toPlainText(includePlaceholders: false))
              .join();
          expect(shown, contains(name), reason: '$width');
        }
      }
    });
  });

  testWidgets(
    'ui36 a collision spells out only the unnamed source until it has a name',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        nameSources();
        incidents.details.add(
          () async => members([
            member('1').copyWith(source: _collision),
            member('2').copyWith(source: _sourceA, sourceName: _name),
          ]),
        );
        await boot(tester, 1440);
        await tab(tester, 'incidents');
        await open(tester);
        expect(_full(_collision), findsOneWidget);
        expect(tester.getSize(_full(_collision)).width, 160);
        expect(find.bySemanticsLabel('Source $_name'), findsOneWidget);
        await tab(tester, 'alerts');
        expect(find.text(_name), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp(_sourceA)), findsNothing);
        alerts.initial = alerts.initial.copyWith(
          alerts: [
            alerts.initial.alerts.first.copyWith(sourceName: null),
            alerts.initial.alerts.last,
          ],
        );
        for (var i = 0; i < 3; i++) {
          // Both lists share the fake timers, so tick each of them.
          for (final timer in timers.timers.toList()) {
            if (timer.isActive &&
                timer.duration == const Duration(seconds: 10)) {
              timer.fire();
            }
          }
          await tester.pumpAndSettle();
        }
        expect(_full(_sourceA), findsOneWidget);
        expect(find.text(_name), findsNothing);
      } finally {
        semantics.dispose();
      }
    },
  );
}
