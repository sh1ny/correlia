import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/sign_in_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sign_in_fakes.dart';

const _wrongCode =
    'This code is wrong or older than 10 minutes. Ask for a new one.';
const _noAnswer = 'Correlia did not answer. Try again in a moment.';

void main() {
  late FakeSignInApi api;
  late List<SignedInPerson> entered;
  late int checks;
  late bool signedInAfterLoss;

  setUp(() {
    api = FakeSignInApi();
    entered = [];
    checks = 0;
    signedInAfterLoss = false;
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      signInHost(
        SignInPage(
          api: api,
          onEntered: entered.add,
          checkSignedIn: () async {
            checks++;
            return signedInAfterLoss;
          },
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> reachCodeStep(WidgetTester tester) async {
    await typeInto(tester, 'Email address', 'ada@example.org');
    await press(tester, 'Send me a code');
    api.succeed();
    await tester.pump();
    await tester.pump();
  }

  testWidgets('CS3 sign in with a code', (tester) async {
    await open(tester);
    expect(find.text('Correlia'), findsOneWidget);
    expect(find.text('Sign in'), findsWidgets);
    expect(
      find.text(
        'Only invited people can sign in. An admin of your Correlia sends invitations.',
      ),
      findsOneWidget,
    );
    expect(fieldFocused(tester, 'Email address'), isTrue);

    await typeInto(tester, 'Email address', '  ada@example.org ');
    await press(tester, 'Send me a code');
    expect(api.calls.single.method, 'requestCode');
    expect(api.calls.single.arguments, ['ada@example.org']);
    api.succeed();
    await tester.pump();
    await tester.pump();

    expect(find.text('Enter the code'), findsOneWidget);
    expect(
      find.text(
        'If ada@example.org is invited, a six-digit code is on its way. It works for 10 minutes.',
      ),
      findsOneWidget,
    );
    expect(signInButton('Sign in'), findsOneWidget);
    expect(
      signInButton('Use another address'),
      findsOneWidget,
    );
    // CS11: focus follows the step.
    expect(fieldFocused(tester, 'Code'), isTrue);

    await typeInto(tester, 'Code', '123 456');
    await press(tester, 'Sign in');
    expect(api.calls.last.method, 'enterCode');
    expect(api.calls.last.arguments, ['ada@example.org', '123456']);
    api.succeed();
    await tester.pump();
    expect(entered, [testPerson]);
    expect(checks, 0);
    expect(signInTextField(tester, 'Code').controller!.text, isEmpty);
  });

  testWidgets('CS4 errors on the sign-in page', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);

    await typeInto(tester, 'Email address', 'ada@example');
    await press(tester, 'Send me a code');
    expect(api.calls, isEmpty);
    expect(find.text('Enter a full email address.'), findsOneWidget);
    _expectTiedError(tester, 'Email address', 'Enter a full email address.');

    await typeInto(tester, 'Email address', 'ada@example.org');
    await press(tester, 'Send me a code');
    api.succeed();
    await tester.pump();
    await tester.pump();
    expect(find.text('Enter a full email address.'), findsNothing);
    expect(find.text('Enter the code'), findsOneWidget);

    await typeInto(tester, 'Code', '12345');
    await press(tester, 'Sign in');
    expect(api.calls, hasLength(1));
    _expectTiedError(tester, 'Code', 'The code has six digits.');

    await typeInto(tester, 'Code', '654321');
    await press(tester, 'Sign in');
    api.fail(AccessInputException(code: 'code_refused'));
    await tester.pump();
    await tester.pump();
    expect(find.text('The code has six digits.'), findsNothing);
    _expectTiedError(tester, 'Code', _wrongCode);
    expect(signInTextField(tester, 'Code').controller!.text, isEmpty);
    // CS11: after the refusal focus is on the error.
    expect(textFocused(tester, _wrongCode), isTrue);
    expect(find.text('Enter the code'), findsOneWidget);
    expect(entered, isEmpty);
    expect(checks, 0);
    semantics.dispose();
  });

  testWidgets('CS11 focus follows the step', (tester) async {
    await open(tester);
    expect(fieldFocused(tester, 'Email address'), isTrue);
    await reachCodeStep(tester);
    expect(fieldFocused(tester, 'Code'), isTrue);
    await typeInto(tester, 'Code', '654321');
    await press(tester, 'Sign in');
    api.fail(AccessInputException(code: 'code_refused'));
    await tester.pump();
    await tester.pump();
    expect(fieldFocused(tester, 'Code'), isFalse);
    expect(textFocused(tester, _wrongCode), isTrue);
  });

  testWidgets('CS5 mail is not set up', (tester) async {
    await open(tester);
    await typeInto(tester, 'Email address', 'ada@example.org');
    await press(tester, 'Send me a code');
    api.fail(AccessInputException(code: 'mail_not_configured'));
    await tester.pump();
    await tester.pump();
    const message =
        'Correlia cannot send mail yet. The person who runs Correlia must set up sign-in mail.';
    expect(find.text(message), findsOneWidget);
    expect(textFocused(tester, message), isTrue);
    expect(find.text('Enter the code'), findsNothing);
    expect(
      signInTextField(tester, 'Email address').controller!.text,
      'ada@example.org',
    );
  });

  testWidgets('a request the server cannot answer stays on its step', (
    tester,
  ) async {
    await open(tester);
    await typeInto(tester, 'Email address', 'ada@example.org');
    await press(tester, 'Send me a code');
    api.fail(const ServerpodClientNetworkException('down'));
    await tester.pump();
    await tester.pump();
    expect(find.text(_noAnswer), findsOneWidget);
    expect(find.text('Enter the code'), findsNothing);

    await press(tester, 'Send me a code');
    api.fail(ServerpodClientUnknownHttpException('', 503));
    await tester.pump();
    await tester.pump();
    expect(find.text(_noAnswer), findsOneWidget);
    expect(find.text('Enter the code'), findsNothing);
  });

  testWidgets('a pressed button sends one request until it is answered', (
    tester,
  ) async {
    await open(tester);
    await typeInto(tester, 'Email address', 'ada@example.org');
    await press(tester, 'Send me a code');
    await press(tester, 'Send me a code');
    expect(api.calls, hasLength(1));
    api.succeed();
    await tester.pump();
    await tester.pump();
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Sign in');
    await press(tester, 'Sign in');
    expect(api.calls, hasLength(2));
  });

  testWidgets('Use another address returns to the address step', (
    tester,
  ) async {
    await open(tester);
    await reachCodeStep(tester);
    await typeInto(tester, 'Code', '12');
    await press(tester, 'Use another address');
    expect(find.text('Enter the code'), findsNothing);
    expect(fieldFocused(tester, 'Email address'), isTrue);
    expect(
      signInTextField(tester, 'Email address').controller!.text,
      'ada@example.org',
    );
    await press(tester, 'Send me a code');
    api.succeed();
    await tester.pump();
    await tester.pump();
    expect(signInTextField(tester, 'Code').controller!.text, isEmpty);
  });

  testWidgets('a lost entry reply asks who is signed in before any message', (
    tester,
  ) async {
    await open(tester);
    await reachCodeStep(tester);
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Sign in');
    api.fail(const ServerpodClientNetworkException('reset'));
    await tester.pump();
    await tester.pump();
    expect(checks, 1);
    expect(find.text(_noAnswer), findsOneWidget);
    expect(find.text(_wrongCode), findsNothing);
    expect(signInTextField(tester, 'Code').controller!.text, isEmpty);
    expect(textFocused(tester, _noAnswer), isTrue);
    expect(entered, isEmpty);

    signedInAfterLoss = true;
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Sign in');
    api.fail(ServerpodClientUnknownHttpException('', 503));
    await tester.pump();
    await tester.pump();
    expect(checks, 2);
    // The console opens as whoever whoAmI names; the page says nothing.
    expect(find.text(_noAnswer), findsNothing);
    expect(signInTextField(tester, 'Code').controller!.text, isEmpty);
  });

  testWidgets('SI27c the code lives only in its field and goes with the page', (
    tester,
  ) async {
    await open(tester);
    final address = signInTextField(tester, 'Email address').controller!;
    await reachCodeStep(tester);
    final code = signInTextField(tester, 'Code').controller!;
    await typeInto(tester, 'Code', '111111');
    await press(tester, 'Sign in');
    api.fail(AccessInputException(code: 'code_refused'));
    await tester.pump();
    await tester.pump();
    expect(code.text, isEmpty);
    await typeInto(tester, 'Code', '222222');
    await press(tester, 'Sign in');
    api.succeed();
    await tester.pump();
    expect(code.text, isEmpty);

    await tester.pumpWidget(signInHost(const SizedBox()));
    expect(isDisposed(code), isTrue);
    expect(isDisposed(address), isTrue);
  });
}

/// Checks that [message] is shown once as a live region and is the field's
/// description.
void _expectTiedError(WidgetTester tester, String label, String message) {
  expect(find.text(message), findsOneWidget);
  final field = tester.getSemantics(
    find.descendant(of: signInField(label), matching: find.byType(TextField)),
  );
  expect(field.hint, message);
  final error = tester.getSemantics(find.text(message));
  expect(error.flagsCollection.isLiveRegion, isTrue);
  expect(error.label, message);
}
