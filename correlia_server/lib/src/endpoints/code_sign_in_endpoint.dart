import 'dart:async';

import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';

import '../console/console_access_policy.dart';
import '../generated/protocol.dart';
import '../people/code_sign_in.dart';
import '../people/sign_in_runtime.dart';

/// Signs invited people in with an emailed code.
class CodeSignInEndpoint extends Endpoint {
  @override
  bool get logSessions => false;

  /// Asks for a sign-in code.
  ///
  /// The answer comes before the server looks at the address. It is the same
  /// whether or not the address was invited, and when the server is too busy
  /// to look. It proves neither that a mail was sent nor that a code was
  /// saved: a crash can lose the request. Ask again when no mail comes.
  Future<void> requestCode(Session session, String email) async {
    _check(session);
    if (SignInRuntime.full) return;
    // This call's session closes with the answer, so the work opens its own.
    final pod = session.serverpod;
    unawaited(
      SignInRuntime.admit(
        SignInRefusedException(),
        () => Future(() => _mailCode(pod, email)),
      ),
    );
  }

  static Future<void> _mailCode(Serverpod pod, String email) async {
    try {
      await pod.withSession(
        (session) => CodeSignIn.requestCode(session, email),
        enableLogging: false,
      );
    } on Object catch (error) {
      // The session could not open or close. Nobody waits for this result.
      SignInRuntime.logFailure('A sign-in code request', error);
    }
  }

  /// Signs in with the newest code sent to [email].
  Future<AuthSuccess> signIn(Session session, String email, String code) {
    _check(session);
    return SignInRuntime.admit(
      SignInRefusedException(),
      () => CodeSignIn.signIn(session, email, code),
    );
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
