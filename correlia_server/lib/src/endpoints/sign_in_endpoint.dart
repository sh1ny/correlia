import 'dart:async';

import 'package:serverpod/serverpod.dart';

import '../access/access_check.dart';
import '../access/access_grant.dart';
import '../access/guarded_endpoints.dart';
import '../access/session_watch.dart';
import '../access/sign_in_codes.dart';
import '../access/sign_in_runtime.dart';
import '../access/sign_out.dart';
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
      case RequestTokenRefused():
        throw AccessInputException(code: 'token_refused');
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
      case EntrySignedIn(:final secret, :final endedOthers):
        final cookie = session.serverpod.config.authCookie;
        if (cookie != null) {
          session.setResponseCookie(cookie.buildSetCookieHeader(secret));
        }
        // Sessions the limit ended lose their streams now, not at a tick.
        if (endedOthers) {
          unawaited(SessionWatch.of(session.serverpod)?.recheck());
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
      case EntryTokenRefused():
        throw AccessInputException(code: 'token_refused');
    }
  }

  /// Ends the cookie's session when its handle is [expectedSession].
  Future<SignOutOutcome> signOut(
    Session session,
    String expectedSession,
    String expectedInstallation,
  ) async {
    final caller = AccessGrant.of(session)?.caller;
    final service = SignInRuntime.signOutOf(session.serverpod);
    if (caller is! SignOutCaller || service == null) {
      throw answerUnavailable(session);
    }
    final result = await service.signOut(
      cookieSecret: caller.cookieSecret,
      expectedSession: expectedSession,
      expectedInstallation: expectedInstallation,
    );
    switch (result) {
      case SignOutUnavailable():
        throw answerUnavailable(session);
      case SignOutAnswered(answer: SignOutAnswer.signedOut):
        final cookie = session.serverpod.config.authCookie;
        if (cookie != null) {
          session.setResponseCookie(cookie.buildClearCookieHeader());
        }
        unawaited(SessionWatch.of(session.serverpod)?.recheck());
        return SignOutOutcome.signedOut;
      case SignOutAnswered(answer: SignOutAnswer.sessionChanged):
        return SignOutOutcome.sessionChanged;
      case SignOutAnswered(answer: SignOutAnswer.notSignedIn):
        return SignOutOutcome.notSignedIn;
      case SignOutAnswered(answer: SignOutAnswer.otherInstallation):
        return SignOutOutcome.otherInstallation;
    }
  }
}
