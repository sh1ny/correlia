import 'package:clock/clock.dart';
import 'package:correlia_client/correlia_client.dart' as rpc;
import 'package:correlia_server/src/feed/feed_runtime.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/people/people.dart';
import 'package:correlia_server/src/people/sign_in_mail.dart';
import 'package:correlia_server/src/people/sign_in_module.dart';
import 'package:correlia_server/src/people/sign_in_runtime.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:serverpod/serverpod.dart';
// Serverpod does not export the setter it offers tests.
// ignore: implementation_imports
import 'package:serverpod/src/server/server.dart' show ServerInternalMethods;
import 'package:serverpod_auth_idp_server/core.dart';
import 'package:test/test.dart';

import 'test_people.dart';

/// Keeps every code in memory instead of sending it.
final class RecordingMail implements SignInMail {
  /// The delivered codes, oldest first.
  final sent = <({String address, String code})>[];

  /// Runs before a delivery counts, to hold it or make it fail.
  Future<void> Function()? beforeSend;

  /// Whether the wait for a delivery ends before the message arrives anyway.
  bool late = false;

  /// The newest code sent to [address].
  String codeFor(String address) =>
      sent.lastWhere((mail) => mail.address == address).code;

  @override
  Future<void> sendCode(String address, String code) async {
    await beforeSend?.call();
    sent.add((address: address, code: code));
    if (late) throw const SignInMailFailure('late');
  }
}

/// A clock a test moves by hand, for the module, the server and the test.
final class MovableClock {
  /// The current time everywhere under [run].
  DateTime now = DateTime.utc(2030);

  /// Moves the clock forward.
  void advance(Duration by) => now = now.add(by);

  /// Runs [body] with this clock.
  T run<T>(T Function() body) => withClock(Clock(() => now), body);
}

/// A well-formed code other than [code].
String wrongCode(String code) => code == '111111' ? '222222' : '111111';

/// Adds an active person without going through an invitation.
Future<PersonRow> addPerson(
  Session session,
  String email, {
  PersonRole role = PersonRole.viewer,
}) => session.db.transaction((tx) => People.create(session, tx, email, role));

/// Waits until [count] database connections are blocked by another one.
///
/// Every round asks the server again, so it returns as soon as they queue.
Future<void> waitForBlocked(Session session, int count) async {
  while ((await session.db.unsafeQuery(
            'SELECT count(*) FROM pg_stat_activity WHERE '
            'datname = current_database() AND '
            'cardinality(pg_blocking_pids(pid)) > 0',
          )).single.single!
          as int <
      count) {}
}

/// Completes once the sign-in calls of this process hold [places] places.
///
/// A code request answers before its work. With no place held, every code is
/// mailed and saved, or its request has failed.
Future<void> signInWork([int places = 0]) async {
  while (SignInRuntime.active != places) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// The person a raw session [token] signs in, or null when it is refused.
Future<AuthenticationInfo?> authenticate(Session session, String token) =>
    AuthServices.instance.authenticationHandler(session, token);

/// Adds a person with [role] and returns a session token for them.
Future<String> signedInPerson(
  Session session,
  PersonRole role,
) async {
  final person = await addPerson(
    session,
    '${const Uuid().v4()}@example.test',
    role: role,
  );
  final issued =
      await AuthServices.getTokenManager<ServerSideSessionsTokenManager>()
          .issueToken(
            session,
            authUserId: person.authUserId,
            method: 'email',
            scopes: const {},
          );
  return issued.token;
}

/// Opens the calls of the running test server until the test ends and signs a
/// new person with [role] in to them. New codes go to `mail`.
Future<({rpc.Client client, String token, RecordingMail mail})> signedInCaller(
  Session session,
  PersonRole role,
) async {
  final (before, ready) = (FeedRuntime.role, SignInRuntime.ready);
  addTearDown(() {
    FeedRuntime.role = before;
    SignInRuntime.ready = ready;
  });
  FeedRuntime.role = ProcessRole.api;
  SignInRuntime.ready = () => true;
  final mail = RecordingMail();
  initializeSignIn(session.serverpod, mail);
  // `withServerpod` started the server before this sign-in was set up.
  session.serverpod.server.setAuthenticationHandlerForTesting(
    AuthServices.instance.authenticationHandler,
  );
  final token = await signedInPerson(session, role);
  final client = rpc.Client(
    'http://127.0.0.1:${session.serverpod.server.port}/',
  )..authKeyProvider = SessionBearer(token);
  addTearDown(client.close);
  return (client: client, token: token, mail: mail);
}
