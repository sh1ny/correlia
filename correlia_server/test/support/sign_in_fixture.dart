import 'package:clock/clock.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/people/people.dart';
import 'package:correlia_server/src/people/sign_in_mail.dart';
import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';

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

/// The person a raw session [token] signs in, or null when it is refused.
Future<AuthenticationInfo?> authenticate(Session session, String token) =>
    AuthServices.instance.authenticationHandler(session, token);
