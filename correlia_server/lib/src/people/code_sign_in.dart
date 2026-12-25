import 'package:clock/clock.dart';
import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';
import 'package:serverpod_auth_idp_server/providers/email.dart';

import '../generated/protocol.dart';
import 'sign_in_runtime.dart';

/// Signs invited people in with an emailed code.
abstract final class CodeSignIn {
  /// Mails a code to [email] when it belongs to an active person.
  ///
  /// Always completes normally, once the code is saved or the request has
  /// failed. The endpoint answers its caller before this starts.
  static Future<void> requestCode(Session session, String email) async {
    final address = signInAddress(email);
    if (address == null) return;
    try {
      await session.db.transaction((tx) async {
        if (await _lockActive(session, address, tx) == null) return;
        await AuthServices.instance.emailIdp.startOtpLogin(
          session,
          email: address,
          transaction: tx,
        );
      });
    } on EmailAccountRequestException {
      // The address used up its requests.
    } on Object catch (error) {
      SignInRuntime.logFailure('A sign-in code request', error);
    }
  }

  /// Exchanges the newest code sent to [email] for a session.
  ///
  /// Throws one [SignInRefusedException] for every reason, so a caller cannot
  /// tell a wrong code from an unknown address.
  static Future<AuthSuccess> signIn(
    Session session,
    String email,
    String code,
  ) => exchange(session, code, (tx) async {
    final address = signInAddress(email);
    final person = address == null
        ? null
        : await _lockActive(session, address, tx);
    if (person == null) throw SignInRefusedException();
    final request = await EmailAccountOtpLoginRequest.db.findFirstRow(
      session,
      where: (t) => t.email.equals(address),
      transaction: tx,
    );
    if (request == null) throw SignInRefusedException();
    final proof = await AuthServices.instance.emailIdp.verifyOtpLoginCode(
      session,
      otpLoginRequestId: request.id!,
      verificationCode: code,
      transaction: tx,
    );
    final account = await EmailAccount.db.findFirstRow(
      session,
      where: (t) => t.email.equals(address),
      transaction: tx,
    );
    if (account?.authUserId != person.authUserId) {
      throw SignInRefusedException();
    }
    return proof.token;
  });

  /// Runs [prove] and issues a session for the proof it returns, in one
  /// transaction.
  ///
  /// Any failure becomes a [SignInRefusedException] and leaves no session. A
  /// browser page must ask for the cookie, or its script would get the token.
  static Future<AuthSuccess> exchange(
    Session session,
    String code,
    Future<String> Function(Transaction tx) prove,
  ) async {
    var issued = false;
    try {
      final fromPage = session.request?.headers['origin'] != null;
      if (!_codePattern.hasMatch(code) ||
          fromPage && !session.isWebAuthCookieRequest) {
        throw SignInRefusedException();
      }
      // The module checks expiry twice. With one fixed time a code cannot
      // expire in between, where the module would wait on our own row lock.
      return await withClock(
        Clock.fixed(clock.now()),
        () => session.db.transaction((tx) async {
          final proof = await prove(tx);
          final success = await AuthServices.instance.emailIdp.finishOtpLogin(
            session,
            otpLoginToken: proof,
            transaction: tx,
          );
          issued = true;
          return success;
        }),
      );
    } on Object catch (error) {
      // The reply of a failed call still carries the cookie the module set.
      if (issued) session.clearWebAuthCookie();
      if (error is! EmailAccountRequestException) {
        SignInRuntime.logFailure('A sign-in', error);
      }
      throw SignInRefusedException();
    }
  }

  /// Locks the active person with [address], or throws at once when another
  /// call holds them. Waiting calls would each keep a database connection.
  static Future<PersonRow?> _lockActive(
    Session session,
    String address,
    Transaction tx,
  ) => PersonRow.db.findFirstRow(
    session,
    where: (t) => t.email.equals(address) & t.active.equals(true),
    transaction: tx,
    lockMode: LockMode.forUpdate,
    lockBehavior: LockBehavior.noWait,
  );
}

final _codePattern = RegExp(r'^[0-9]{6}$');
