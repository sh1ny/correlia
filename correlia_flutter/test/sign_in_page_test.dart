import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_fakes.dart';
import 'sign_in_fakes.dart';

void main() {
  late FakeSessionApi session;
  setUp(() => session = FakeSessionApi());

  Future<PlatformRouteInformationProvider> openCodeStep(
    WidgetTester tester, {
    String address = 'ada@example.org',
  }) async {
    final browser = await openConsole(tester, session, '/sign-in');
    await typeInto(tester, signInAddress, address);
    await press(tester, 'Send me a code');
    return browser;
  }

  testWidgets('spaced code opens Incidents as the confirmed person', (
    tester,
  ) async {
    final browser = await openCodeStep(tester, address: ' Ada@Example.org ');
    expect(
      find.text(
        'If Ada@Example.org is invited, check its inbox for a six-digit code. It works for 10 minutes.',
      ),
      findsOneWidget,
    );
    expect(fieldFocused(tester, 'Code'), isTrue);

    session.who = person('ada@example.org', role: PersonRole.incidentOperator);
    await typeInto(tester, 'Code', '123 456');
    expect(session.count('signIn'), 0, reason: 'typing never submits');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);

    expect(session.calls, contains('signIn Ada@Example.org 123456'));
    expectList(tester, browser, '/incidents');
    await openMenu(tester);
    expect(account('ada@example.org', 'operator'), findsOneWidget);
  });

  testWidgets('every acknowledgement permits the same address again', (
    tester,
  ) async {
    await openCodeStep(tester);
    await typeInto(tester, 'Code', '12');
    await press(tester, 'Use another address');

    expect(session.count('requestCode'), 1, reason: 'going back sends nothing');
    expect(fieldText(tester, signInAddress), 'ada@example.org');
    expect(fieldFocused(tester, signInAddress), isTrue);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(
      session.calls.where((call) => call.startsWith('requestCode')),
      ['requestCode ada@example.org', 'requestCode ada@example.org'],
    );
    expect(find.text('Enter the code'), findsOneWidget);
    expect(fieldText(tester, 'Code'), isEmpty);
  });

  group('distinguish field errors from the one code refusal', () {
    for (final address in [
      '',
      'ada',
      'ada@',
      'ada@example',
      'ada@example..',
      'ada @example.org',
      '${'a' * 243}@example.org',
    ]) {
      testWidgets('address of ${address.length} characters: "$address"', (
        tester,
      ) async {
        await openCodeStep(tester, address: address);
        expect(find.text('Enter a full email address.'), findsOneWidget);
        expect(fieldFocused(tester, signInAddress), isTrue);
        expect(session.count('requestCode'), 0);
      });
    }

    for (final code in ['', '12345', '1234567', '12345a', '１２３４５６']) {
      testWidgets('code "$code"', (tester) async {
        await openCodeStep(tester);
        await typeInto(tester, 'Code', code);
        await press(tester, 'Sign in');
        expect(find.text('The code has six digits.'), findsOneWidget);
        expect(fieldFocused(tester, 'Code'), isTrue);
        expect(session.count('signIn'), 0);
      });
    }

    testWidgets('an address the server refuses', (tester) async {
      session.failures['requestCode'] = PeopleException(
        reason: PeopleRefusal.invalidEmail,
      );
      await openCodeStep(tester);
      expect(find.text('Enter a full email address.'), findsOneWidget);
      expect(fieldFocused(tester, signInAddress), isTrue);
    });

    testWidgets('a code the server refuses', (tester) async {
      session.failures['signIn'] = SignInRefusedException();
      final browser = await openCodeStep(tester);
      await typeInto(tester, 'Code', '123456');
      await press(tester, 'Sign in');
      expect(find.text(refusedCode), findsOneWidget);
      expect(fieldFocused(tester, 'Code'), isTrue);
      expect(browser.value.uri.path, '/sign-in');
      expect(session.stored, isNull);
    });
  });

  testWidgets('an unanswered request stays on its step without a replay', (
    tester,
  ) async {
    session.failures['requestCode'] = lostReply;
    await openCodeStep(tester);
    expect(find.text(noAnswer), findsOneWidget);
    expect(textFocused(tester, noAnswer), isTrue);
    expect(fieldText(tester, signInAddress), 'ada@example.org');
    expect(session.count('requestCode'), 1);
  });

  testWidgets('a waiting call locks the step and runs once', (tester) async {
    final reply = session.hold('requestCode');
    await openCodeStep(tester);
    expect(signInTextField(tester, signInAddress).readOnly, isTrue);
    await tester.tap(signInButton('Send me a code'), warnIfMissed: false);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(session.count('requestCode'), 1);
    reply.complete();
    await settle(tester);
    expect(find.text('Enter the code'), findsOneWidget);
  });

  testWidgets('Code stays unfocused until sign-in refuses it', (tester) async {
    session.failures['signIn'] = SignInRefusedException();
    await openCodeStep(tester);
    final reply = session.hold('signIn');
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Sign in');
    expect(session.count('signIn'), 1);
    expect(fieldFocused(tester, 'Code'), isFalse);

    reply.complete();
    await settle(tester);
    expect(find.text(refusedCode), findsOneWidget);
    expect(fieldFocused(tester, 'Code'), isTrue);
  });

  testWidgets('an unanswered entry sends the reader to look, not to retry', (
    tester,
  ) async {
    session.failures['signIn'] = lostReply;
    final browser = await openCodeStep(tester);
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Sign in');
    expect(find.text('Not confirmed'), findsOneWidget);
    expect(textFocused(tester, 'Not confirmed'), isTrue);
    expect(session.count('signIn'), 1);

    // The server had accepted the code after all.
    session.who = person('ada@example.org');
    await press(tester, 'Open Incidents');
    expectList(tester, browser, '/incidents');
    await openMenu(tester);
    expect(account('ada@example.org', 'viewer'), findsOneWidget);
    expect(session.count('signIn'), 1);
  });

  testWidgets('starting again keeps the address and asks for a new code', (
    tester,
  ) async {
    session.failures['signIn'] = lostReply;
    await openCodeStep(tester);
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Sign in');
    await press(tester, 'Start again');
    expect(fieldText(tester, signInAddress), 'ada@example.org');
    expect(session.count('requestCode'), 1);
  });

  testWidgets('leaving the form drops its text and its late answer', (
    tester,
  ) async {
    final browser = await openCodeStep(tester);
    final reply = session.hold('signIn');
    await typeInto(tester, 'Code', '123456');
    final code = signInTextField(tester, 'Code').controller!;
    await press(tester, 'Sign in');
    await browseTo(tester, browser, '/alerts');
    expect(isDisposed(code), isTrue);

    session.who = person('ada@example.org');
    reply.complete();
    await settle(tester);
    expectList(tester, browser, '/alerts');

    await browseTo(tester, browser, '/sign-in');
    expect(fieldText(tester, signInAddress), isEmpty);
  });

  testWidgets('an answer before the next frame cannot undo Back', (
    tester,
  ) async {
    final browser = await openCodeStep(tester);
    final reply = session.hold('signIn');
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Sign in');
    session.who = person('ada@example.org');

    await browser.didPushRouteInformation(
      RouteInformation(uri: Uri.parse('/alerts')),
    );
    reply.complete();
    await tester.idle();
    await settle(tester);

    expectList(tester, browser, '/alerts');
  });

  testWidgets('Back to the other list leaves the form that replaced a list', (
    tester,
  ) async {
    final browser = await openConsole(tester, session, '/incidents');
    await typeInto(tester, signInAddress, 'ada@example.org');
    await press(tester, 'Send me a code');
    await typeInto(tester, 'Code', '123456');
    final code = signInTextField(tester, 'Code').controller!;
    final reply = session.hold('signIn');
    await press(tester, 'Sign in');
    await browseTo(tester, browser, '/alerts');
    expect(isDisposed(code), isTrue);
    expect(fieldText(tester, signInAddress), isEmpty);

    session.who = person('ada@example.org');
    reply.complete();
    await settle(tester);
    expectList(tester, browser, '/alerts');
  });
}
