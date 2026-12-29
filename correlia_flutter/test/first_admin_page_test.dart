import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_fakes.dart';
import 'sign_in_fakes.dart';

void main() {
  late FakeSessionApi session;
  setUp(() => session = FakeSessionApi());

  Future<PlatformRouteInformationProvider> requestCode(
    WidgetTester tester, {
    String token = setupToken,
    String address = 'jonas@example.org',
  }) async {
    final browser = await openConsole(tester, session, '/first-admin');
    await typeInto(tester, tokenLabel, token);
    await typeInto(tester, adminAddress, address);
    await press(tester, 'Send me a code');
    return browser;
  }

  testWidgets('claim uses the retained token and corrected address', (
    tester,
  ) async {
    final browser = await requestCode(tester, address: 'jonsa@example.org');
    expect(
      find.text(
        'Check jonsa@example.org for a six-digit code. It works for 10 minutes. When you enter it, you become the admin and the token stops working.',
      ),
      findsOneWidget,
    );
    await press(tester, 'Use another address');
    expect(fieldText(tester, tokenLabel), setupToken);
    expect(fieldText(tester, adminAddress), 'jonsa@example.org');
    await typeInto(tester, adminAddress, 'jonas@example.org');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);

    session.who = person('jonas@example.org', role: PersonRole.admin);
    await typeInto(tester, 'Code', '654 321');
    await press(tester, 'Create the admin');
    expect(
      session.calls,
      containsAllInOrder([
        'requestFirstAdminCode $setupToken jonsa@example.org',
        'requestFirstAdminCode $setupToken jonas@example.org',
        'claim $setupToken jonas@example.org 654321',
      ]),
    );
    expectList(tester, browser, '/incidents');
    await openMenu(tester);
    expect(account('jonas@example.org', 'admin'), findsOneWidget);
  });

  group('only the setup request distinguishes token and address errors', () {
    testWidgets('an empty token stays local', (tester) async {
      await requestCode(tester, token: ' ');
      expect(find.text('Paste the token from the server log.'), findsOneWidget);
      expect(fieldFocused(tester, tokenLabel), isTrue);
      expect(session.count('requestFirstAdminCode'), 0);
    });

    testWidgets('a token longer than any real one stays local', (tester) async {
      await requestCode(tester, token: '${setupToken}x');
      expect(find.text(refusedToken), findsOneWidget);
      expect(session.count('requestFirstAdminCode'), 0);
    });

    testWidgets('an address with an empty domain part stays local', (
      tester,
    ) async {
      await requestCode(tester, address: 'ada@example..');
      expect(find.text('Enter a full email address.'), findsOneWidget);
      expect(session.count('requestFirstAdminCode'), 0);
    });

    testWidgets('a refused token names the token field', (tester) async {
      session.failures['requestFirstAdminCode'] = SignInRefusedException();
      await requestCode(tester);
      expect(find.text(refusedToken), findsOneWidget);
      expect(fieldFocused(tester, tokenLabel), isTrue);

      final reply = session.hold('requestFirstAdminCode');
      await typeInto(tester, adminAddress, 'jonas@example.net');
      await press(tester, 'Send me a code');
      expect(session.count('requestFirstAdminCode'), 2);
      expect(fieldFocused(tester, adminAddress), isFalse);
      reply.complete();
      await settle(tester);
      expect(fieldFocused(tester, tokenLabel), isTrue);
      tester.testTextInput.enterText('corrected');
      await tester.pump();
      expect(fieldText(tester, tokenLabel), 'corrected');
      expect(fieldText(tester, adminAddress), 'jonas@example.net');
    });

    testWidgets('a refused address names the address field', (tester) async {
      session.failures['requestFirstAdminCode'] = PeopleException(
        reason: PeopleRefusal.invalidEmail,
      );
      await requestCode(tester);
      expect(find.text('Enter a full email address.'), findsOneWidget);
      expect(fieldFocused(tester, adminAddress), isTrue);
    });

    for (final refusal in <Exception>[
      SignInRefusedException(),
      PeopleException(reason: PeopleRefusal.invalidEmail),
    ]) {
      testWidgets('a claim refused with $refusal is a refused code', (
        tester,
      ) async {
        session.failures['claim'] = refusal;
        final browser = await requestCode(tester);
        await typeInto(tester, 'Code', '654321');
        await press(tester, 'Create the admin');
        expect(find.text(refusedCode), findsOneWidget);
        expect(fieldFocused(tester, 'Code'), isTrue);
        expect(browser.value.uri.path, '/first-admin');
        await press(tester, 'Use another address');
        expect(fieldText(tester, tokenLabel), setupToken);
      });
    }
  });

  testWidgets('a lost claim reply never presumes the token still works', (
    tester,
  ) async {
    session.failures['claim'] = lostReply;
    await requestCode(tester);
    await typeInto(tester, 'Code', '654321');
    await press(tester, 'Create the admin');
    expect(find.text('Not confirmed'), findsOneWidget);
    expect(find.text(setupToken), findsNothing);
    expect(session.count('claim'), 1);
    await press(tester, 'Start again');
    expect(fieldText(tester, tokenLabel), isEmpty);
    expect(fieldFocused(tester, tokenLabel), isTrue);
    expect(fieldText(tester, adminAddress), 'jonas@example.org');
  });

  testWidgets('a lost claim reply offers the ordinary sign-in', (tester) async {
    session.failures['claim'] = lostReply;
    final browser = await requestCode(tester);
    await typeInto(tester, 'Code', '654321');
    await press(tester, 'Create the admin');
    await press(tester, 'sign in');
    expect(browser.value.uri.path, '/sign-in');
    expect(fieldText(tester, signInAddress), isEmpty);
  });

  testWidgets('leaving drops the token', (tester) async {
    final browser = await requestCode(tester, address: 'nobody');
    final token = signInTextField(tester, tokenLabel).controller!;
    await press(tester, 'Sign in');
    expect(browser.value.uri.path, '/sign-in');
    expect(isDisposed(token), isTrue);
    await browseTo(tester, browser, '/first-admin');
    expect(fieldText(tester, tokenLabel), isEmpty);
  });
}
