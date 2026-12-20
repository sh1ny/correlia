import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_fakes.dart';
import 'incident_console_fakes.dart';
import 'session_fakes.dart';
import 'sign_in_fakes.dart';

/// One console tab in a widget test: the app with fake storage, a fake
/// session API, fake lists and a fake sign-in API, on a shared [origin].
final class AppTab {
  AppTab(this.origin, this.clock) : storage = origin.tab();

  final FakeOrigin origin;
  final FakeClock clock;
  final FakeTabStorage storage;
  final session = FakeSessionApi();
  final alerts = FakeConsoleApi()
    ..initial = AlertSnapshot(
      alerts: [alertView(1, summary: 'Disk full')],
      omittedCount: 0,
      cursor: 'v1.1.0',
    );
  final incidents = FakeIncidentApi()..initial = window([incident('1')]);
  final signIn = FakeSignInApi();
  late final PlatformRouteInformationProvider urls;

  /// Each address the app reported, and whether it replaced the entry.
  final reports = <({String uri, bool replace})>[];

  /// The address the browser shows.
  String get address => urls.value.uri.toString();

  /// Opens the console at [path]; the session's first whoAmI stays open.
  ///
  /// The window is [size], by default 1440 by 900: the test font draws each glyph a full em
  /// wide, so state words such as Reconnecting need a desktop width.
  Future<void> open(
    WidgetTester tester, {
    String path = '/incidents',
    Size size = const Size(1440, 900),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      (call) async {
        if (call.method == 'routeInformationUpdated') {
          final arguments = call.arguments as Map<Object?, Object?>;
          reports.add((
            uri: arguments['uri']! as String,
            replace: arguments['replace']! as bool,
          ));
        }
        return null;
      },
    );
    urls = PlatformRouteInformationProvider(
      initialRouteInformation: RouteInformation(uri: Uri.parse(path)),
    );
    addTearDown(urls.dispose);
    addTearDown(() async {
      await alerts.close();
      await incidents.close();
    });
    await tester.pumpWidget(
      CorreliaApp(
        alertsApi: alerts,
        incidentsApi: incidents,
        sessionApi: session,
        signInApi: signIn,
        storage: storage,
        routeInformationProvider: urls,
        clock: clock.call,
        timerFactory: clock.timer,
      ),
    );
    await tester.pump();
  }

  /// Answers the open whoAmI with [person] and lets the console load.
  Future<void> answerWho(WidgetTester tester, SignedInPerson person) async {
    session.answerWho(person);
    await settle(tester);
  }

  /// Fails the open whoAmI with [error] and lets the console show it.
  Future<void> failWho(WidgetTester tester, Object error) async {
    session.failWho(error);
    await settle(tester);
  }

  /// Lets queued replies and frames run.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
  }

  /// Moves the test's clock, pumping after each timer.
  Future<void> advance(WidgetTester tester, Duration step) =>
      clock.advance(step, settle: () => tester.pump());

  /// Whether any list row is on screen.
  bool get showsRows =>
      find.byKey(const ValueKey('incident-1')).evaluate().isNotEmpty ||
      find.text('Disk full').evaluate().isNotEmpty;

  /// List reads and stream opens made so far.
  int get listCalls =>
      alerts.snapshots +
      alerts.cursors.length +
      alerts.streams.length +
      incidents.snapshots +
      incidents.feeds.length +
      incidents.streams.length;
}

/// The page shows the sign-in step.
bool showsSignIn() =>
    find.text('Send me a code').evaluate().isNotEmpty ||
    find.text('Enter the code').evaluate().isNotEmpty;

/// The person [handle] names, as `whoAmI` returns it.
SignedInPerson who(
  String handle, {
  int id = 7,
  String email = 'ada@example.org',
}) => SignedInPerson(
  personId: id,
  email: email,
  role: 'admin',
  sessionHandle: handle,
  installationId: '0123456789abcdef0123456789abcdef',
);
