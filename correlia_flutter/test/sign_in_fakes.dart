import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/console_foundation.dart';
import 'package:correlia_flutter/src/sign_in_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The person a fake entry signs in.
final testPerson = SignedInPerson(
  personId: 7,
  email: 'ada@example.org',
  role: 'admin',
  sessionHandle: 's_handle_ada',
  installationId: '0123456789abcdef0123456789abcdef',
);

/// A well-formed first-admin token.
const testToken = 'fa1.AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';

/// One call the page made, with its arguments in order.
typedef SignInCall = ({String method, List<String> arguments});

/// Records every call and answers each when the test says so.
final class FakeSignInApi implements SignInApi {
  /// Answers every call at once with success.
  FakeSignInApi({this.autoAnswer = false});

  final bool autoAnswer;
  final calls = <SignInCall>[];
  final _open = <Completer<Object?>>[];

  /// Calls still waiting for an answer.
  int get waiting => _open.length;

  Future<T> _call<T>(String method, List<String> arguments, T success) {
    calls.add((method: method, arguments: arguments));
    if (autoAnswer) return Future.value(success);
    final answer = Completer<Object?>();
    _open.add(answer);
    return answer.future.then((_) => success);
  }

  /// Answers the oldest open call with success.
  void succeed() => _open.removeAt(0).complete(null);

  /// Answers the oldest open call with [error].
  void fail(Object error) => _open.removeAt(0).completeError(error);

  @override
  Future<void> requestCode(String address) =>
      _call('requestCode', [address], null);

  @override
  Future<SignedInPerson> enterCode(String address, String code) =>
      _call('enterCode', [address, code], testPerson);

  @override
  Future<void> requestFirstAdminCode(String token, String address) =>
      _call('requestFirstAdminCode', [token, address], null);

  @override
  Future<SignedInPerson> enterFirstAdminCode(
    String token,
    String address,
    String code,
  ) => _call('enterFirstAdminCode', [token, address, code], testPerson);
}

/// Hosts [page] in the console theme of [brightness].
Widget signInHost(Widget page, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: consoleTheme(brightness),
      themeAnimationDuration: Duration.zero,
      home: page,
    );

/// The field labelled [label] on the page.
Finder signInField(String label) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      widget.properties.label == label &&
      widget.child is TextField,
);

/// The text field labelled [label].
TextField signInTextField(WidgetTester tester, String label) =>
    tester.widget<TextField>(
      find.descendant(of: signInField(label), matching: find.byType(TextField)),
    );

/// Types [text] into the field labelled [label].
Future<void> typeInto(WidgetTester tester, String label, String text) async {
  await tester.ensureVisible(signInField(label));
  await tester.enterText(
    find.descendant(of: signInField(label), matching: find.byType(TextField)),
    text,
  );
  await tester.pump();
}

/// The button labelled [label].
Finder signInButton(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
);

/// Presses the button labelled [label].
Future<void> press(WidgetTester tester, String label) async {
  await tester.ensureVisible(signInButton(label));
  await tester.tap(signInButton(label));
  await tester.pump();
  await tester.pump();
}

/// Whether the field labelled [label] has keyboard focus.
bool fieldFocused(WidgetTester tester, String label) =>
    signInTextField(tester, label).focusNode!.hasPrimaryFocus;

/// Whether the text [text] has keyboard focus.
bool textFocused(WidgetTester tester, String text) =>
    Focus.of(tester.element(find.text(text))).hasPrimaryFocus;

/// Whether [controller] was disposed.
bool isDisposed(ChangeNotifier controller) {
  try {
    ChangeNotifier.debugAssertNotDisposed(controller);
    return false;
  } on FlutterError {
    return true;
  }
}
