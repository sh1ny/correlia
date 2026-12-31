import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/main.dart';
import 'package:correlia_flutter/src/console_foundation.dart';
import 'package:correlia_flutter/src/console_reading_position.dart';
import 'package:correlia_flutter/src/incident_list_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';
import 'session_fakes.dart';
import 'sign_in_fakes.dart';

const _source = '27e8a60d-b41f-4c73-9e52-0f9d38c6ab27';
const _collision = 'a126b882-1bf0-43a8-9194-17fa38c6ab27';
const _other = '8d19b421-a5e4-4717-9fad-488d64a0e35d';
const _ending = '38c6ab27';
const _named = 'core-monitoring';
const _name = 'icinga-fra';

ConsoleIncidentView _looksLike(
  String id,
  String? namespace, {
  String status = 'open',
  int count = 2,
  String rule = 'service-down',
}) =>
    incident(
      id,
      status: status,
      members: count,
      firing: status == 'open' ? count : 0,
      rule: rule,
    ).copyWith(
      namespace: namespace,
      parts: [
        ...incident('1').parts,
        ...incident(
          '1',
        ).parts.map((p) => p.copyWith(selector: 'labels.site', value: 'fra2')),
      ],
    );

void main() {
  late FakeConsoleApi alerts;
  late FakeIncidentApi incidents;
  late FakeTimers timers;
  setUp(() {
    alerts = FakeConsoleApi()
      ..initial = AlertSnapshot(
        accessStamp: 'a',
        alerts: [
          alertView(
            1,
            summary: 'Primary source alert',
          ).copyWith(sourceInstance: _source),
        ],
        omittedCount: 0,
        cursor: 'v1.1.0',
      );
    incidents = FakeIncidentApi();
    timers = FakeTimers();
  });
  tearDown(() async {
    await alerts.close();
    await incidents.close();
  });

  Future<void> loadConsoleFont(WidgetTester tester) => tester.runAsync(
    () async {
      final font = FontLoader('Atkinson Hyperlegible Next')
        ..addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'));
      await font.load();
    },
  );

  Future<void> size(WidgetTester tester, double width) async {
    // 720 px for the list below two lines of controls.
    await tester.binding.setSurfaceSize(Size(width, 940));
    await tester.pumpAndSettle();
  }

  Future<void> start(
    WidgetTester tester,
    List<ConsoleIncidentView> rows, {
    double width = 1440,
    String path = '/incidents',
  }) async {
    incidents.initial = window(rows);
    await size(tester, width);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final urls = PlatformRouteInformationProvider(
      initialRouteInformation: RouteInformation(uri: Uri.parse(path)),
    );
    addTearDown(urls.dispose);
    await tester.pumpWidget(
      CorreliaApp(
        routeInformationProvider: urls,
        alertsApi: alerts,
        incidentsApi: incidents,
        sessionApi: FakeSessionApi(who: person('ada@example.org')),
        clock: () => testNow,
        timerFactory: timers.create,
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(ValueKey('incident-$id'));
  String label(WidgetTester tester, String id) =>
      tester.getSemantics(row(id)).label;
  Finder inRow(String id, Finder child) =>
      find.descendant(of: row(id), matching: child);
  Future<void> open(WidgetTester tester, String id) async {
    await tester.ensureVisible(row(id));
    await tester.pump();
    await tester.tap(row(id));
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String name) async {
    if (menuButton.evaluate().isNotEmpty) await openMenu(tester);
    await tester.tap(find.byKey(ValueKey('tab-$name')));
    await followed(tester);
    await settle(tester);
    await tester.pumpAndSettle();
  }

  Future<void> update(
    WidgetTester tester,
    List<ConsoleIncidentView> rows,
  ) async {
    incidents.initial = window(rows);
    await tester
        .widget<IncidentListPage>(find.byType(IncidentListPage))
        .controller
        .pull();
    await tester.pumpAndSettle();
  }

  testWidgets('ui37_look_alike_labels_follow_displayed_rows', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final first = _looksLike('1', _source);
      final same = _looksLike('2', _source);
      final split = _looksLike('6', _other).copyWith(splitFrom: '1');
      // The person may not see where these two were split off from.
      final hidden = [
        for (final (id, status) in [('7', 'open'), ('8', 'resolved')])
          _looksLike(id, _other, status: status).copyWith(
            admissionEnd: 'split',
          ),
      ];
      final differentRule = _looksLike('3', null, rule: 'another-rule');
      final ended = _looksLike('4', _named, status: 'resolved');
      final any = _looksLike('5', null, status: 'resolved');
      final rows = [first, same, split, ...hidden, differentRule];
      await loadConsoleFont(tester);
      await start(tester, rows);
      expect(label(tester, '1'), isNot(contains('source ending')));
      expect(label(tester, '2'), isNot(contains('source ending')));
      await open(tester, '1');
      await update(tester, [...rows, ended, any]);
      expect(find.text('Show changes'), findsOneWidget);
      expect(row('4'), findsNothing);
      expect(label(tester, '1'), isNot(contains('source ending')));
      await tester.tap(find.text('Show changes'));
      await tester.pumpAndSettle();
      expect(
        label(tester, '1'),
        contains('site = fra2, source ending $_ending.'),
      );
      expect(
        label(tester, '2'),
        contains('site = fra2, source ending $_ending.'),
      );
      expect(label(tester, '3'), isNot(contains('any source')));
      for (final id in ['6', '7', '8']) {
        expect(label(tester, id), contains('site = fra2.'));
        expect(label(tester, id), isNot(contains('site = fra2, source')));
      }
      expect(label(tester, '4'), contains('site = fra2, namespace $_named.'));
      expect(label(tester, '5'), contains('site = fra2, any source.'));
      final wide = inRow('1', find.textContaining('site = fra2'));
      final short = inRow('1', find.byTooltip(_source));
      expect(tester.getCenter(short).dy, closeTo(tester.getCenter(wide).dy, 1));
      await size(tester, 1216);
      expect(
        tester.getTopLeft(short).dy,
        greaterThan(tester.getTopLeft(wide).dy),
      );
      await size(tester, 390);
      expect(inRow('1', find.text('source $_ending')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await size(tester, 1440);
      await update(tester, rows);
      expect(label(tester, '1'), contains('source ending $_ending.'));
      await tester.tap(find.text('Show changes'));
      await tester.pumpAndSettle();
      expect(label(tester, '1'), isNot(contains('source ending')));
      expect(row('4'), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('UI29 rows follow the list width in both themes', (tester) async {
    await loadConsoleFont(tester);
    final platform = tester.platformDispatcher;
    addTearDown(platform.clearAllTestValues);
    final rows = [
      incident('1043', firing: 9640, members: 10000).copyWith(
        peakSeverity: 'critical',
        owner: 'network-operations-east@example.test',
        openedAt: testNow.subtract(const Duration(days: 3)),
      ),
      incident('1049').copyWith(splitFrom: '1044', wasReopened: true),
      incident('1038', status: 'closed', firing: 0).copyWith(
        mergedInto: '1023',
        peakSeverity: 'critical',
      ),
    ];
    await start(tester, rows);
    final counted = <double>{};
    for (final (width, list) in [
      (320.0, 320.0),
      (390.0, 390.0),
      (699.0, 699.0),
      (700.0, 700.0),
      (701.0, 701.0),
      (759.0, 759.0),
      (760.0, 760.0),
      (900.0, 900.0),
      (901.0, 685.0),
      (975.0, 759.0),
      (976.0, 760.0),
      (1000.0, 784.0),
      (1001.0, 785.0),
      (1050.0, 834.0),
      (1093.0, 877.0),
      (1216.0, 1000.0),
      (1217.0, 1001.0),
      (1316.0, 1100.0),
      (1317.0, 1101.0),
      (1366.0, 1150.0),
      (1399.0, 1183.0),
      (1400.0, 1184.0),
      (1440.0, 1224.0),
    ]) {
      for (final (dark, scale) in [
        (false, 1.0),
        (true, 1.0),
        (false, 1.5),
        (true, 2.0),
      ]) {
        platform.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        platform.textScaleFactorTestValue = scale;
        await size(tester, width);
        final at = 'window $width at $scale×';
        expect(tester.takeException(), isNull, reason: at);
        // Enlarged text can move the navigation behind its menu.
        final actual = tester.getSize(find.byType(IncidentListPage)).width;
        if (scale == 1) expect(actual, list);
        final effective = actual / scale;
        final (phone, oneLine) = (effective < 760, effective >= 1184);
        expect(
          find.text('Severity now'),
          phone ? findsNothing : findsOneWidget,
          reason: at,
        );
        expect(
          find.text('Last change'),
          oneLine ? findsOneWidget : findsNothing,
          reason: at,
        );
        for (final id in ['1043', '1049', '1038']) {
          if (row(id).evaluate().isEmpty) continue;
          final box = tester.getRect(row(id));
          expect(
            box.height,
            greaterThanOrEqualTo(
              (oneLine
                      ? 40
                      : phone
                      ? 128
                      : 56) *
                  scale,
            ),
            reason: '$id, $at',
          );
          for (final element in inRow(
            id,
            find.byType(RichText),
          ).evaluate().toList()) {
            final text = element.renderObject! as RenderParagraph;
            final words = text.text.toPlainText();
            if (scale > 1 || !words.contains(RegExp('host|@|service'))) {
              expect(text.didExceedMaxLines, isFalse, reason: '$words, $at');
            }
            final bounds = text.localToGlobal(Offset.zero) & text.size;
            expect(bounds.left, greaterThanOrEqualTo(box.left), reason: at);
            expect(
              bounds.right,
              lessThanOrEqualTo(box.right),
              reason: '$words, $at',
            );
            if (words.contains('firing')) {
              counted.add(list);
              expect(words, contains(RegExp('of [0-9,]+\u00a0firing')));
            }
          }
        }
      }
    }
    expect(counted, contains(1184));
  });

  testWidgets(
    'UI29 expanded members and edges follow list width at 901 and 915',
    (tester) async {
      await loadConsoleFont(tester);
      incidents.details.add(() async => members([member('1')]));
      await start(tester, [incident('1')], width: 901);
      await open(tester, '1');
      for (final (width, narrow) in [
        (901.0, true),
        (915.0, true),
        (916.0, false),
      ]) {
        await size(tester, width);
        final list = tester.getRect(find.byType(IncidentListPage));
        final severity = tester.getRect(
          inRow('1', find.byType(ConsoleSeverity)),
        );
        expect(severity.left - list.left, narrow ? 16 : 24);
        expect(find.text('State'), narrow ? findsNothing : findsOneWidget);
        expect(
          find.textContaining('Joined '),
          narrow ? findsOneWidget : findsNothing,
        );
        final opening = tester.getRect(
          find.textContaining(
            'put these alerts together',
            findRichText: true,
          ),
        );
        expect(opening.left - list.left, narrow ? 16 : 56);
      }
    },
  );

  testWidgets('ui37 keeps the member being read below a pinned heading', (
    tester,
  ) async {
    final first = _looksLike('1', _named);
    final second = incident('2', members: 50);
    final twin = _looksLike('3', null, status: 'resolved');
    final alerts = [
      for (var i = 1; i <= 50; i++) member('$i', summary: 'Member $i'),
    ];
    incidents.details.add(() async => members(alerts));
    await start(tester, [first, second], width: 820);
    await open(tester, '2');
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -630),
    );
    await tester.pumpAndSettle();
    Finder memberRow(String text) => find.ancestor(
      of: find.text(text),
      matching: find.byType(ConsoleReadingRow),
    );
    final bottom = tester.getBottomLeft(row('2')).dy;
    final reading = alerts.map((m) => m.summary!).firstWhere((summary) {
      final finder = memberRow(summary);
      return finder.evaluate().isNotEmpty &&
          tester.getBottomLeft(finder).dy > bottom;
    });
    final position = tester.getTopLeft(memberRow(reading)).dy;
    await update(tester, [first, second, twin]);
    await tester.tap(find.text('Show changes'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(memberRow(reading)).dy, closeTo(position, 1));
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, 1000),
    );
    await tester.pumpAndSettle();
    expect(inRow('1', find.text('namespace $_named')), findsOneWidget);
  });

  testWidgets('ui37 reserves the values before placing a short label', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final rule = 'rule-${List.filled(59, 'k').join()}';
      final first = _looksLike('1', _source, rule: rule);
      final any = _looksLike('2', null, rule: rule);
      final named = _looksLike('3', _named, rule: rule);
      final shortValues = [
        ConsoleIncidentPart(
          selector: 'a',
          value: 'b',
          shortened: false,
          hashed: false,
        ),
      ];
      final short = first.copyWith(id: '4', parts: shortValues);
      final shortAny = any.copyWith(id: '5', parts: shortValues);
      await loadConsoleFont(tester);
      await start(tester, [first, any, named, short, shortAny], width: 1217);
      final narrowName = label(tester, '1');
      for (final (width, sourceInline, anyInline, shortInline) in [
        (1217.0, true, true, true),
        (1316.0, true, true, true),
        (1399.0, true, true, true),
        (1400.0, false, false, false),
        (1440.0, false, false, false),
        (1560.0, false, true, true),
        (1720.0, true, true, true),
      ]) {
        await size(tester, width);
        for (final (id, text, inline) in [
          ('1', 'source $_ending', sourceInline),
          ('2', 'any source', anyInline),
          ('3', 'namespace $_named', false),
          ('4', 'source $_ending', shortInline),
        ]) {
          final scope = inRow(id, find.text(text));
          final values = inRow(
            id,
            find.text(id == '4' ? 'a = b' : 'host = host-1, site = fra2'),
          );
          final ruleStart = inRow(
            id,
            find.text(rule),
          );
          final placement = tester.getRect(scope);
          final valueBox = tester.getRect(values);
          expect(
            placement.top,
            inline ? closeTo(valueBox.top, 1) : greaterThan(valueBox.top),
            reason: '$id at $width',
          );
          if (!inline) {
            expect(placement.left, closeTo(tester.getRect(ruleStart).left, 1));
          }
          if (inline && id != '4') {
            // A shortened text ends at a whole letter inside its space.
            final cell = tester.getRect(
              find
                  .ancestor(of: values, matching: find.byType(LayoutBuilder))
                  .first,
            );
            final used = placement.right - valueBox.right;
            expect(
              cell.right - valueBox.left - used,
              greaterThanOrEqualTo(80),
            );
          }
          if (id == '4' && width == 1560) {
            expect(valueBox.width, lessThan(80));
            expect(inRow(id, find.byTooltip('a = b')), findsOneWidget);
          }
          expect(
            placement.right,
            lessThanOrEqualTo(tester.getRect(row(id)).right),
          );
        }
        expect(label(tester, '1'), narrowName);
      }
    } finally {
      semantics.dispose();
    }
  });

  group('ui38_explanation_uses_the_opening_namespace', () {
    final incoming = ConsoleIncidentRelation(
      incidentId: '2',
      kind: 'merge',
      outgoing: false,
      crossed: true,
      occurredAt: testNow,
      openedAt: testNow,
    );
    for (final (scope, count, status, suffix)
        in <(String?, int, String, String)>[
          (_source, 1, 'open', ', source ending $_ending.'),
          (_named, 2, 'resolved', ', namespace $_named.'),
          (null, 2, 'closed', '.'),
        ]) {
      testWidgets('TR21 hidden links keep the ending for $scope, $status', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        try {
          incidents.details.add(
            () async => members(
              [member('1').copyWith(source: _other)],
              related: [],
              elsewhere: true,
            ),
          );
          await start(tester, [
            _looksLike('1', scope, count: count, status: status),
          ]);
          await open(tester, '1');
          expect(
            find.bySemanticsLabel(
              'This incident has this grouping: rule service-down, '
              'labels.host = host-1 and labels.site = fra2$suffix',
            ),
            findsOneWidget,
          );
        } finally {
          semantics.dispose();
        }
      });

      testWidgets('split keeps inherited grouping for $scope and $status', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        try {
          incidents.details.add(
            () async => members(
              [
                member('1').copyWith(source: _other),
              ],
              related: [incoming],
            ),
          );
          await start(tester, [
            _looksLike(
              '1',
              scope,
              count: count,
              status: status,
            ).copyWith(splitFrom: '3'),
            _looksLike('3', scope, status: 'resolved'),
          ]);
          await open(tester, '1');
          expect(
            find.bySemanticsLabel(
              'This incident keeps the grouping of incident 3: rule service-down, labels.host = host-1 and labels.site = fra2$suffix',
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel('Source ending 64a0e35d'),
            findsOneWidget,
          );
          expect(
            find.textContaining('except those merged in', findRichText: true),
            findsNothing,
          );
          if (status == 'open') {
            expect(
              find.textContaining('New alerts do not join it automatically.'),
              findsOneWidget,
            );
          }
        } finally {
          semantics.dispose();
        }
      });
    }

    for (final (count, related, qualified)
        in <(int, List<ConsoleIncidentRelation>?, bool)>[
          (2, [incoming], true),
          (2, [incoming.copyWith(crossed: false)], true),
          (1, [incoming], false),
          (2, [incoming.copyWith(outgoing: true)], false),
          (2, null, false),
        ]) {
      testWidgets(
        'received merge qualifies only a known receiver with several alerts: $count ${related?.first.outgoing}',
        (tester) async {
          final semantics = tester.ensureSemantics();
          try {
            incidents.details.add(
              () async => members([member('1')], related: related),
            );
            await start(tester, [_looksLike('1', _source, count: count)]);
            await open(tester, '1');
            final words = count == 1
                ? 'grouped this alert by labels.host = host-1 and labels.site = fra2, and by its source ending $_ending.'
                : 'put these alerts together${qualified ? ', except those merged in,' : ''} because they share labels.host = host-1 and labels.site = fra2, and come from source ending $_ending.';
            expect(
              find.bySemanticsLabel('Rule service-down $words'),
              findsOneWidget,
            );
            expect(
              find.text(
                'Open. New matching alerts from this source still join it.',
              ),
              findsOneWidget,
            );
          } finally {
            semantics.dispose();
          }
        },
      );
    }
    testWidgets(
      'a newly loaded merge qualifies the explanation without moving the member being read',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final first = _looksLike('1', _source, count: 50);
          final data = [
            for (var i = 1; i <= 50; i++) member('$i', summary: 'Member $i'),
          ];
          incidents.details.add(() async => members(data));
          final ordinary = find.bySemanticsLabel(
            RegExp(
              r'Rule service-down put these alerts together because they share',
            ),
          );
          final qualified = find.bySemanticsLabel(
            RegExp(
              r'Rule service-down put these alerts together, except those merged in, because they share',
            ),
          );
          await start(tester, [first], width: 820);
          await open(tester, '1');
          expect(ordinary, findsOneWidget);
          await tester.drag(
            find.byType(CustomScrollView).last,
            const Offset(0, -630),
          );
          await tester.pumpAndSettle();
          Finder memberRow(String text) => find.ancestor(
            of: find.text(text),
            matching: find.byType(ConsoleReadingRow),
          );
          final bottom = tester.getBottomLeft(row('1')).dy;
          final anchor = data.map((m) => m.summary!).firstWhere((summary) {
            final finder = memberRow(summary);
            return finder.evaluate().isNotEmpty &&
                tester.getBottomLeft(finder).dy > bottom;
          });
          final offset = tester.getTopLeft(memberRow(anchor)).dy;
          incidents.refreshResult = ConsoleIncidentMemberRefresh(
            rows: [],
            related: [incoming],
          );
          await update(tester, [first.copyWith(version: '2', members: 52)]);
          expect(tester.getTopLeft(memberRow(anchor)).dy, closeTo(offset, 1));
          await tester.drag(
            find.byType(CustomScrollView).last,
            const Offset(0, 1000),
          );
          await tester.pumpAndSettle();
          expect(qualified, findsOneWidget);
          expect(ordinary, findsNothing);
        } finally {
          semantics.dispose();
        }
      },
    );

    for (final (scope, count, expected, status) in <(String?, int, String, String)>[
      (
        _source,
        2,
        ', and come from source ending $_ending.',
        'Open. New matching alerts from this source still join it.',
      ),
      (
        _source,
        1,
        ', and by its source ending $_ending.',
        'Open. New matching alerts from this source still join it.',
      ),
      (
        _named,
        2,
        ', and come from sources in namespace $_named.',
        'Open. New matching alerts from sources in this namespace still join it.',
      ),
      (
        _named,
        1,
        ', and by the namespace of its source, $_named.',
        'Open. New matching alerts from sources in this namespace still join it.',
      ),
      (null, 2, '.', 'Open. New matching alerts still join it.'),
      (null, 1, '.', 'Open. New matching alerts still join it.'),
    ]) {
      testWidgets('grouping phrase for scope $scope with $count alerts', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        try {
          await start(tester, [_looksLike('1', scope, count: count)]);
          await open(tester, '1');
          final intro = count == 1
              ? 'grouped this alert by '
              : 'put these alerts together because they share ';
          expect(
            find.bySemanticsLabel(
              'Rule service-down ${intro}labels.host = host-1 and labels.site = fra2$expected',
            ),
            findsOneWidget,
          );
          expect(find.text(status), findsOneWidget);
        } finally {
          semantics.dispose();
        }
      });
    }

    testWidgets(
      'only ordinary open admission carries the namespace, with its stored observation cutoff',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final expectedTime = testNow.toLocal().add(
            const Duration(seconds: 95),
          );
          String two(int part) => part.toString().padLeft(2, '0');
          final cutoff =
              '${two(expectedTime.hour)}:${two(expectedTime.minute)}:${two(expectedTime.second)}';
          final plain = _looksLike('1', _source).copyWith(capSeconds: 95);
          await start(tester, [plain]);
          await open(tester, '1');
          expect(
            find.text(
              'Open. New matching alerts from this source observed before $cutoff still join it.',
            ),
            findsOneWidget,
          );
          await update(tester, [
            plain.copyWith(ruleState: 'removed', version: '2'),
          ]);
          expect(
            find.text(
              'Open. Its rule was removed. Only alerts already being processed at that moment can still join automatically.',
            ),
            findsOneWidget,
          );
          await update(tester, [
            plain.copyWith(wasReopened: true, version: '3'),
          ]);
          expect(
            find.text(
              'Open. It had resolved and reopened. New matching alerts from this source observed before $cutoff still join it.',
            ),
            findsOneWidget,
          );
          await update(tester, [
            plain.copyWith(
              status: 'resolved',
              firing: 0,
              canReopen: false,
              version: '4',
            ),
          ]);
          expect(find.text('Resolved. It does not reopen.'), findsOneWidget);
          expect(
            find.bySemanticsLabel(
              RegExp(r'Rule service-down .*come from source ending 38c6ab27\.'),
            ),
            findsOneWidget,
          );
        } finally {
          semantics.dispose();
        }
      },
    );
  });

  group('ui39_namespace_ids_share_the_source_collision_rules', () {
    for (final name in [null, 'icinga-2']) {
      testWidgets(
        'copying the wrapped explanation adds no characters or line breaks'
        '${name == null ? '' : ' to a named source'}',
        (tester) async {
          final semantics = tester.ensureSemantics();
          final binding =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          String? clipboard;
          binding.setMockMethodCallHandler(SystemChannels.platform, (
            call,
          ) async {
            if (call.method == 'Clipboard.setData') {
              clipboard =
                  (call.arguments as Map<Object?, Object?>)['text'] as String?;
            }
            return null;
          });
          try {
            const id = '11111111-2222-3333-4444-555555555555';
            await loadConsoleFont(tester);
            await start(tester, [
              _looksLike('1', id).copyWith(namespaceSourceName: name),
            ], width: 320);
            await open(tester, '1');
            String sentence(String source) =>
                'Rule service-down put these alerts together because they share labels.host = host-1 and labels.site = fra2, and come from source $source.';
            final explanation = find.bySemanticsLabel(
              sentence(name == null ? id : '$name, ID $id'),
            );
            expect(explanation, findsOneWidget);
            final segments = [
              for (final text in [
                name == null ? '11111111-' : '(ID 11111111-',
                '2222-',
                '3333-',
                '4444-',
                name == null ? '555555555555.' : '555555555555).',
              ])
                find.text(text),
            ];
            expect(
              segments.map((f) => tester.getTopLeft(f).dy).toSet().length,
              greaterThan(1),
            );
            final first = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: segments.first,
                matching: find.byType(RichText),
              ),
            );
            final mouse = await tester.startGesture(
              first.localToGlobal(
                first.getOffsetForCaret(
                      TextPosition(offset: name == null ? 0 : 4),
                      Rect.zero,
                    ) +
                    const Offset(0, 8),
              ),
              kind: PointerDeviceKind.mouse,
            );
            await mouse.moveBy(const Offset(20, 0));
            await tester.pump();
            await mouse.moveTo(
              tester.getTopRight(segments.last) -
                  Offset(name == null ? 4 : 9, -8),
            );
            await tester.pump();
            await mouse.up();
            await tester.pump();
            await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
            await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
            await tester.pump();
            expect(clipboard, id);
            await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
            await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
            await tester.pump();
            expect(clipboard, sentence(name == null ? id : '$name (ID $id)'));
          } finally {
            binding.setMockMethodCallHandler(SystemChannels.platform, null);
            semantics.dispose();
          }
        },
      );
    }
    testWidgets(
      'only prose follows the toggle; a loaded namespace collision reaches Alerts',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final first = _looksLike('1', _source);
          final named = _looksLike('2', _named);
          incidents.details.add(
            () async => members([member('1').copyWith(source: _other)]),
          );
          await start(tester, [first, named]);
          await open(tester, '1');
          final prefix = RegExp(r'Rule service-down .*come from source ');
          Finder prose(String ending) => find.bySemanticsLabel(
            RegExp('${prefix.pattern}${RegExp.escape(ending)}\\.'),
          );
          expect(prose('ending $_ending'), findsOneWidget);
          expect(label(tester, '1'), contains('source ending $_ending.'));
          await tester.tap(find.bySemanticsLabel('Show full source IDs'));
          await tester.pumpAndSettle();
          expect(prose(_source), findsOneWidget);
          expect(label(tester, '1'), contains('source ending $_ending.'));
          await tester.tap(find.bySemanticsLabel('Show short source IDs'));
          await tester.pumpAndSettle();
          await size(tester, 1216);
          expect(prose(_source), findsOneWidget);
          expect(label(tester, '1'), contains('source ending $_ending.'));
          await size(tester, 1440);
          expect(prose('ending $_ending'), findsOneWidget);
          await update(tester, [first, named, _looksLike('3', _collision)]);
          expect(row('3'), findsNothing);
          expect(prose(_source), findsOneWidget);
          expect(label(tester, '1'), contains('source $_source.'));
          await tab(tester, 'alerts');
          expect(
            find.bySemanticsLabel(
              'warning: Primary source alert; source $_source',
            ),
            findsOneWidget,
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets('a namespace in a feed update counts even outside the window', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        final first = _looksLike('1', _source);
        await start(tester, [first], path: '/alerts');
        expect(
          find.bySemanticsLabel(
            'warning: Primary source alert; source ending $_ending',
          ),
          findsOneWidget,
        );
        incidents.pages.add(
          () async => changes(
            window([first]),
          ).copyWith(updates: [_looksLike('2', _collision)]),
        );
        await tester
            .widget<IncidentListPage>(
              find.byType(IncidentListPage, skipOffstage: false),
            )
            .controller
            .pull();
        await tester.pumpAndSettle();
        expect(
          find.bySemanticsLabel(
            'warning: Primary source alert; source $_source',
          ),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
    });

    testWidgets(
      'a late incident reply after refusal cannot restore a namespace collision',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await start(tester, [incident('1')]);
          final late = Completer<ConsoleIncidentFeed>();
          incidents.pages.add(() => late.future);
          final controller = tester
              .widget<IncidentListPage>(find.byType(IncidentListPage))
              .controller;
          final reading = controller.pull();
          await tester.pump();
          alerts.failure = ConsoleAccessDeniedException(
            message: 'Console access denied',
          );
          alerts.streams.single.add(FeedWakeUp());
          await tester.pumpAndSettle();
          expect(
            find.text('This console does not have access'),
            findsOneWidget,
          );
          alerts.failure = null;
          await tester.tap(find.text('Try again'));
          await tester.pumpAndSettle();
          late.complete(changes(window([_looksLike('2', _collision)])));
          await reading;
          await tester.pumpAndSettle();
          await tab(tester, 'alerts');
          expect(
            find.bySemanticsLabel(
              'warning: Primary source alert; source ending $_ending',
            ),
            findsOneWidget,
          );
        } finally {
          semantics.dispose();
        }
      },
    );
  });

  group('SN11 Named opening scope and refreshed members', () {
    const both = '$_name, ID $_source';
    ConsoleIncidentView scoped(String id, {String? name = _name}) =>
        _looksLike(id, _source).copyWith(namespaceSourceName: name);

    testWidgets('folded labels show the name alone at every width', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        final split = scoped('4').copyWith(splitFrom: '9');
        await loadConsoleFont(tester);
        await start(tester, [
          scoped('1'),
          _looksLike('2', _collision),
          _looksLike('3', _named),
          split,
          incident('5', rule: 'other').copyWith(
            namespace: _source,
            namespaceSourceName: _name,
          ),
        ]);
        for (final width in [1440.0, 1217.0, 1216.0, 760.0, 390.0]) {
          await size(tester, width);
          final at = 'window $width';
          expect(label(tester, '1'), contains('= fra2, source $_name. '));
          expect(label(tester, '2'), contains('source $_collision.'));
          expect(label(tester, '3'), contains('namespace $_named.'));
          for (final id in ['4', '5']) {
            expect(label(tester, id), isNot(contains(_name)), reason: at);
          }
          final text = inRow('1', find.text('source $_name'));
          expect(text, findsOneWidget, reason: at);
          expect(inRow('1', find.byTooltip(both)), findsOneWidget, reason: at);
          final values = inRow('1', find.textContaining('site = fra2'));
          final inline =
              tester.getCenter(text).dy - tester.getCenter(values).dy;
          expect(inline.abs() < 2, width > 1000 + 216, reason: at);
        }
        await size(tester, 1440);
        await open(tester, '1');
        await tester.tap(find.bySemanticsLabel('Show full source IDs'));
        await tester.pumpAndSettle();
        expect(inRow('1', find.text('source $_name')), findsOneWidget);
        expect(label(tester, '1'), isNot(contains(_source)));
      } finally {
        semantics.dispose();
      }
    });

    for (final (form, row, ending) in [
      ('several alerts', scoped('1'), ', and come from source '),
      (
        'one alert',
        scoped('1').copyWith(members: 1, firing: 1),
        ', and by its source ',
      ),
      ('a split', scoped('1').copyWith(splitFrom: '3'), ' = fra2, source '),
      (
        'a hidden origin',
        scoped('1').copyWith(admissionEnd: 'split'),
        ' = fra2, source ',
      ),
    ]) {
      testWidgets('the sentence for $form follows Show full', (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          incidents.details.add(
            () async => members([
              member('1').copyWith(source: _other, sourceName: 'am-prod'),
            ]),
          );
          await start(tester, [row]);
          await open(tester, '1');
          Finder said(String end) => find.bySemanticsLabel(
            RegExp('${RegExp.escape('$ending$end')}\$'),
          );
          final shown = find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.textSpan?.toPlainText(includePlaceholders: false) ?? '')
                    .contains(ending),
          );
          expect(said('$_name.'), findsOneWidget);
          expect(find.bySemanticsLabel('Source am-prod'), findsOneWidget);
          await tester.tap(find.bySemanticsLabel('Show full source IDs'));
          await tester.pumpAndSettle();
          expect(said('$both.'), findsOneWidget);
          expect(
            tester
                .widget<Text>(shown)
                .textSpan!
                .toPlainText(includePlaceholders: false),
            endsWith('$ending$_name '),
          );
          expect(find.text('(ID 27e8a60d-'), findsOneWidget);
          expect(find.text('0f9d38c6ab27).'), findsOneWidget);
          await tester.tap(find.bySemanticsLabel('Show short source IDs'));
          await tester.pumpAndSettle();
          expect(said('$_name.'), findsOneWidget);
          for (final width in [1216.0, 390.0]) {
            await size(tester, width);
            expect(said('$both.'), findsOneWidget);
          }
          if (form == 'several alerts' || form == 'one alert') {
            expect(
              find.text(
                'Open. New matching alerts from this source still join it.',
              ),
              findsOneWidget,
            );
          }
        } finally {
          semantics.dispose();
        }
      });
    }

    testWidgets('a merge keeps the opening name and a long name wraps', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        final long = '${List.filled(63, 'W').join()}A';
        incidents.details.add(
          () async => members(
            [member('1')],
            related: [
              ConsoleIncidentRelation(
                incidentId: '2',
                kind: 'merge',
                outgoing: false,
                crossed: true,
                occurredAt: testNow,
                openedAt: testNow,
              ),
            ],
          ),
        );
        await loadConsoleFont(tester);
        await start(tester, [scoped('1', name: long)]);
        await open(tester, '1');
        final sentence = find.bySemanticsLabel(
          RegExp('except those merged in, .* come from source $long\\.\$'),
        );
        expect(sentence, findsOneWidget);
        for (final width in [1440.0, 390.0, 320.0]) {
          await size(tester, width);
          expect(tester.takeException(), isNull);
          final box = tester.getRect(find.byType(IncidentListPage));
          for (final text in tester.renderObjectList<RenderParagraph>(
            find.byType(RichText),
          )) {
            if (!text.text.toPlainText().contains('WW')) continue;
            final rect = text.localToGlobal(Offset.zero) & text.size;
            expect(rect.right, lessThanOrEqualTo(box.right));
          }
        }
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('names change in place without tint, speech or movement', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        final long = '${List.filled(63, 'W').join()}A';
        ConsoleIncidentMember at(int i, String name) =>
            member('$i', summary: 'Member $i').copyWith(sourceName: name);
        incidents.details.add(
          () async => members([for (var i = 1; i <= 50; i++) at(i, _name)]),
        );
        final twin = _looksLike('3', null);
        final open_ = incident('2', members: 50, firing: 50);
        await loadConsoleFont(tester);
        await start(tester, [scoped('1'), twin, open_]);
        await open(tester, '2');
        await tester.drag(
          find.byType(CustomScrollView).last,
          const Offset(0, -630),
        );
        await tester.pumpAndSettle();
        Finder memberRow(int i) => find.ancestor(
          of: find.text('Member $i'),
          matching: find.byType(ConsoleReadingRow),
        );
        final bottom = tester.getBottomLeft(row('2')).dy;
        final reading = [for (var i = 1; i <= 50; i++) i].firstWhere(
          (i) =>
              memberRow(i).evaluate().isNotEmpty &&
              tester.getBottomLeft(memberRow(i)).dy > bottom,
        );
        final place = tester.getTopLeft(memberRow(reading)).dy;

        // The members alone change first, then the window at equal versions.
        incidents.refreshResult = ConsoleIncidentMemberRefresh(
          rows: [for (var i = 1; i <= 50; i++) at(i, long)],
        );
        for (final timer in timers.timers.toList()) {
          if (timer.isActive && timer.duration == const Duration(seconds: 10)) {
            timer.fire();
          }
        }
        await tester.pumpAndSettle();
        expect(find.text(long), findsWidgets);
        expect(
          tester.getTopLeft(memberRow(reading)).dy,
          closeTo(place, 1),
        );
        incidents.initial = window([
          scoped('1', name: long),
          twin,
          open_,
          scoped('4', name: 'icinga-old'),
        ]);
        await tester
            .widget<IncidentListPage>(find.byType(IncidentListPage))
            .controller
            .pull();
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(memberRow(reading)).dy,
          closeTo(place, 1),
        );
        // A waiting row shows the name it was last read with.
        expect(find.text('Show changes'), findsOneWidget);
        await update(tester, [
          scoped('1', name: 'icinga-west'),
          twin,
          open_,
          scoped('4', name: 'icinga-west'),
        ]);
        await tester.drag(
          find.byType(CustomScrollView).last,
          const Offset(0, 1500),
        );
        await tester.pumpAndSettle();
        expect(inRow('1', find.text('source icinga-west')), findsOneWidget);
        final colors = ConsoleColors.of(tester.element(row('1')));
        final fill = tester
            .widgetList<Container>(inRow('1', find.byType(Container)))
            .map((c) => c.decoration)
            .whereType<BoxDecoration>()
            .firstWhere((d) => d.color != null);
        expect(fill.color, colors.surface);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.liveRegion == true &&
                (w.properties.label?.contains('icinga') ?? false),
          ),
          findsNothing,
        );
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('names leave with the rows on refusal, also on a hidden tab', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        final late = Completer<ConsoleIncidentMembers>();
        incidents.details.add(() => late.future);
        await start(tester, [scoped('1'), _looksLike('2', null)]);
        await open(tester, '1');
        await tab(tester, 'alerts');
        alerts.failure = ConsoleAccessDeniedException(
          message: 'Console access denied',
        );
        alerts.streams.single.add(FeedWakeUp());
        await tester.pumpAndSettle();
        Finder named() => find.textContaining(_name, skipOffstage: false);
        expect(named(), findsNothing);
        alerts.failure = null;
        incidents.initial = window([]);
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        late.complete(
          members([member('1').copyWith(sourceName: _name)]),
        );
        await tester.pumpAndSettle();
        expect(named(), findsNothing);
        await tab(tester, 'incidents');
        expect(named(), findsNothing);
        expect(find.bySemanticsLabel(RegExp(_name)), findsNothing);
      } finally {
        semantics.dispose();
      }
    });
  });
}
