import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';
import 'package:serverpod_auth_idp_server/providers/email.dart';

import '../generated/protocol.dart';
import '../runtime/process_options.dart';
import '../runtime/subsystem.dart';
import 'code_sign_in.dart';
import 'people.dart';
import 'sign_in_runtime.dart';

/// Turns the installer into the first admin, once.
abstract final class FirstAdmin {
  /// Makes a new installer token and forgets the previous one.
  ///
  /// Returns null once the first admin exists.
  static Future<String?> newToken(Session session) =>
      session.db.transaction((tx) async {
        await FirstAdminSetupRow.db.insert(
          session,
          [FirstAdminSetupRow(slot: 0, tokenDigest: '', claimed: false)],
          transaction: tx,
          ignoreConflicts: true,
        );
        final setup = (await FirstAdminSetupRow.db.findFirstRow(
          session,
          transaction: tx,
          lockMode: LockMode.forUpdate,
        ))!;
        if (setup.claimed) return null;
        final random = Random.secure();
        final token = base64UrlEncode(
          List.generate(32, (_) => random.nextInt(256)),
        ).replaceAll('=', '');
        await FirstAdminSetupRow.db.updateRow(
          session,
          FirstAdminSetupRow(
            id: setup.id,
            slot: 0,
            tokenDigest: _digest(token),
            claimed: false,
          ),
          transaction: tx,
        );
        return token;
      });

  /// Mails a code to [email] for the holder of the installer [token].
  ///
  /// Throws a [SignInRefusedException] for a wrong token and a
  /// [PeopleException] for text that is not one address. Otherwise completes
  /// normally. A failed delivery shows up in the server log.
  static Future<void> requestCode(
    Session session,
    String token,
    String email,
  ) async {
    try {
      await session.db.transaction((tx) async {
        final setup = await _lockOpenSetup(session, token, tx);
        final address = signInAddress(email);
        if (address == null) {
          throw PeopleException(reason: PeopleRefusal.invalidEmail);
        }
        // Saved first: the module sends a code only to an admitted address.
        final pending = await FirstAdminSetupRow.db.updateRow(
          session,
          setup.copyWith(pendingEmail: address, pendingRequestId: null),
          transaction: tx,
        );
        final requestId = await AuthServices.instance.emailIdp.startOtpLogin(
          session,
          email: address,
          transaction: tx,
        );
        await FirstAdminSetupRow.db.updateRow(
          session,
          pending.copyWith(pendingRequestId: requestId),
          transaction: tx,
        );
      });
    } on SignInRefusedException {
      rethrow;
    } on PeopleException {
      rethrow;
    } on EmailAccountRequestException {
      // The address used up its requests.
    } on Object catch (error) {
      SignInRuntime.logFailure('A first admin code request', error);
    }
  }

  /// Creates and signs in the first admin, and closes setup for good.
  ///
  /// Throws one [SignInRefusedException] unless [token], [email] and [code]
  /// all belong to the newest request.
  static Future<AuthSuccess> claim(
    Session session,
    String token,
    String email,
    String code,
  ) => CodeSignIn.exchange(session, code, (tx) async {
    final setup = await _lockOpenSetup(session, token, tx);
    final address = signInAddress(email);
    final requestId = setup.pendingRequestId;
    if (address == null || address != setup.pendingEmail || requestId == null) {
      throw SignInRefusedException();
    }
    final proof = await AuthServices.instance.emailIdp.verifyOtpLoginCode(
      session,
      otpLoginRequestId: requestId,
      verificationCode: code,
      transaction: tx,
    );
    await People.create(session, tx, address, PersonRole.admin);
    await FirstAdminSetupRow.db.updateRow(
      session,
      FirstAdminSetupRow(id: setup.id, slot: 0, tokenDigest: '', claimed: true),
      transaction: tx,
    );
    return proof.token;
  });

  /// Locks the setup row for the token holder, or throws at once when another
  /// call holds it.
  static Future<FirstAdminSetupRow> _lockOpenSetup(
    Session session,
    String token,
    Transaction tx,
  ) async {
    final setup = await FirstAdminSetupRow.db.findFirstRow(
      session,
      where: (t) =>
          t.claimed.equals(false) & t.tokenDigest.equals(_digest(token)),
      transaction: tx,
      lockMode: LockMode.forUpdate,
      lockBehavior: LockBehavior.noWait,
    );
    return setup ?? (throw SignInRefusedException());
  }

  static String _digest(String token) =>
      sha256.convert(utf8.encode(token)).toString();
}

/// Prints the installer token at every start until the first admin exists.
final class FirstAdminSubsystem extends Subsystem {
  /// Creates the subsystem.
  const FirstAdminSubsystem({required this.openSession, required this.log});

  /// Opens an independent database session.
  final Future<Session> Function() openSession;

  /// Receives the token. The server log is the only place it appears.
  final void Function(String line) log;

  @override
  String get name => 'first-admin';

  @override
  Set<ProcessRole> get roles => const {ProcessRole.api, ProcessRole.all};

  @override
  Future<void> start() async {
    final session = await openSession();
    try {
      if (await FirstAdmin.newToken(session) case final token?) {
        log('First admin setup token: $token');
      }
    } finally {
      await session.close();
    }
  }

  @override
  Future<void> stop() async {}
}
