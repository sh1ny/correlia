import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/alert_feed_controller.dart';
import 'package:correlia_flutter/src/alert_list_page.dart';
import 'package:correlia_flutter/src/console_reading_position.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/link.dart';

import 'console_fakes.dart';

void main() {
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
  Future<void> show(WidgetTester tester) async {
    await controller.start();
    await tester.pumpWidget(
      MaterialApp(home: AlertListPage(controller: controller)),
    );
  }

  testWidgets('first failed snapshot is not shown as loading', (tester) async {
    api.failure = StateError('failed first snapshot');
    await show(tester);
    expect(find.text('The alerts did not load'), findsOneWidget);
    expect(find.text('Loading alerts'), findsNothing);
    expect(find.text('Try now'), findsOneWidget);
  });

  testWidgets('new_alert_appears_live', (tester) async {
    await show(tester);
    api.pages.add(page([alertView(1)]));
    api.streams.single.add(FeedWakeUp());
    await tester.pump();
    expect(find.text('Disk full'), findsOneWidget);
    expect(find.text('91ed8e31-'), findsOneWidget);
    expect(find.textContaining('1h'), findsWidgets);
  });
  testWidgets('resolved_alert_leaves_the_list', (tester) async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(1)],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await show(tester);
    api.pages.add(page([alertView(1, version: 2, status: 'resolved')]));
    await controller.pull();
    await tester.pump();
    expect(find.text('Disk full'), findsNothing);
    expect(find.text('No firing alerts'), findsOneWidget);
  });
  testWidgets('snapshot_bound_exceeded', (tester) async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(1)],
      omittedCount: 1,
      cursor: 'v1.1.0',
    );
    await show(tester);
    expect(
      find.text('1 of 2 firing alerts shown, most severe first'),
      findsOneWidget,
    );
  });
  testWidgets('growing_list_does_not_claim_zero_omitted_alerts', (
    tester,
  ) async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [for (var id = 1; id <= 500; id++) alertView(id)],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await show(tester);
    api.pages.add(page([alertView(501)]));
    await controller.pull();
    await tester.pump();
    expect(controller.partial, isTrue);
    expect(find.textContaining('Partial list'), findsOneWidget);
    expect(find.textContaining('not shown'), findsNothing);

    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [for (var id = 2; id <= 501; id++) alertView(id)],
      omittedCount: 1,
      cursor: 'v1.3.0',
    );
    timers.fireSafety();
    await tester.pumpAndSettle();
    expect(find.textContaining('of 501 firing alerts shown'), findsOneWidget);
  });
  testWidgets('filter_narrows_the_list', (tester) async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [
        alertView(1),
        alertView(2, summary: 'CPU high'),
      ],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await show(tester);
    await tester.enterText(find.byType(TextField), 'disk');
    await tester.pump();
    expect(find.text('Disk full'), findsOneWidget);
    expect(find.text('CPU high'), findsNothing);
    expect(
      find.text('1 of 2 loaded alerts matches the filter.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'unmatched');
    await tester.pump();
    expect(find.text('0 of 2 loaded alerts match the filter.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'disk');
    await tester.pump();
    api.pages.add(page([alertView(2, version: 2, summary: 'CPU very high')]));
    await controller.pull();
    await tester.pump();
    expect(find.text('CPU very high'), findsNothing);
  });
  testWidgets('filter_matches_nothing', (tester) async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(1)],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await show(tester);
    await tester.enterText(find.byType(TextField), 'unmatched');
    await tester.pump();
    expect(find.text('No alerts match'), findsOneWidget);
    expect(find.text('Disk full'), findsNothing);
    expect(find.text('0 of 1 loaded alerts match the filter.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'disk');
    await tester.pump();
    expect(
      find.text('1 of 1 loaded alert matches the filter.'),
      findsOneWidget,
    );
  });

  testWidgets('a partial filter reports loaded matches and the full total', (
    tester,
  ) async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [
        for (var id = 1; id <= 500; id++)
          alertView(id, summary: id <= 3 ? 'Disk full' : 'CPU high'),
      ],
      omittedCount: 1810,
      cursor: 'v1.1.0',
    );
    await show(tester);
    await tester.enterText(find.byType(TextField), 'disk');
    await tester.pump();
    expect(
      find.text(
        '3 of 500 loaded alerts match the filter. 2,310 firing alerts in total.',
      ),
      findsOneWidget,
    );
    expect(find.text('Disk full'), findsNWidgets(3));
    expect(find.text('CPU high'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    expect(
      find.text('500 of 2,310 firing alerts shown, most severe first'),
      findsOneWidget,
    );
  });

  testWidgets('generator_link_and_selectable_text', (tester) async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [
        alertView(1, generatorUrl: 'https://monitor.example/alert'),
        alertView(2, summary: 'CPU high'),
      ],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await show(tester);
    expect(
      find.ancestor(
        of: find.text('Disk full'),
        matching: find.byType(SelectionArea),
      ),
      findsOneWidget,
    );
    final link = tester.widget<Link>(find.byType(Link));
    expect(link.uri, Uri.parse('https://monitor.example/alert'));
    expect(link.target, LinkTarget.blank);
    final semantics = tester.ensureSemantics();
    expect(
      find.bySemanticsLabel('warning: Disk full; source ending 48fa0183'),
      findsOneWidget,
    );
    semantics.dispose();
  });
  testWidgets('server_restart_shows_disconnected_then_resumes', (tester) async {
    api.initial = AlertSnapshot(
      accessStamp: 'a',
      alerts: [alertView(1)],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    await show(tester);
    api.failure = const ServerpodClientNetworkException('offline');
    await controller.pull();
    await tester.pump();
    expect(find.textContaining('Connection lost'), findsOneWidget);
    expect(find.text('Disk full'), findsOneWidget);
    api.failure = null;
    api.pages.add(
      page([
        alertView(1, version: 2, status: 'resolved'),
        alertView(2, summary: 'CPU high'),
      ], cursor: 'v1.4.2'),
    );
    timers.timers.last.fire();
    await tester.pumpAndSettle();
    expect(find.textContaining('Connection lost'), findsNothing);
    expect(find.text('Disk full'), findsNothing);
    expect(find.text('CPU high'), findsOneWidget);
    expect(api.cursors.last, 'v1.1.0');
  });
  group('SN10 Snapshot rename refilters Alerts', () {
    AlertSnapshot named(String? name, {int version = 1}) => AlertSnapshot(
      accessStamp: 'a',
      alerts: [
        alertView(
          1,
          version: version,
          summary: 'Host db-07 is unreachable',
        ).copyWith(
          sourceInstance: '3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7',
          sourceName: name,
        ),
        alertView(2, summary: 'Backup of host-fra2 failed'),
      ],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
    final renamed = find.text('Host db-07 is unreachable');
    final other = find.text('Backup of host-fra2 failed');

    Future<void> wide(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await show(tester);
    }

    Future<void> filter(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
    }

    Future<void> tick(WidgetTester tester) async {
      timers.fireSafety();
      await tester.pumpAndSettle();
    }

    testWidgets('the third quiet tick shows a rename at the same version', (
      tester,
    ) async {
      api.initial = named('icinga-fra');
      await wide(tester);
      expect(
        find.widgetWithText(TextField, 'Filter by summary, source or severity'),
        findsOneWidget,
      );
      for (final text in [
        'icinga-FRA',
        '3F8C1D52-7a4e-4b09-9c61-2de84e5c91d7',
        '4e5c91d7',
        'unreachable',
      ]) {
        await filter(tester, text);
        expect(renamed, findsOneWidget, reason: text);
        expect(other, findsNothing, reason: text);
        expect(find.text('icinga-fra'), findsOneWidget, reason: text);
      }
      await filter(tester, 'fra');
      expect(renamed, findsOneWidget);
      expect(other, findsOneWidget);
      await filter(tester, 'icinga-FRA');
      final reads = api.cursors.length;

      api.initial = named('icinga-west');
      await tick(tester);
      await tick(tester);
      expect(renamed, findsOneWidget);
      expect((api.snapshots, api.cursors.length), (1, reads + 2));
      await tick(tester);
      expect((api.snapshots, api.cursors.length), (2, reads + 2));
      expect(find.text('No alerts match'), findsOneWidget);
      await filter(tester, 'ICINGA-west');
      expect(renamed, findsOneWidget);
      expect(find.text('icinga-west'), findsOneWidget);
      await filter(tester, 'warning');
      expect(renamed, findsOneWidget);
      expect(other, findsOneWidget);
      await filter(tester, '');
      expect(
        find.text('2 firing alerts shown, most severe first'),
        findsOneWidget,
      );
    });

    testWidgets('a newer version renames at once and a removal shows the ID', (
      tester,
    ) async {
      api.initial = named('icinga-fra');
      await wide(tester);
      api.pages.add(page([named('icinga-west', version: 2).alerts.first]));
      await controller.pull();
      await tester.pump();
      expect(find.text('icinga-west'), findsOneWidget);
      api.pages.add(page([named('icinga-old').alerts.first]));
      await controller.pull();
      await tester.pump();
      expect(find.text('icinga-west'), findsOneWidget);
      api.initial = named(null, version: 2);
      for (var i = 0; i < 3; i++) {
        await tick(tester);
      }
      expect(find.text('icinga-west'), findsNothing);
      expect(find.text('4e5c91d7'), findsOneWidget);
    });

    testWidgets('names of other heights keep the first surviving row still', (
      tester,
    ) async {
      final long = List.filled(40, 'W').join();
      AlertSnapshot rows(
        String Function(int id) name, {
        Set<int> gone = const {},
      }) => AlertSnapshot(
        accessStamp: 'a',
        alerts: [
          for (var id = 1; id <= 60; id++)
            if (!gone.contains(id))
              alertView(id, summary: 'Alert $id').copyWith(
                sourceName: name(id),
              ),
        ],
        omittedCount: 0,
        cursor: 'v1.1.0',
      );
      double top(int id) => tester
          .getTopLeft(
            find.ancestor(
              of: find.text('Alert $id'),
              matching: find.byType(ConsoleReadingRow),
            ),
          )
          .dy;
      api.initial = rows((_) => 'icinga-fra');
      await wide(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -815));
      await tester.pumpAndSettle();
      final list = tester.getTopLeft(find.byType(ListView)).dy;
      final first = [
        for (var id = 1; id <= 60; id++)
          if (find.text('Alert $id').evaluate().isNotEmpty &&
              top(id) + 40 > list)
            id,
      ].first;
      final (reading, next) = (top(first), top(first + 1));

      api.initial = rows((_) => long);
      for (var i = 0; i < 3; i++) {
        await tick(tester);
      }
      expect(top(first), closeTo(reading, 1));
      expect(top(first + 1), greaterThan(next + 40));

      final grown = top(first + 1);
      // The row being read goes, as does one above the list's edge.
      api.initial = rows(
        (id) => id == first - 1 ? 'icinga-fra' : long,
        gone: {2, first},
      );
      for (var i = 0; i < 3; i++) {
        await tick(tester);
      }
      expect(top(first + 1), closeTo(grown, 1));
    });

    testWidgets(
      'a rename that changes a hundred matches keeps the reading row',
      (
        tester,
      ) async {
        final long = List.filled(40, 'W').join();
        AlertSnapshot rows(String earlier) => AlertSnapshot(
          accessStamp: 'a',
          alerts: [
            for (var id = 1; id <= 200; id++)
              alertView(id, summary: 'Alert $id').copyWith(
                sourceName: id > 100
                    ? 'icinga-fra'
                    : id.isEven
                    ? earlier
                    : '$earlier-$long',
              ),
          ],
          omittedCount: 0,
          cursor: 'v1.1.0',
        );
        double top(int id) => tester
            .getTopLeft(
              find.ancestor(
                of: find.text('Alert $id'),
                matching: find.byType(ConsoleReadingRow),
              ),
            )
            .dy;
        api.initial = rows('am-prod');
        await wide(tester);
        await filter(tester, 'icinga');
        await tester.drag(find.byType(ListView), const Offset(0, -1215));
        await tester.pumpAndSettle();
        final list = tester.getTopLeft(find.byType(ListView)).dy;
        final first = [
          for (var id = 101; id <= 200; id++)
            if (find.text('Alert $id').evaluate().isNotEmpty &&
                top(id) + 40 > list)
              id,
        ].first;
        final reading = top(first);

        for (final earlier in ['icinga-west', 'am-prod']) {
          api.initial = rows(earlier);
          for (var i = 0; i < 3; i++) {
            await tick(tester);
          }
          expect(find.text('Alert $first'), findsOneWidget, reason: earlier);
          expect(top(first), closeTo(reading, 1), reason: earlier);
        }
      },
    );

    testWidgets('a list at the top stays there when a rename adds matches', (
      tester,
    ) async {
      AlertSnapshot rows(String earlier) => AlertSnapshot(
        accessStamp: 'a',
        alerts: [
          for (var id = 1; id <= 60; id++)
            alertView(id, summary: 'Alert $id').copyWith(
              sourceName: id > 30 ? 'icinga-fra' : earlier,
            ),
        ],
        omittedCount: 0,
        cursor: 'v1.1.0',
      );
      api.initial = rows('am-prod');
      await wide(tester);
      await filter(tester, 'icinga');
      expect(find.text('Alert 1'), findsNothing);
      final list = tester.getTopLeft(find.byType(ListView));
      api.initial = rows('icinga-west');
      for (var i = 0; i < 3; i++) {
        await tick(tester);
      }
      final first = find.ancestor(
        of: find.text('Alert 1'),
        matching: find.byType(ConsoleReadingRow),
      );
      expect(tester.getTopLeft(first), list);
    });

    for (final moveFirst in [false, true]) {
      testWidgets(
        'an update leaves a moving list alone (move first: $moveFirst)',
        (
          tester,
        ) async {
          api.initial = AlertSnapshot(
            accessStamp: 'a',
            alerts: [
              for (var id = 1; id <= 200; id++)
                alertView(id, summary: 'Alert $id'),
            ],
            omittedCount: 0,
            cursor: 'v1.1.0',
          );
          await wide(tester);
          final list = find.byType(ListView);
          final scroll = tester.widget<ListView>(list).controller!;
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

    testWidgets('a rename counts the wheel movement of its own frame', (
      tester,
    ) async {
      final long = List.filled(40, 'W').join();
      AlertSnapshot rows(String name) => AlertSnapshot(
        accessStamp: 'a',
        alerts: [
          for (var id = 1; id <= 60; id++)
            alertView(id, summary: 'Alert $id').copyWith(sourceName: name),
        ],
        omittedCount: 0,
        cursor: 'v1.1.0',
      );
      api.initial = rows('icinga-fra');
      await wide(tester);
      final list = find.byType(ListView);
      tester.widget<ListView>(list).controller!.jumpTo(800);
      await tester.pumpAndSettle();
      final edge = tester.getTopLeft(list).dy;
      double top(int id) => tester
          .getTopLeft(
            find.ancestor(
              of: find.text('Alert $id'),
              matching: find.byType(ConsoleReadingRow),
            ),
          )
          .dy;
      final first = [
        for (var id = 1; id <= 60; id++)
          if (find.text('Alert $id').evaluate().isNotEmpty &&
              top(id) + 40 > edge)
            id,
      ].first;
      final reading = top(first);
      api.initial = rows(long);
      await tick(tester);
      await tick(tester);
      timers.fireSafety();
      await tester.idle();
      expect(top(first), reading);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(list),
          scrollDelta: const Offset(0, 10),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(long), findsWidgets);
      expect(top(first), closeTo(reading - 10, 1));
    });
  });
}
