import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/browser_parts.dart' show leavePage;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'session_app_harness.dart';
import 'session_fakes.dart';
import 'sign_in_fakes.dart';

const _tokenLabel = 'Token from the server log';
const _addressLabel = 'Your email address';
const _code = '482913';

void main() {
  late FakeOrigin origin;
  late FakeClock clock;

  setUp(() {
    origin = FakeOrigin();
    clock = FakeClock(testNow);
  });

  Future<AppTab> openFirstAdmin(WidgetTester tester) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: '/first-admin');
    await tab.failWho(tester, ServerpodClientUnauthorized());
    expect(find.text('Create the first admin'), findsOneWidget);
    return tab;
  }

  Future<void> reachCodeStep(WidgetTester tester, AppTab tab) async {
    await typeInto(tester, _tokenLabel, testToken);
    await typeInto(tester, _addressLabel, 'ada@example.org');
    await press(tester, 'Send me a code');
    tab.signIn.succeed();
    await tab.settle(tester);
    expect(find.text('Enter the code'), findsOneWidget);
  }

  testWidgets('SI27 typed secrets are not kept', (tester) async {
    final tab = await openFirstAdmin(tester);
    await reachCodeStep(tester, tab);
    await typeInto(tester, 'Code', _code);
    await press(tester, 'Create the admin');
    tab.signIn.succeed();
    await tab.settle(tester);
    await tab.answerWho(tester, who(testPerson.sessionHandle));
    expect(tab.showsRows, isTrue);

    // The token and code reached only their own submit calls.
    expect(
      [
        for (final call in tab.signIn.calls) [call.method, ...call.arguments],
      ],
      [
        ['requestFirstAdminCode', testToken, 'ada@example.org'],
        ['enterFirstAdminCode', testToken, 'ada@example.org', _code],
      ],
    );
    final kept = [
      tab.address,
      for (final report in tab.reports) report.uri,
      ...origin.values.keys,
      ...origin.values.values,
    ];
    for (final value in kept) {
      expect(value, isNot(contains(testToken)));
      expect(value, isNot(contains(_code)));
    }
    // Storage holds only the session's public handle, never a secret.
    expect(origin.values, {'correliaSession': testPerson.sessionHandle});
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('SI27b reloading the first-admin page', (tester) async {
    final tab = await openFirstAdmin(tester);
    await reachCodeStep(tester, tab);
    // A reload starts the app from nothing.
    await tester.pumpWidget(const SizedBox());
    final again = await openFirstAdmin(tester);
    expect(signInTextField(tester, _tokenLabel).controller!.text, isEmpty);
    expect(signInTextField(tester, _addressLabel).controller!.text, isEmpty);
    expect(again.address, '/first-admin');
    expect(origin.values.values.join(), isNot(contains(testToken)));
  });

  testWidgets('SI27c leaving the first-admin page empties its secrets', (
    tester,
  ) async {
    final tab = await openFirstAdmin(tester);
    await typeInto(tester, _tokenLabel, testToken);
    // A page the browser keeps for Back holds no typed token.
    leavePage();
    await tester.pump();
    expect(signInTextField(tester, _tokenLabel).controller!.text, isEmpty);

    await reachCodeStep(tester, tab);
    await typeInto(tester, 'Code', _code);
    leavePage();
    await tester.pumpAndSettle();
    // The code step needs the token, so the page starts again at the token.
    expect(find.text('Enter the code'), findsNothing);
    expect(signInTextField(tester, _tokenLabel).controller!.text, isEmpty);
    expect(
      signInTextField(tester, _addressLabel).controller!.text,
      'ada@example.org',
    );
  });

  testWidgets('SI27c leaving the sign-in page empties its code', (
    tester,
  ) async {
    final tab = AppTab(origin, clock);
    await tab.open(tester, path: '/sign-in');
    await tab.failWho(tester, ServerpodClientUnauthorized());
    await typeInto(tester, 'Email address', 'ada@example.org');
    await press(tester, 'Send me a code');
    tab.signIn.succeed();
    await tab.settle(tester);
    await typeInto(tester, 'Code', _code);
    leavePage();
    await tester.pump();
    expect(signInTextField(tester, 'Code').controller!.text, isEmpty);
  });
}
