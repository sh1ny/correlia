import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/alert_feed_controller.dart';
import 'package:correlia_flutter/src/alert_list_page.dart';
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
}
