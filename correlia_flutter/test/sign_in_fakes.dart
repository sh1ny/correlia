import 'package:correlia_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';
import 'session_fakes.dart';

/// A token with the shape the server logs.
const setupToken = 'AAAAAAAAAAAAAAAAAAAA-BBBBBBBBBBBBBBBBBBBB_1';

const signInAddress = 'Email address';
const adminAddress = 'Your email address';
const tokenLabel = 'Token from the server log';

/// The three ways the console words a refused or unanswered call.
const refusedCode = 'This code did not work. Ask for a new one.';
const refusedToken = 'This token is wrong, or somebody has already used it.';
const noAnswer = 'Correlia did not confirm the request. Try again in a moment.';

/// Opens the whole console at [path], as a reload of that address does.
///
/// The returned provider stands for the browser's address bar.
Future<PlatformRouteInformationProvider> openConsole(
  WidgetTester tester,
  FakeSessionApi session,
  String path,
) async {
  final provider = PlatformRouteInformationProvider(
    initialRouteInformation: RouteInformation(uri: Uri.parse(path)),
  );
  final alerts = FakeConsoleApi();
  final incidents = FakeIncidentApi();
  addTearDown(provider.dispose);
  addTearDown(alerts.close);
  addTearDown(incidents.close);
  await tester.pumpWidget(
    CorreliaApp(
      key: UniqueKey(),
      alertsApi: alerts,
      incidentsApi: incidents,
      sessionApi: session,
      routeInformationProvider: provider,
      clock: () => testNow,
      timerFactory: FakeTimers().create,
    ),
  );
  await settle(tester);
  return provider;
}

/// Lets finished calls and the focus change after them reach the screen.
Future<void> settle(WidgetTester tester) async {
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump();
  }
}

/// Moves the browser to [path], as its Back button does.
Future<void> browseTo(
  WidgetTester tester,
  PlatformRouteInformationProvider browser,
  String path,
) async {
  await browser.didPushRouteInformation(
    RouteInformation(uri: Uri.parse(path)),
  );
  await settle(tester);
}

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

/// What the field labelled [label] holds.
String fieldText(WidgetTester tester, String label) =>
    signInTextField(tester, label).controller!.text;

/// Types or pastes [text] into the field labelled [label].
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
  await settle(tester);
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

/// Expects that the browser shows the list at [path].
void expectList(
  PlatformRouteInformationProvider browser,
  String path,
) {
  expect(browser.value.uri.path, path);
  expect(find.byKey(const ValueKey('sign-in-card')), findsNothing);
  expect(find.byKey(const ValueKey('tab-incidents')), findsOneWidget);
}
