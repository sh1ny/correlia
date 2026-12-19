import 'package:serverpod/serverpod.dart';

import '../access/guarded_endpoints.dart';
import '../access/first_admin_setup.dart';
import '../access/sign_in_address.dart';
import '../access/sign_in_codes.dart';
import '../access/sign_in_runtime.dart';
import '../generated/protocol.dart';

/// The first administrator's sign-in with a setup token (D17).
class FirstAdminEndpoint extends Endpoint {
  // Its arguments are tokens, addresses and codes; no session of it is
  // logged.
  @override
  bool get logSessions => false;

  /// Asks for a first-admin code for [address] with the setup [token].
  ///
  /// The answer is the same whether or not the claim's limit let the
  /// request through; a wrong, replaced or ended token answers
  /// `token_refused`.
  Future<void> requestCode(
    Session session,
    String token,
    String address,
  ) async {
    _checkShape(token, address);
    final service = SignInRuntime.of(session.serverpod);
    if (service == null) throw answerUnavailable(session);
    switch (await service.requestClaim(token, address)) {
      case RequestAnswered():
        return;
      case RequestInvalid():
        throw AccessInputException(code: 'invalid_input');
      case RequestMailNotConfigured():
        throw AccessInputException(code: 'mail_not_configured');
      case RequestTokenRefused():
        throw AccessInputException(code: 'token_refused');
      case RequestUnavailable():
        throw answerUnavailable(session);
    }
  }

  /// Exchanges [code] for the first administrator's session; the reply
  /// sets the session cookie.
  Future<SignedInPerson> enterCode(
    Session session,
    String token,
    String address,
    String code,
  ) async {
    _checkShape(token, address);
    final service = SignInRuntime.of(session.serverpod);
    if (service == null) throw answerUnavailable(session);
    final answer = await service.enterClaim(
      token,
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
      case EntryTokenRefused():
        throw AccessInputException(code: 'token_refused');
      case EntryRefused():
        throw AccessInputException(code: 'code_refused');
      case EntryInvalid():
        throw AccessInputException(code: 'invalid_input');
      case EntryUnavailable():
        throw answerUnavailable(session);
    }
  }

  /// Refuses an out-of-shape [token] or [address] with `invalid_input`,
  /// before any database work and without a charge (SI8g).
  static void _checkShape(String token, String address) {
    if (parseFirstAdminToken(token) == null || parseAddress(address) == null) {
      throw AccessInputException(code: 'invalid_input');
    }
  }
}
