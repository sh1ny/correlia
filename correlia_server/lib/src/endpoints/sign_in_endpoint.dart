import 'package:serverpod/serverpod.dart';

import '../access/access_check.dart';
import '../access/access_grant.dart';
import '../access/session_watch.dart';
import '../generated/protocol.dart';

/// Sign-in by emailed code, and sign-out (accounts-and-sign-in).
///
/// The guarded dispatch has already checked the arguments' shape and read
/// the cookie's session before [signOut] runs.
class SignInEndpoint extends Endpoint {
  /// Asks for a sign-in code for [address].
  Future<void> requestCode(Session session, String address) async {}

  /// Exchanges [code] for a session of [address].
  Future<SignedInPerson> enterCode(
    Session session,
    String address,
    String code,
  ) async => throw AccessInputException(code: 'code_refused');

  /// Ends the cookie's session when its handle is [expectedSession].
  Future<SignOutOutcome> signOut(
    Session session,
    String expectedSession,
    String expectedInstallation,
  ) async {
    final caller = AccessGrant.of(session)?.caller;
    if (caller is! SignOutCaller) return SignOutOutcome.notSignedIn;
    final found = caller.session;
    if (found == null) return SignOutOutcome.notSignedIn;
    if (found.handle != expectedSession) return SignOutOutcome.sessionChanged;
    await session.db.unsafeExecute(
      '''
      UPDATE person_session
      SET "endedAt" = correlia_now(), "endReason" = 'signed_out'
      WHERE id = @id AND "endedAt" IS NULL
      ''',
      parameters: QueryParameters.named({'id': found.sessionId}),
    );
    SessionWatch.of(session.serverpod)?.recheck();
    return SignOutOutcome.signedOut;
  }
}
