import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_app_harness.dart';
import 'console_fakes.dart';
import 'session_fakes.dart';

void main() {
  setUpAll(() async {
    final font = FontLoader('Atkinson Hyperlegible Next')
      ..addFont(rootBundle.load('assets/fonts/AtkinsonHyperlegibleNext.ttf'));
    await font.load();
  });

  for (final email in [
    'ada@example.org',
    'margaret.hamilton@operations.example.org',
  ]) {
    testWidgets('CS8 at 390 px the signed-in top bar is one row ($email)', (
      tester,
    ) async {
      final tab = AppTab(FakeOrigin(), FakeClock(testNow));
      await tab.open(tester, size: const Size(390, 844));
      await tab.answerWho(tester, who('s_one', email: email));
      expect(tester.takeException(), isNull);
      final caption = tester.getRect(find.text('Correlia'));
      final signOut = tester.getRect(find.byKey(const ValueKey('sign-out')));
      final person = tester.getRect(
        find.byKey(const ValueKey('signed-in-person')),
      );
      final state = tester.getRect(
        find.byKey(const ValueKey('connection-state')),
      );
      // One row, as the design's phone header: every part shares a centre
      // line and sits left to right inside the 16 px margins.
      for (final part in [signOut, person, state]) {
        expect((part.center.dy - caption.center.dy).abs(), lessThan(1));
      }
      expect(caption.right, lessThanOrEqualTo(person.left));
      expect(person.right, lessThanOrEqualTo(signOut.left));
      expect(signOut.right, lessThanOrEqualTo(state.left));
      expect(caption.left, greaterThanOrEqualTo(16));
      expect(state.right, lessThanOrEqualTo(390 - 16));
      // The whole address and role stay readable to assistive technology.
      expect(
        find.bySemanticsLabel(RegExp('${RegExp.escape(email)} · Admin')),
        findsOneWidget,
      );
    });
  }
}
