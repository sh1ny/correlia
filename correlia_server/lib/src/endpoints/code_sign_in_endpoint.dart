import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';

import '../console/console_access_policy.dart';
import '../people/code_sign_in.dart';
import '../people/sign_in_runtime.dart';

/// Signs invited people in with an emailed code.
class CodeSignInEndpoint extends Endpoint {
  @override
  bool get logSessions => false;

  /// Asks for a sign-in code.
  ///
  /// The answer is the same whether or not the address was invited.
  Future<void> requestCode(Session session, String email) {
    _check(session);
    return CodeSignIn.requestCode(session, email);
  }

  /// Signs in with the newest code sent to [email].
  Future<AuthSuccess> signIn(Session session, String email, String code) {
    _check(session);
    return CodeSignIn.signIn(session, email, code);
  }

  static void _check(Session session) {
    final pod = session.serverpod;
    ConsoleAccessPolicy.checkCodeCall(
      pod.runMode,
      session.request,
      pod.config.allowedOrigins,
    );
    SignInRuntime.check(session);
  }
}
