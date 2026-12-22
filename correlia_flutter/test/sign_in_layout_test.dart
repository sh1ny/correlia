import 'package:correlia_flutter/src/console_foundation.dart';
import 'package:correlia_flutter/src/sign_in_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_fakes.dart';
import 'sign_in_fakes.dart';

const _longAddress =
    'maximiliana.featherstonehaugh-cholmondeley@operations.example.org';

void main() {
  setUpAll(() async {
    for (final (family, file) in [
      ('Atkinson Hyperlegible Next', 'AtkinsonHyperlegibleNext'),
      ('Atkinson Hyperlegible Mono', 'AtkinsonHyperlegibleMono'),
    ]) {
      final font = FontLoader(family)
        ..addFont(rootBundle.load('assets/fonts/$file.ttf'));
      await font.load();
    }
  });

  Future<void> open(
    WidgetTester tester,
    SignInForm form,
    Size size, {
    FakeSessionApi? session,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final platform = tester.binding.platformDispatcher
      ..platformBrightnessTestValue = brightness
      ..textScaleFactorTestValue = textScale;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    addTearDown(platform.clearTextScaleFactorTestValue);
    await openConsole(tester, session ?? FakeSessionApi(), switch (form) {
      SignInForm.signIn => '/sign-in',
      SignInForm.firstAdmin => '/first-admin',
    });
  }

  String addressLabel(SignInForm form) =>
      form == SignInForm.firstAdmin ? adminAddress : signInAddress;

  Future<void> submitAddress(
    WidgetTester tester,
    SignInForm form,
    String address,
  ) async {
    if (form == SignInForm.firstAdmin) {
      await typeInto(tester, tokenLabel, setupToken);
    }
    await typeInto(tester, addressLabel(form), address);
    await press(tester, 'Send me a code');
  }

  void expectFits(WidgetTester tester, SignInForm form, Size size) {
    expect(tester.takeException(), isNull);
    final card = tester.getRect(find.byKey(const ValueKey('sign-in-card')));
    expect(
      card.width,
      lessThanOrEqualTo(form == SignInForm.signIn ? 400 : 440),
    );
    expect(card.left, greaterThanOrEqualTo(16));
    expect(card.right, lessThanOrEqualTo(size.width - 16));
    expect(card.center.dx, moreOrLessEquals(size.width / 2, epsilon: 1));
    for (final text in find.byType(RichText).evaluate()) {
      final rect = tester.getRect(find.byWidget(text.widget));
      expect(rect.left, greaterThanOrEqualTo(card.left));
      expect(rect.right, lessThanOrEqualTo(card.right));
    }
    final control = size.width <= 700 ? 44.0 : 32.0;
    for (final kind in [FilledButton, TextField]) {
      for (final match in find.byType(kind).evaluate()) {
        expect(
          tester.getSize(find.byWidget(match.widget)).height,
          greaterThanOrEqualTo(control),
        );
      }
    }
  }

  group('both steps fit and expose focus labels and errors', () {
    for (final (size, textScale) in [
      (const Size(1280, 900), 1.0),
      (const Size(701, 900), 1.0),
      (const Size(700, 900), 1.0),
      (const Size(390, 844), 1.0),
      (const Size(320, 568), 2.0),
    ]) {
      for (final brightness in Brightness.values) {
        for (final form in SignInForm.values) {
          testWidgets(
            '${form.name}, ${size.width.toInt()} px, ×$textScale, ${brightness.name}',
            (tester) async {
              final session = FakeSessionApi();
              await open(
                tester,
                form,
                size,
                session: session,
                brightness: brightness,
                textScale: textScale,
              );
              final colors = ConsoleColors.of(
                tester.element(find.byKey(const ValueKey('sign-in-card'))),
              );
              expect(colors.dark, brightness == Brightness.dark);
              expectFits(tester, form, size);

              await submitAddress(tester, form, 'ada');
              expect(fieldFocused(tester, addressLabel(form)), isTrue);
              expectFits(tester, form, size);

              await submitAddress(tester, form, _longAddress);
              expect(fieldFocused(tester, 'Code'), isTrue);
              expectFits(tester, form, size);

              final enter = form == SignInForm.signIn
                  ? 'Sign in'
                  : 'Create the admin';
              await press(tester, enter);
              expect(find.text('The code has six digits.'), findsOneWidget);
              expectFits(tester, form, size);

              session.failures.addAll({
                'signIn': lostReply,
                'claim': lostReply,
              });
              await typeInto(tester, 'Code', '123456');
              await press(tester, enter);
              expect(find.text('Not confirmed'), findsOneWidget);
              expectFits(tester, form, size);
            },
          );
        }
      }
    }

    testWidgets('assistive technology hears labels, headings and errors', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(tester, SignInForm.signIn, const Size(390, 844));
      expect(
        find.semantics.byPredicate(
          (node) =>
              node.label == 'Sign in' &&
              node.getSemanticsData().headingLevel == 1,
        ),
        findsOne,
      );
      await submitAddress(tester, SignInForm.signIn, 'ada');
      final field = tester.getSemantics(
        find.descendant(
          of: signInField(signInAddress),
          matching: find.byType(EditableText),
        ),
      );
      expect(field.label, signInAddress);
      expect(field.hint, 'Enter a full email address.');
      expect(field.flagsCollection.isTextField, isTrue);
      expect(
        tester
            .getSemantics(find.text('Enter a full email address.'))
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      semantics.dispose();
    });
  });

  testWidgets('only the address and code offer autofill', (tester) async {
    for (final form in SignInForm.values) {
      await open(tester, form, const Size(1280, 900));
      final address = signInTextField(tester, addressLabel(form));
      expect(address.autofillHints, [AutofillHints.email]);
      expect(address.keyboardType, TextInputType.emailAddress);
      if (form == SignInForm.firstAdmin) {
        final token = signInTextField(tester, tokenLabel);
        // An empty list would still turn autofill on.
        expect(token.autofillHints, isNull);
        expect(token.autocorrect, isFalse);
        expect(token.enableSuggestions, isFalse);
        expect(
          token.spellCheckConfiguration,
          const SpellCheckConfiguration.disabled(),
        );
      }
      await submitAddress(tester, form, 'ada@example.org');
      final code = signInTextField(tester, 'Code');
      expect(code.autofillHints, [AutofillHints.oneTimeCode]);
      expect(code.keyboardType, TextInputType.number);
    }
  });

  testWidgets('the keyboard reaches every control in reading order', (
    tester,
  ) async {
    await open(tester, SignInForm.firstAdmin, const Size(1280, 900));
    expect(fieldFocused(tester, tokenLabel), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(fieldFocused(tester, adminAddress), isTrue);
    for (final label in ['Send me a code', 'Sign in']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(textFocused(tester, label), isTrue, reason: label);
    }
  });

  testWidgets('a long token shows its start once its field is left', (
    tester,
  ) async {
    await open(tester, SignInForm.firstAdmin, const Size(390, 844));
    await typeInto(tester, tokenLabel, setupToken);
    await tester.pumpAndSettle();
    final scroll = signInTextField(tester, tokenLabel).scrollController!;
    expect(scroll.offset, greaterThan(0));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await settle(tester);
    expect(scroll.offset, 0);
  });

  for (final (width, control) in [(1280.0, 32.0), (390.0, 44.0)]) {
    testWidgets('controls keep the drawn sizes at ${width.toInt()} px', (
      tester,
    ) async {
      for (final form in SignInForm.values) {
        await open(tester, form, Size(width, 900));
        await submitAddress(tester, form, 'ada@example.org');
        final field = tester.getRect(
          find.byWidget(signInTextField(tester, 'Code')),
        );
        expect(field.height, form == SignInForm.signIn ? 44 : control);
        final primary = tester.getRect(find.byType(FilledButton));
        final quiet = tester.getRect(signInButton('Use another address'));
        final card = tester.getRect(find.byKey(const ValueKey('sign-in-card')));
        expect(primary.height, control);
        expect(quiet.height, control);
        expect(primary.top - field.bottom, 12);
        expect(quiet.top - primary.bottom, 12);
        expect(primary.left - card.left, 29);
        expect(quiet.left - card.left, 21);
      }
    });
  }
}
