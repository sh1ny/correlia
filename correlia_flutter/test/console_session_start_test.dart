import 'dart:async';
import 'dart:convert';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/console_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'session_app_harness.dart';
import 'session_fakes.dart';
import 'sign_in_fakes.dart';

void main() {
  late FakeOrigin origin;
  late FakeClock clock;

  setUp(() {
    origin = FakeOrigin();
    clock = FakeClock(testNow);
  });

  /// Signs in through the page with a code; the fake entry signs in
  /// [testPerson], and the whoAmI after it returns [person].
  Future<void> signInThroughPage(
    WidgetTester tester,
    AppTab tab, {
    SignedInPerson? person,
  }) async {
    await typeInto(tester, 'Email address', 'ada@example.org');
    await press(tester, 'Send me a code');
    tab.signIn.succeed();
    await tab.settle(tester);
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Sign in');
    tab.signIn.succeed();
    await tab.settle(tester);
    await tab.answerWho(tester, person ?? who(testPerson.sessionHandle));
  }

  testWidgets('CS1 opening the console without a session', (tester) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: '/incidents');
    expect(tab.session.whoAmICalls, hasLength(1));
    expect(tab.listCalls, 0);
    await tab.failWho(tester, ServerpodClientUnauthorized());
    expect(showsSignIn(), isTrue);
    expect(tab.address, '/sign-in?next=%2Fincidents');
    expect(tab.listCalls, 0);
    await signInThroughPage(tester, tab);
    expect(tab.address, '/incidents');
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
    expect(tab.listCalls, greaterThan(0));
  });

  testWidgets('CS2 opening sign-in while signed in', (tester) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: '/sign-in');
    await tab.answerWho(tester, who('s_one'));
    expect(tab.address, '/incidents');
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
  });

  testWidgets('CS2 a tab on the code step stays there when the browser signs '
      'in elsewhere', (tester) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: '/sign-in');
    await tab.failWho(tester, ServerpodClientUnauthorized());
    await typeInto(tester, 'Email address', 'ada@example.org');
    await press(tester, 'Send me a code');
    tab.signIn.succeed();
    await tab.settle(tester);
    expect(find.text('Enter the code'), findsOneWidget);
    // Another tab signs in and announces its handle.
    final other = origin.tab();
    other.write('correliaSession', 's_other');
    await tab.advance(tester, const Duration(seconds: 6));
    expect(find.text('Enter the code'), findsOneWidget);
    expect(tab.session.whoAmICalls, hasLength(1));
  });

  testWidgets('CS2b public pages and return addresses', (tester) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: '/first-admin');
    await tab.failWho(tester, ServerpodClientUnauthorized());
    expect(find.text('Create the first admin'), findsOneWidget);
    expect(tab.address, '/first-admin');

    // A foreign return address is ignored: sign-in leads to Incidents.
    await tab.urls.didPushRouteInformation(
      RouteInformation(uri: Uri.parse('/sign-in?next=https://example.org/')),
    );
    await tab.settle(tester);
    expect(showsSignIn(), isTrue);
    await signInThroughPage(tester, tab);
    expect(tab.address, '/incidents');

    // After signing out, a known return address is kept.
    await tester.tap(find.byKey(const ValueKey('sign-out')));
    await tab.settle(tester);
    tab.session.signOuts.single.reply.complete(SignOutOutcome.signedOut);
    await tab.settle(tester);
    await tab.failWho(tester, ServerpodClientUnauthorized());
    await tab.urls.didPushRouteInformation(
      RouteInformation(uri: Uri.parse('/sign-in?next=/alerts')),
    );
    await tab.settle(tester);
    await signInThroughPage(tester, tab);
    expect(tab.address, '/alerts');
  });

  testWidgets('CS2b an earlier page\'s unconfirmed sign-out keeps the '
      'first-admin form', (tester) async {
    origin.values[pendingSignOutKey('s_old')] = jsonEncode({
      'installation': '0123456789abcdef0123456789abcdef',
      'writtenAt': 1,
    });
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: '/first-admin');
    await tab.failWho(tester, ServerpodClientUnauthorized());
    expect(find.text('Create the first admin'), findsOneWidget);
    await typeInto(tester, 'Token from the server log', testToken);
    tab.session.signOuts.single.reply.complete(
      SignOutOutcome.otherInstallation,
    );
    await tab.settle(tester);
    expect(tab.address, '/first-admin');
    expect(find.text('Create the first admin'), findsOneWidget);
    expect(find.text(testToken), findsOneWidget);
  });

  testWidgets('CS2b the first-admin page shows again after a reload', (
    tester,
  ) async {
    for (var load = 0; load < 2; load++) {
      // A reload starts the app from nothing.
      await tester.pumpWidget(const SizedBox());
      final tab = AppTab(origin, clock);
      await tab.open(tester, path: '/first-admin');
      await tab.failWho(tester, ServerpodClientUnauthorized());
      expect(find.text('Create the first admin'), findsOneWidget);
      expect(tab.listCalls, 0);
    }
  });

  testWidgets('CS2d the identity check itself is forbidden', (tester) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester);
    await tab.failWho(tester, ServerpodClientForbidden());
    expect(find.text('Your account cannot use the console'), findsOneWidget);
    expect(
      Focus.of(
        tester.element(find.text('Your account cannot use the console')),
      ).hasPrimaryFocus,
      isTrue,
    );
    expect(tab.listCalls, 0);
    await tab.advance(tester, const Duration(minutes: 2));
    expect(tab.session.whoAmICalls, hasLength(1));
    expect(tab.session.signOuts, isEmpty);
    await tester.tap(find.text('Try again'));
    await tab.settle(tester);
    expect(tab.session.whoAmICalls, hasLength(2));
    await tab.failWho(tester, ServerpodClientForbidden());
    await tester.tap(find.text('Use another address'));
    await tab.settle(tester);
    expect(showsSignIn(), isTrue);
    expect(tab.session.signOuts, isEmpty);
  });

  testWidgets(
    'CS2d Use another address on the first-admin page opens sign-in',
    (
      tester,
    ) async {
      final tab = AppTab(origin, clock);
      await tab.open(tester, path: '/first-admin');
      await tab.failWho(tester, ServerpodClientForbidden());
      expect(find.text('Your account cannot use the console'), findsOneWidget);
      await tester.tap(find.text('Use another address'));
      await tab.settle(tester);
      expect(find.text('Create the first admin'), findsNothing);
      expect(showsSignIn(), isTrue);
      expect(tab.address, '/sign-in');
    },
  );

  testWidgets('CS1 an unknown address is not kept for after sign-in', (
    tester,
  ) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: '/no-such-page');
    await tab.failWho(tester, ServerpodClientUnauthorized());
    expect(showsSignIn(), isTrue);
    expect(tab.address, '/sign-in');
    await signInThroughPage(tester, tab);
    expect(tab.address, '/incidents');
  });

  testWidgets('CS2d a 401 then a forbidden whoAmI restores nothing', (
    tester,
  ) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester);
    await tab.answerWho(tester, who('s_one'));
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
    final older = Completer<FeedPage>();
    tab.alerts.pending = older;
    tab.alerts.streams.single.add(FeedWakeUp());
    await tab.settle(tester);
    expect(tab.alerts.cursors, hasLength(1), reason: 'read in flight');
    tab.alerts.failure = ServerpodClientUnauthorized();
    tab.alerts.pending = null;
    tab.incidents.streams.single.addError(ServerpodClientUnauthorized());
    await tab.settle(tester);
    // The lists clear at the 401, before whoAmI answers.
    expect(tab.showsRows, isFalse);
    expect(tab.session.whoAmICalls, hasLength(2));
    await tab.failWho(tester, ServerpodClientForbidden());
    older.complete(page([alertView(9, summary: 'Late alert')]));
    await tab.settle(tester);
    expect(find.text('Late alert'), findsNothing);
    expect(find.text('Your account cannot use the console'), findsOneWidget);
    expect(tab.showsRows, isFalse);
  });

  testWidgets('CS2c the server cannot say who is signed in', (tester) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester);
    await tab.failWho(tester, ServerpodClientUnknownHttpException('', 500));
    expect(find.text('Correlia did not answer'), findsOneWidget);
    expect(showsSignIn(), isFalse);
    expect(tab.listCalls, 0);
    await tab.advance(tester, const Duration(seconds: 1));
    await tab.failWho(tester, ServerpodClientNetworkException('down'));
    expect(find.text('Correlia cannot be reached'), findsOneWidget);
    expect(showsSignIn(), isFalse);
    await tab.advance(tester, const Duration(seconds: 2));
    await tab.answerWho(tester, who('s_one'));
    expect(find.byKey(const ValueKey('incident-1')), findsOneWidget);
  });

  testWidgets('CS2c a signed-out answer after a failure shows sign-in', (
    tester,
  ) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester);
    await tab.failWho(tester, ServerpodClientNetworkException('down'));
    await tab.advance(tester, const Duration(seconds: 1));
    await tab.failWho(tester, ServerpodClientUnauthorized());
    expect(showsSignIn(), isTrue);
  });
}
