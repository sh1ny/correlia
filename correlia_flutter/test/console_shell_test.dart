import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/main.dart';
import 'package:flutter/material.dart';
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

  Future<void> start(WidgetTester tester, {String? path}) async {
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
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(ValueKey('tab-$name')));
    await tester.pump();
  }

  testWidgets('ui1_switch_tabs_and_return_to_the_same_place', (tester) async {
    await start(tester);
    await tab(tester, 'incidents');
    incidents.details.add(
      () async => members([member('10', summary: 'Disk array alarm')]),
    );
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tester.pump();
    expect(find.text('Disk array alarm'), findsOneWidget);
    await tab(tester, 'alerts');
    expect(find.text('CPU high'), findsOneWidget);
    await tab(tester, 'incidents');
    expect(find.text('Disk array alarm'), findsOneWidget);
    expect(incidents.requests, hasLength(1));
    expect((alerts.snapshots, incidents.snapshots), (1, 1));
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
