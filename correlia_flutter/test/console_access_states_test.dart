import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';
import 'session_app_harness.dart';
import 'session_fakes.dart';

void main() {
  late FakeOrigin origin;
  late FakeClock clock;

  setUp(() {
    origin = FakeOrigin();
    clock = FakeClock(testNow);
  });

  /// Opens a signed-in tab on Incidents with an alert reply in flight.
  Future<(AppTab, Completer<FeedPage>)> signedInWithLateAlert(
    WidgetTester tester,
  ) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: '/alerts');
    await tab.answerWho(tester, who('s_one'));
    expect(find.text('Disk full'), findsOneWidget);
    final late = Completer<FeedPage>();
    tab.alerts.pending = late;
    tab.alerts.streams.single.add(FeedWakeUp());
    await tab.settle(tester);
    expect(tab.alerts.cursors, hasLength(1), reason: 'read in flight');
    await tester.tap(find.byKey(const ValueKey('tab-incidents')));
    await tab.settle(tester);
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
    return (tab, late);
  }

  testWidgets('UI27 refusal clears the whole console session', (
    tester,
  ) async {
    final (tab, late) = await signedInWithLateAlert(tester);
    final reads = tab.listCalls;
    tab.incidents.details.add(() async => throw ServerpodClientForbidden());
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tab.settle(tester);
    expect(find.text('Your account cannot use the console'), findsOneWidget);
    expect(tab.showsRows, isFalse);
    late.complete(page([alertView(9, summary: 'Late alert')]));
    await tab.settle(tester);
    expect(find.text('Late alert'), findsNothing);
    expect(tab.showsRows, isFalse);
    await tab.advance(tester, const Duration(minutes: 2));
    expect(tab.listCalls, reads, reason: 'no list retries');
    expect(tab.incidents.requests, hasLength(1));
    expect(tab.showsRows, isFalse);
    await tester.tap(find.text('Try again'));
    await tab.settle(tester);
    expect(tab.listCalls, greaterThan(reads));
    expect(find.text('Late alert'), findsNothing);
  });

  testWidgets('UI27 refusal moves focus to the access heading', (
    tester,
  ) async {
    final (tab, _) = await signedInWithLateAlert(tester);
    tab.incidents.streams.single.addError(ServerpodClientForbidden());
    await tab.settle(tester);
    final heading = find.text('Your account cannot use the console');
    expect(heading, findsOneWidget);
    expect(Focus.of(tester.element(heading)).hasPrimaryFocus, isTrue);
  });

  testWidgets('UI27b an ended session goes to sign-in', (tester) async {
    final (tab, late) = await signedInWithLateAlert(tester);
    final reads = tab.listCalls;
    tab.incidents.details.add(
      () async => throw ServerpodClientUnauthorized(),
    );
    await tester.tap(find.byKey(const ValueKey('incident-1')));
    await tab.settle(tester);
    // Rows clear at the refusal, before the identity check answers.
    expect(tab.showsRows, isFalse);
    expect(tab.session.whoAmICalls, hasLength(2));
    await tab.failWho(tester, ServerpodClientUnauthorized());
    expect(showsSignIn(), isTrue);
    expect(tab.address, '/sign-in?next=%2Fincidents');
    late.complete(page([alertView(9, summary: 'Late alert')]));
    await tab.settle(tester);
    await tab.advance(tester, const Duration(minutes: 2));
    expect(find.text('Late alert'), findsNothing);
    expect(tab.showsRows, isFalse);
    expect(tab.listCalls, reads, reason: 'no list read is retried');
    expect(tab.incidents.requests, hasLength(1));
    expect(tab.session.whoAmICalls, hasLength(2));
  });

  testWidgets('UI27c a signed-out answer while another person is signed in', (
    tester,
  ) async {
    final (tab, late) = await signedInWithLateAlert(tester);
    tab.incidents.streams.single.addError(ServerpodClientUnauthorized());
    await tab.settle(tester);
    expect(tab.showsRows, isFalse);
    expect(tab.session.whoAmICalls, hasLength(2));
    // The browser now holds another person's session.
    tab.incidents.initial = window([incident('2')]);
    tab.alerts.pending = null;
    late.complete(page([alertView(9, summary: 'Late alert')]));
    await tab.answerWho(
      tester,
      who('s_two', id: 8, email: 'grace@example.org'),
    );
    expect(showsSignIn(), isFalse);
    expect(tab.address, '/incidents');
    expect(find.textContaining('grace@example.org'), findsOneWidget);
    expect(find.byKey(const ValueKey('incident-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('incident-1')), findsNothing);
    expect(find.text('Late alert'), findsNothing);
  });

  testWidgets('UI28 server errors do not look like denied access', (
    tester,
  ) async {
    final tab = AppTab(origin, clock);
    tab.alerts.failure = ServerpodClientInternalServerError();
    await tab.open(tester, path: '/alerts');
    await tab.answerWho(tester, who('s_one'));
    expect(find.widgetWithText(OutlinedButton, 'Try now'), findsOneWidget);
    expect(find.text('Your account cannot use the console'), findsNothing);
    expect(showsSignIn(), isFalse);

    tab.alerts.failure = null;
    await tab.advance(tester, const Duration(seconds: 10));
    expect(find.text('Disk full'), findsOneWidget);

    // A later read fails: the list stays, and retries every 10 seconds.
    tab.alerts.failure = ServerpodClientInternalServerError();
    tab.alerts.streams.last.add(FeedWakeUp());
    await tab.settle(tester);
    final failed = tab.alerts.cursors.length;
    expect(find.text('Disk full'), findsOneWidget);
    expect(find.text('Your account cannot use the console'), findsNothing);
    await tab.advance(tester, const Duration(seconds: 10));
    expect(tab.alerts.cursors.length, failed + 1);
    await tab.advance(tester, const Duration(seconds: 10));
    expect(tab.alerts.cursors.length, failed + 2);
    expect(find.text('Disk full'), findsOneWidget);
    expect(showsSignIn(), isFalse);
    expect(tab.session.whoAmICalls, hasLength(1));
  });
}
