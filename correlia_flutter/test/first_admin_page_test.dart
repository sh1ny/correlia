import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/sign_in_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sign_in_fakes.dart';

const _tokenLabel = 'Token from the server log';
const _addressLabel = 'Your email address';
const _badToken = 'This token is wrong, or somebody has already used it.';
const _noAnswer = 'Correlia did not answer. Try again in a moment.';

void main() {
  late FakeSignInApi api;
  late List<SignedInPerson> entered;
  late int checks;
  late int signInOpened;

  setUp(() {
    api = FakeSignInApi();
    entered = [];
    checks = 0;
    signInOpened = 0;
  });

  Future<void> open(WidgetTester tester, {Key? key}) async {
    await tester.pumpWidget(
      signInHost(
        FirstAdminPage(
          key: key,
          api: api,
          onEntered: entered.add,
          checkSignedIn: () async {
            checks++;
            return false;
          },
          onOpenSignIn: () => signInOpened++,
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> reachCodeStep(WidgetTester tester) async {
    await typeInto(tester, _tokenLabel, testToken);
    await typeInto(tester, _addressLabel, 'ada@example.org');
    await press(tester, 'Send me a code');
    api.succeed();
    await tester.pump();
    await tester.pump();
  }

  testWidgets('CS6 create the first admin', (tester) async {
    await open(tester);
    expect(find.text('Correlia'), findsOneWidget);
    expect(find.text('Create the first admin'), findsOneWidget);
    expect(
      find.text(
        'This Correlia has no admin yet. On its first start it wrote a token to the server log. The token works once.',
      ),
      findsOneWidget,
    );
    expect(find.text('Is there an admin already?'), findsOneWidget);
    expect(fieldFocused(tester, _tokenLabel), isTrue);

    await typeInto(tester, _tokenLabel, ' $testToken\n');
    await typeInto(tester, _addressLabel, 'ada@example.org');
    await press(tester, 'Send me a code');
    expect(api.calls.single.method, 'requestFirstAdminCode');
    expect(api.calls.single.arguments, [testToken, 'ada@example.org']);
    api.succeed();
    await tester.pump();
    await tester.pump();

    expect(find.text('Enter the code'), findsOneWidget);
    expect(
      find.text(
        'A six-digit code is on its way to ada@example.org. It works for 10 minutes. When you enter it, you become the admin and the token stops working.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'No mail? Check the mail settings on the server. The token still works.',
      ),
      findsOneWidget,
    );
    expect(fieldFocused(tester, 'Code'), isTrue);

    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Create the admin');
    expect(api.calls.last.method, 'enterFirstAdminCode');
    expect(api.calls.last.arguments, [testToken, 'ada@example.org', '123456']);
    api.succeed();
    await tester.pump();
    expect(entered, [testPerson]);
  });

  testWidgets('the sign-in link opens the sign-in page', (tester) async {
    await open(tester);
    await press(tester, 'Sign in');
    expect(signInOpened, 1);
  });

  testWidgets('CS7 a wrong or used token', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await typeInto(tester, _addressLabel, 'ada@example.org');
    await press(tester, 'Send me a code');
    expect(api.calls, isEmpty);
    expect(find.text('Paste the token from the server log.'), findsOneWidget);
    expect(
      tester
          .getSemantics(
            find.descendant(
              of: signInField(_tokenLabel),
              matching: find.byType(TextField),
            ),
          )
          .hint,
      'Paste the token from the server log.',
    );

    await typeInto(tester, _tokenLabel, testToken);
    await press(tester, 'Send me a code');
    api.fail(AccessInputException(code: 'token_refused'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Paste the token from the server log.'), findsNothing);
    expect(find.text(_badToken), findsOneWidget);
    expect(
      tester
          .getSemantics(
            find.descendant(
              of: signInField(_tokenLabel),
              matching: find.byType(TextField),
            ),
          )
          .hint,
      _badToken,
    );
    expect(
      tester.getSemantics(find.text(_badToken)).flagsCollection.isLiveRegion,
      isTrue,
    );
    expect(textFocused(tester, _badToken), isTrue);
    expect(find.text('Create the first admin'), findsOneWidget);
    // SI27c: a refused token leaves no copy in its field.
    expect(signInTextField(tester, _tokenLabel).controller!.text, isEmpty);
    expect(
      signInTextField(tester, _addressLabel).controller!.text,
      'ada@example.org',
    );
    semantics.dispose();
  });

  testWidgets('a token that is not a token is refused without a request', (
    tester,
  ) async {
    await open(tester);
    await typeInto(tester, _tokenLabel, 'not-a-token');
    await typeInto(tester, _addressLabel, 'ada@example.org');
    await press(tester, 'Send me a code');
    expect(api.calls, isEmpty);
    expect(find.text(_badToken), findsOneWidget);
    expect(signInTextField(tester, _tokenLabel).controller!.text, isEmpty);
  });

  testWidgets('a token with stray low bits is refused as a token', (
    tester,
  ) async {
    // 43 characters carry 258 bits for a 256-bit token: the last one must
    // leave its two low bits unset, or the server refuses the token.
    await open(tester);
    await typeInto(tester, _tokenLabel, 'fa1.${'A' * 42}B');
    await typeInto(tester, _addressLabel, 'ada@example.org');
    await press(tester, 'Send me a code');
    expect(api.calls, isEmpty);
    expect(find.text(_badToken), findsOneWidget);
    expect(find.text('Enter a full email address.'), findsNothing);
    expect(signInTextField(tester, _tokenLabel).controller!.text, isEmpty);
  });

  testWidgets('the token and address cannot change while they are sent', (
    tester,
  ) async {
    await open(tester);
    await typeInto(tester, _tokenLabel, testToken);
    await typeInto(tester, _addressLabel, 'ada@example.org');
    expect(signInTextField(tester, _tokenLabel).readOnly, isFalse);
    await press(tester, 'Send me a code');
    expect(api.waiting, 1);
    expect(signInTextField(tester, _tokenLabel).readOnly, isTrue);
    expect(signInTextField(tester, _addressLabel).readOnly, isTrue);
    api.succeed();
    await tester.pump();
    await tester.pump();
    expect(
      find.textContaining('on its way to ada@example.org.'),
      findsOneWidget,
    );
    await press(tester, 'Use another address');
    expect(signInTextField(tester, _tokenLabel).readOnly, isFalse);
    expect(signInTextField(tester, _addressLabel).readOnly, isFalse);
  });

  testWidgets('the address needs a domain', (tester) async {
    await open(tester);
    await typeInto(tester, _tokenLabel, testToken);
    await typeInto(tester, _addressLabel, 'ada');
    await press(tester, 'Send me a code');
    expect(api.calls, isEmpty);
    expect(find.text('Enter a full email address.'), findsOneWidget);
  });

  testWidgets('CS5 on the first-admin page', (tester) async {
    await open(tester);
    await typeInto(tester, _tokenLabel, testToken);
    await typeInto(tester, _addressLabel, 'ada@example.org');
    await press(tester, 'Send me a code');
    api.fail(AccessInputException(code: 'mail_not_configured'));
    await tester.pump();
    await tester.pump();
    expect(
      find.text(
        'Correlia cannot send mail yet. The person who runs Correlia must set up sign-in mail.',
      ),
      findsOneWidget,
    );
    expect(find.text('Create the first admin'), findsOneWidget);
    expect(signInTextField(tester, _tokenLabel).controller!.text, testToken);
  });

  testWidgets('CS7b a refused code, then a replaced token', (tester) async {
    await open(tester);
    await reachCodeStep(tester);
    await typeInto(tester, 'Code', '111111');
    await press(tester, 'Create the admin');
    api.fail(AccessInputException(code: 'code_refused'));
    await tester.pump();
    await tester.pump();
    const wrongCode =
        'This code is wrong or older than 10 minutes. Ask for a new one.';
    expect(find.text(wrongCode), findsOneWidget);
    expect(find.text('Enter the code'), findsOneWidget);
    expect(signInTextField(tester, 'Code').controller!.text, isEmpty);
    expect(textFocused(tester, wrongCode), isTrue);

    await typeInto(tester, 'Code', '222222');
    await press(tester, 'Create the admin');
    expect(api.calls.last.arguments, [testToken, 'ada@example.org', '222222']);
    api.fail(AccessInputException(code: 'token_refused'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Create the first admin'), findsOneWidget);
    expect(find.text(_badToken), findsOneWidget);
    expect(textFocused(tester, _badToken), isTrue);
    expect(signInTextField(tester, _tokenLabel).controller!.text, isEmpty);
    expect(signInTextField(tester, _addressLabel).controller!.text, isEmpty);
  });

  testWidgets('CS7c the first admin reply is lost', (tester) async {
    await open(tester);
    await reachCodeStep(tester);
    await typeInto(tester, 'Code', '123456');
    await press(tester, 'Create the admin');
    api.fail(const ServerpodClientNetworkException('dropped'));
    await tester.pump();
    await tester.pump();
    expect(checks, 1);
    expect(find.text(_noAnswer), findsOneWidget);
    expect(find.text('Enter the code'), findsOneWidget);
    expect(signInTextField(tester, 'Code').controller!.text, isEmpty);

    await typeInto(tester, 'Code', '654321');
    await press(tester, 'Create the admin');
    expect(api.calls.last.method, 'enterFirstAdminCode');
    expect(api.calls.last.arguments, [testToken, 'ada@example.org', '654321']);
    api.fail(AccessInputException(code: 'token_refused'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Create the first admin'), findsOneWidget);
    expect(signInTextField(tester, _tokenLabel).controller!.text, isEmpty);
    expect(signInTextField(tester, _addressLabel).controller!.text, isEmpty);
    expect(textFocused(tester, _badToken), isTrue);
  });

  testWidgets('Use another address keeps the token', (tester) async {
    await open(tester);
    await reachCodeStep(tester);
    await typeInto(tester, 'Code', '12');
    await press(tester, 'Use another address');
    expect(find.text('Create the first admin'), findsOneWidget);
    expect(signInTextField(tester, _tokenLabel).controller!.text, testToken);
    expect(fieldFocused(tester, _tokenLabel), isTrue);
  });

  testWidgets('SI27c the token and code go after each step and with the page', (
    tester,
  ) async {
    await open(tester);
    final token = signInTextField(tester, _tokenLabel).controller!;
    await reachCodeStep(tester);
    final code = signInTextField(tester, 'Code').controller!;
    await typeInto(tester, 'Code', '111111');
    await press(tester, 'Create the admin');
    api.fail(AccessInputException(code: 'code_refused'));
    await tester.pump();
    await tester.pump();
    expect(code.text, isEmpty);
    expect(token.text, testToken);
    await typeInto(tester, 'Code', '222222');
    await press(tester, 'Create the admin');
    api.succeed();
    await tester.pump();
    expect(code.text, isEmpty);
    expect(token.text, isEmpty);

    await tester.pumpWidget(signInHost(const SizedBox()));
    expect(isDisposed(token), isTrue);
    expect(isDisposed(code), isTrue);
  });
}
