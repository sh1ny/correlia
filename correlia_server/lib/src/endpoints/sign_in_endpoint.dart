import 'package:serverpod/serverpod.dart';

import '../access/access_check.dart';
import '../access/access_grant.dart';
import '../access/guarded_endpoints.dart';
import '../access/session_watch.dart';
import '../access/sign_in_codes.dart';
import '../access/sign_in_runtime.dart';
import '../generated/protocol.dart';

/// Sign-in by emailed code, and sign-out (accounts-and-sign-in).
///
/// The guarded dispatch has already checked the arguments' shape and read
/// the cookie's session before [signOut] runs.
class SignInEndpoint extends Endpoint {
  // Its arguments are addresses and codes; no session of it is logged.
  @override
  bool get logSessions => false;

  /// Asks for a sign-in code for [address].
  ///
  /// The answer is the same whether or not the address is invited (D5).
  Future<void> requestCode(Session session, String address) async {
    final service = SignInRuntime.of(session.serverpod);
    if (service == null) throw answerUnavailable(session);
    switch (await service.requestCode(address)) {
      case RequestAnswered():
        return;
      case RequestInvalid():
        throw AccessInputException(code: 'invalid_input');
      case RequestMailNotConfigured():
        throw AccessInputException(code: 'mail_not_configured');
      case RequestUnavailable():
        throw answerUnavailable(session);
    }
  }

  /// Exchanges [code] for a session of [address]; the reply sets the
  /// session cookie.
  Future<SignedInPerson> enterCode(
    Session session,
    String address,
    String code,
  ) async {
    final service = SignInRuntime.of(session.serverpod);
    if (service == null) throw answerUnavailable(session);
    final answer = await service.enterCode(
      address,
      code,
      userAgent: session.request?.headers['user-agent']?.firstOrNull,
    );
    switch (answer) {
      case EntrySignedIn(:final secret):
        final cookie = session.serverpod.config.authCookie;
        if (cookie != null) {
          session.setResponseCookie(cookie.buildSetCookieHeader(secret));
        }
        return SignedInPerson(
          personId: answer.personId,
          email: answer.email,
          role: answer.role,
          sessionHandle: answer.handle,
          installationId: answer.installationId,
        );
      case EntryRefused():
        throw AccessInputException(code: 'code_refused');
      case EntryInvalid():
        throw AccessInputException(code: 'invalid_input');
      case EntryUnavailable():
        throw answerUnavailable(session);
    }
  }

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
