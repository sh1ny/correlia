import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';

import '../generated/protocol.dart';
import '../people/first_admin.dart';
import '../people/sign_in_runtime.dart';

/// Lets the installer become the first admin.
class FirstAdminEndpoint extends Endpoint {
  @override
  bool get logSessions => false;

  /// Asks for a code for [email], with the token from the server log.
  Future<void> requestCode(Session session, String token, String email) {
    SignInRuntime.check(session);
    return SignInRuntime.admit(
      // Not the refusal of a wrong token: the server did not look at it.
      ConsoleAccessDeniedException(message: 'Sign-in is busy'),
      () => FirstAdmin.requestCode(session, token, email),
    );
  }

  /// Becomes the first admin with the same token and the emailed [code].
  Future<AuthSuccess> claim(
    Session session,
    String token,
    String email,
    String code,
  ) {
    SignInRuntime.check(session);
    return SignInRuntime.admit(
      SignInRefusedException(),
      () => FirstAdmin.claim(session, token, email, code),
    );
  }
}
