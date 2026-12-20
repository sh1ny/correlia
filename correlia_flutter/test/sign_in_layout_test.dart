import 'package:correlia_flutter/src/console_foundation.dart';
import 'package:correlia_flutter/src/sign_in_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sign_in_fakes.dart';

const _sizes = [(1440.0, 900.0), (390.0, 844.0), (320.0, 568.0)];

enum _Page { signIn, firstAdmin }

void main() {
  setUpAll(() async {
    final font = FontLoader('Atkinson Hyperlegible Next')
      ..addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'));
    await font.load();
  });

  Future<void> show(
    WidgetTester tester,
    _Page page,
    Brightness brightness, {
    required bool codeStep,
  }) async {
    final api = FakeSignInApi(autoAnswer: true);
    await tester.pumpWidget(
      signInHost(
        switch (page) {
          _Page.signIn => SignInPage(
            api: api,
            onEntered: (_) {},
            checkSignedIn: () async => false,
          ),
          _Page.firstAdmin => FirstAdminPage(
            api: api,
            onEntered: (_) {},
            checkSignedIn: () async => false,
            onOpenSignIn: () {},
          ),
        },
        brightness: brightness,
      ),
    );
    await tester.pump();
    if (!codeStep) return;
    if (page == _Page.firstAdmin) {
      await typeInto(tester, 'Token from the server log', testToken);
      await typeInto(tester, 'Your email address', 'ada@example.org');
    } else {
      await typeInto(tester, 'Email address', 'ada@example.org');
    }
    await press(tester, 'Send me a code');
    await tester.pump();
    expect(find.text('Enter the code'), findsOneWidget);
  }

  void expectLaidOut(
    WidgetTester tester,
    _Page page,
    Brightness brightness,
    double width,
  ) {
    expect(tester.takeException(), isNull);
    final colors = ConsoleColors.of(
      tester.element(find.byKey(const ValueKey('sign-in-card'))),
    );
    expect(colors.dark, brightness == Brightness.dark);
    final card = tester.getRect(find.byKey(const ValueKey('sign-in-card')));
    final limit = page == _Page.signIn ? 400.0 : 440.0;
    expect(card.width, lessThanOrEqualTo(limit));
    expect(card.left, greaterThanOrEqualTo(16));
    expect(card.right, lessThanOrEqualTo(width - 16));
    expect((card.left - (width - card.right)).abs(), lessThan(1));
    final decoration =
        tester
                .widget<DecoratedBox>(
                  find.byKey(const ValueKey('sign-in-card')),
                )
                .decoration
            as BoxDecoration;
    expect(decoration.color, colors.surface);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      colors.ground,
    );
    for (final text in find.byType(RichText).evaluate()) {
      final rect = tester.getRect(find.byWidget(text.widget));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(width));
    }
    final phone = width < 700;
    for (final button in find.byType(FilledButton).evaluate()) {
      expect(
        tester.getSize(find.byWidget(button.widget)).height,
        greaterThanOrEqualTo(phone ? 44 : 32),
      );
    }
    for (final field in find.byType(TextField).evaluate()) {
      final input = field.widget as TextField;
      expect(
        find.ancestor(
          of: find.byWidget(input),
          matching: find.byWidgetPredicate(
            (widget) => widget is Semantics && widget.properties.label != null,
          ),
        ),
        findsWidgets,
      );
      expect(
        tester.getSize(find.byWidget(input)).height,
        greaterThanOrEqualTo(phone ? 44 : 32),
      );
      // The outline is drawn around the padded text, so the text must sit
      // in the middle of the field's box for the outline to fill it.
      final box = tester.getRect(find.byWidget(input));
      final text = tester.getRect(
        find.descendant(
          of: find.byWidget(input),
          matching: find.byType(EditableText),
        ),
      );
      expect(
        ((text.top - box.top) - (box.bottom - text.bottom)).abs(),
        lessThan(1),
        reason: 'text $text in field $box',
      );
    }
  }

  for (final (width, height) in _sizes) {
    for (final brightness in Brightness.values) {
      for (final page in _Page.values) {
        for (final codeStep in [false, true]) {
          testWidgets(
            'CS10 ${page.name} ${codeStep ? 'code' : 'first'} step at '
            '${width.toInt()} px, ${brightness.name}',
            (tester) async {
              await tester.binding.setSurfaceSize(Size(width, height));
              addTearDown(() => tester.binding.setSurfaceSize(null));
              await show(tester, page, brightness, codeStep: codeStep);
              expectLaidOut(tester, page, brightness, width);
            },
          );
        }
      }
    }
  }

  testWidgets('CS10 the link inside the first-admin note is underlined', (
    tester,
  ) async {
    await show(tester, _Page.firstAdmin, Brightness.light, codeStep: false);
    final link = tester.widget<RichText>(
      find.descendant(
        of: find.widgetWithText(TextButton, 'Sign in'),
        matching: find.byType(RichText),
      ),
    );
    expect(link.text.style?.decoration, TextDecoration.underline);
  });

  testWidgets('CS10 fields ask for email and one-time-code autofill', (
    tester,
  ) async {
    await show(tester, _Page.signIn, Brightness.light, codeStep: false);
    final address = signInTextField(tester, 'Email address');
    expect(address.autofillHints, contains(AutofillHints.email));
    expect(address.keyboardType, TextInputType.emailAddress);
    await show(tester, _Page.signIn, Brightness.light, codeStep: true);
    final code = signInTextField(tester, 'Code');
    expect(code.autofillHints, contains(AutofillHints.oneTimeCode));
    expect(code.keyboardType, TextInputType.number);

    await show(tester, _Page.firstAdmin, Brightness.light, codeStep: false);
    final claimAddress = signInTextField(tester, 'Your email address');
    expect(claimAddress.autofillHints, contains(AutofillHints.email));
    final token = signInTextField(tester, 'Token from the server log');
    expect(token.autofillHints, isEmpty);
    expect(token.autocorrect, isFalse);
    await show(tester, _Page.firstAdmin, Brightness.light, codeStep: true);
    final claimCode = signInTextField(tester, 'Code');
    expect(claimCode.autofillHints, contains(AutofillHints.oneTimeCode));
    expect(claimCode.keyboardType, TextInputType.number);
  });

  for (final (width, height) in _sizes.take(2)) {
    final control = width < 700 ? 44.0 : 32.0;
    for (final page in _Page.values) {
      testWidgets(
        'CS10 ${page.name} code step matches the design at ${width.toInt()} px',
        (tester) async {
          await tester.binding.setSurfaceSize(Size(width, height));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await show(tester, page, Brightness.light, codeStep: true);
          // Sign-in shows a large code field; first-admin a plain one.
          final field = tester.getRect(
            find.byWidget(signInTextField(tester, 'Code')),
          );
          expect(field.height, page == _Page.signIn ? 44 : control);
          // The quiet button is one control high, 12 px under the primary
          // button, as the design's stack spacing gives it.
          final primary = tester.getRect(find.byType(FilledButton));
          final quiet = tester.getRect(
            find.widgetWithText(TextButton, 'Use another address'),
          );
          expect(primary.height, control);
          expect(quiet.height, control);
          expect(quiet.top - primary.bottom, 12);
        },
      );
    }
  }

  for (final page in _Page.values) {
    testWidgets(
      'both steps of ${page.name} fit 320 px at twice the text size',
      (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(320, 568));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        tester.binding.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(
          tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
        );
        await show(tester, page, Brightness.light, codeStep: false);
        expectLaidOut(tester, page, Brightness.light, 320);
        await show(tester, page, Brightness.dark, codeStep: true);
        expectLaidOut(tester, page, Brightness.dark, 320);
      },
    );
  }
}
