/// Sign-out (D21): ends the cookie's session when it is the expected one,
/// in one transaction that checks the key, the origin and the installation.
library;

import 'key_check.dart';
import 'key_watch.dart';
import 'session_secret.dart';
import 'session_store.dart';

/// The end reason and event detail of a sign-out.
const signedOutReason = 'signed out';

/// A sign-out's business answer, each from a transaction whose key and
/// origin matched.
enum SignOutAnswer {
  /// The expected session was live and is now ended.
  signedOut,

  /// The cookie names another live session; nothing changed.
  sessionChanged,

  /// No live session; at most a found expiry was recorded.
  notSignedIn,

  /// The sign-out names another installation; nothing changed.
  otherInstallation,
}

/// What a sign-out returns: its answer, or unavailable with nothing
/// changed.
sealed class SignOutResult {
  const SignOutResult();
}

/// A business answer.
final class SignOutAnswered extends SignOutResult {
  /// The [answer].
  const SignOutAnswered(this.answer);

  /// The answer.
  final SignOutAnswer answer;

  @override
  String toString() => 'SignOutAnswered($answer)';
}

/// Unavailable (HTTP 503): the key or origin differed, the row is missing,
/// or the transaction failed or its outcome is unknown.
final class SignOutUnavailable extends SignOutResult {
  /// Unavailable for [reason].
  const SignOutUnavailable(this.reason);

  /// Why, by class.
  final String reason;

  @override
  String toString() => 'SignOutUnavailable($reason)';
}

/// A pause point of the sign-out, for the test hooks.
enum SignOutStep {
  /// The session was read without locks; the person lock comes next.
  beforePersonLock,
}

/// The sign-out of one process.
final class SignOutService {
  /// A sign-out whose transactions run through [transact], comparing the
  /// key-check row with [keys].
  SignOutService({
    required this.transact,
    required this.keys,
    required this.log,
    this.onMismatch,
    this.probe,
  });

  /// Runs the transaction.
  final Transact transact;

  /// This process's key HMAC and console origin.
  final AccessKeys keys;

  /// Writes one log line.
  final void Function(String line) log;

  /// Told of a key or origin mismatch, which fails the process's verdict.
  final void Function({required bool origin, String? recorded})? onMismatch;

  /// The test hook.
  final Future<void> Function(SignOutStep step)? probe;

  /// Ends the session of [cookieSecret] when its handle is
  /// [expectedSession] and this installation is [expectedInstallation];
  /// both are already checked for shape.
  Future<SignOutResult> signOut({
    required String? cookieSecret,
    required String expectedSession,
    required String expectedInstallation,
  }) async {
    final bytes = cookieSecret == null
        ? null
        : parseSessionSecret(cookieSecret);
    final result = await transact<SignOutAnswer>(
      (tx) => _signOut(tx, bytes, expectedSession, expectedInstallation),
    );
    switch (result) {
      case TxCommitted(:final value):
        return SignOutAnswered(value);
      case TxRolledBack(error: final _Mismatch mismatch):
        return SignOutUnavailable(mismatch.reason);
      case TxRolledBack(:final error):
        log('Sign-out not recorded: ${error.runtimeType}');
        return SignOutUnavailable('${error.runtimeType}');
      case TxUnknown(:final error):
        log('Sign-out outcome unknown: ${error.runtimeType}');
        return SignOutUnavailable('${error.runtimeType}');
    }
  }

  Future<SignOutAnswer> _signOut(
    SqlTx tx,
    List<int>? bytes,
    String expectedSession,
    String expectedInstallation,
  ) async {
    final found = bytes == null
        ? const <List<Object?>>[]
        : await tx.query(
            'SELECT id, "personId" FROM person_session '
            'WHERE "tokenDigest" = @digest',
            {'digest': sessionDigest(bytes)},
          );
    await probe?.call(SignOutStep.beforePersonLock);
    final session = found.isEmpty
        ? null
        : (id: found.single[0]! as int, personId: found.single[1]! as int);
    if (session != null) {
      await tx.query('SELECT id FROM person WHERE id = @id FOR UPDATE', {
        'id': session.personId,
      });
      await tx.query(
        'SELECT id FROM person_session WHERE id = @id FOR UPDATE',
        {
          'id': session.id,
        },
      );
    }
    // Compared on the row read once the locks are held, so a reset that
    // changed the key or origin while this waited answers unavailable.
    final row = await readKeyCheck(tx, lock: 'FOR SHARE');
    if (row == null || row.keyDiffers(keys)) {
      onMismatch?.call(origin: false);
      throw const _Mismatch('key_mismatch');
    }
    if (row.originDiffers(keys)) {
      onMismatch?.call(origin: true, recorded: row.origin);
      throw const _Mismatch('origin_mismatch');
    }
    if (row.installationId != expectedInstallation) {
      return SignOutAnswer.otherInstallation;
    }
    if (session == null) return SignOutAnswer.notSignedIn;
    final state = await tx.query(
      '''
      WITH $clockSampleSql
      SELECT s."endedAt" IS NOT NULL, $sessionDeadlineSql <= t.now, s.handle
      FROM person_session s, t WHERE s.id = @id
      ''',
      {'id': session.id},
    );
    final [ended as bool, expired as bool, handle] = state.single;
    if (ended) return SignOutAnswer.notSignedIn;
    if (expired) {
      // Upkeep, not the sign-out's change: the found expiry is recorded.
      await expireSession(tx, session.id);
      return SignOutAnswer.notSignedIn;
    }
    if (base64UrlNoPad(_bytes(handle)) != expectedSession) {
      return SignOutAnswer.sessionChanged;
    }
    await endSessions(
      tx,
      personId: session.personId,
      reason: signedOutReason,
      actor: 'person:${session.personId}',
      sessionId: session.id,
    );
    return SignOutAnswer.signedOut;
  }
}

List<int> _bytes(Object? value) => switch (value) {
  final List<int> bytes => bytes,
  _ => throw StateError('expected bytes, got ${value.runtimeType}'),
};

final class _Mismatch implements Exception {
  const _Mismatch(this.reason);

  final String reason;
}
