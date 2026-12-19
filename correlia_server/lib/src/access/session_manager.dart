import 'key_check.dart';
import 'key_watch.dart';
import 'session_store.dart';

/// The reason a person's own ending of another of their sessions records.
const endedByPersonReason = 'ended';

/// The reason `people.endSessions` records.
const endedByAdminReason = 'admin';

/// What a session change came to.
sealed class SessionChange {
  const SessionChange();
}

/// The change committed: [ended] are the sessions it ended, and [current]
/// says whether the caller's own session was one of them.
final class SessionsEnded extends SessionChange {
  /// A committed change.
  const SessionsEnded({required this.current, required this.ended});

  /// Whether the caller's current session ended.
  final bool current;

  /// The ended session ids, in id order.
  final List<int> ended;
}

/// Why a session change was refused; nothing changed.
enum SessionRefusal {
  /// The caller's session ended while the call waited (HTTP 401).
  signedOut,

  /// The caller is no longer an active admin (HTTP 403).
  forbidden,

  /// No such session of the caller, or no such person (`not_found`).
  notFound,

  /// An admin named their own person id (`own_account`).
  ownAccount,
}

/// A refused change.
final class SessionChangeRefused extends SessionChange {
  /// A refusal for [refusal].
  const SessionChangeRefused(this.refusal);

  /// Why.
  final SessionRefusal refusal;
}

/// The change did not commit, or its outcome is unknown (HTTP 503).
final class SessionChangeUnavailable extends SessionChange {
  /// An unavailable answer, with the error class as [reason].
  const SessionChangeUnavailable(this.reason);

  /// The error class.
  final String reason;
}

/// Points a test can hold a session change at.
enum SessionChangeStep {
  /// Inside the transaction, before the first lock.
  beforeLocks,
}

/// A test hook run at each [SessionChangeStep].
typedef SessionChangeProbe = Future<void> Function(SessionChangeStep step);

final class _Refused implements Exception {
  const _Refused(this.refusal);

  final SessionRefusal refusal;
}

/// A person's own session changes and the admin's `people.endSessions`
/// (D18): each locks in the order of D18 and rechecks the caller's session
/// under those locks before it changes anything.
final class SessionManager {
  /// A manager whose transactions run through [transact].
  SessionManager({required this.transact, required this.log, this.probe});

  /// Runs one transaction on a write place.
  final Transact transact;

  /// Writes one log line.
  final void Function(String line) log;

  /// The test hook.
  final SessionChangeProbe? probe;

  /// Ends [personId]'s live session named [handle] for the caller's
  /// session [callerSessionId]; the caller's own session ends as a
  /// sign-out does.
  Future<SessionChange> endOne({
    required int personId,
    required int callerSessionId,
    required List<int> handle,
  }) => _run('Session end', (tx) async {
    await _lockOwn(tx, personId, callerSessionId);
    final target = await tx.query(
      '''
      SELECT id FROM person_session
      WHERE "personId" = @person AND handle = @handle AND "endedAt" IS NULL
      ''',
      {'person': personId, 'handle': handle},
    );
    if (target.isEmpty) throw const _Refused(SessionRefusal.notFound);
    final id = target.single[0]! as int;
    final current = id == callerSessionId;
    final ended = await endSessions(
      tx,
      personId: personId,
      reason: current ? 'signed out' : endedByPersonReason,
      actor: 'person:$personId',
      sessionId: id,
    );
    return SessionsEnded(current: current, ended: ended);
  });

  /// Ends every live session of [personId] but the caller's
  /// [callerSessionId].
  Future<SessionChange> endAllOthers({
    required int personId,
    required int callerSessionId,
  }) => _run('Session end', (tx) async {
    await _lockOwn(tx, personId, callerSessionId);
    final ended = await endSessions(
      tx,
      personId: personId,
      reason: endedByPersonReason,
      actor: 'person:$personId',
      exceptSessionId: callerSessionId,
    );
    return SessionsEnded(current: false, ended: ended);
  });

  /// Ends every live session of [targetId] and voids their pending code,
  /// for the admin [adminId] calling from [adminSessionId].
  Future<SessionChange> endPersonSessions({
    required int adminId,
    required int adminSessionId,
    required int targetId,
  }) => _run('Admin session end', (tx) async {
    await probe?.call(SessionChangeStep.beforeLocks);
    final guard = await tx.query(
      'SELECT generation FROM first_admin WHERE slot = 1 FOR UPDATE',
    );
    if (guard.isEmpty) throw StateError('no first-admin row');
    final people = {
      for (final row in await tx.query(
        '''
        SELECT id, role, state FROM person WHERE id IN (@admin, @target)
        ORDER BY id FOR UPDATE
        ''',
        {'admin': adminId, 'target': targetId},
      ))
        row[0]! as int: (role: row[1]! as String, state: row[2]! as String),
    };
    final sessions = await tx.query(
      '''
      SELECT id, "endedAt" FROM person_session
      WHERE id = @caller OR ("personId" = @target AND "endedAt" IS NULL)
      ORDER BY id FOR UPDATE
      ''',
      {'caller': adminSessionId, 'target': targetId},
    );
    final callerLive = sessions.any(
      (row) => row[0] == adminSessionId && row[1] == null,
    );
    if (!callerLive) throw const _Refused(SessionRefusal.signedOut);
    final admin = people[adminId];
    if (admin?.role != 'admin' || admin?.state != 'active') {
      throw const _Refused(SessionRefusal.forbidden);
    }
    if (targetId == adminId) throw const _Refused(SessionRefusal.ownAccount);
    final target = people[targetId];
    if (target == null || target.state == 'removed') {
      throw const _Refused(SessionRefusal.notFound);
    }
    final ended = await endSessions(
      tx,
      personId: targetId,
      reason: endedByAdminReason,
      actor: 'person:$adminId',
    );
    await tx.query('DELETE FROM sign_in_code WHERE "personId" = @id', {
      'id': targetId,
    });
    return SessionsEnded(current: false, ended: ended);
  });

  /// Locks [personId] and their live sessions, then rechecks that the
  /// caller's session is one of them.
  Future<void> _lockOwn(SqlTx tx, int personId, int callerSessionId) async {
    await probe?.call(SessionChangeStep.beforeLocks);
    await tx.query('SELECT id FROM person WHERE id = @id FOR UPDATE', {
      'id': personId,
    });
    final live = await tx.query(
      '''
      SELECT id FROM person_session
      WHERE "personId" = @person AND "endedAt" IS NULL
      ORDER BY id FOR UPDATE
      ''',
      {'person': personId},
    );
    if (!live.any((row) => row[0] == callerSessionId)) {
      throw const _Refused(SessionRefusal.signedOut);
    }
  }

  Future<SessionChange> _run(
    String what,
    Future<SessionsEnded> Function(SqlTx tx) body,
  ) async {
    switch (await transact<SessionsEnded>(body)) {
      case TxCommitted(:final value):
        return value;
      case TxRolledBack(error: _Refused(:final refusal)):
        return SessionChangeRefused(refusal);
      case TxRolledBack(:final error):
        log('$what not recorded: ${error.runtimeType}');
        return SessionChangeUnavailable('${error.runtimeType}');
      case TxUnknown(:final error):
        log('$what outcome unknown: ${error.runtimeType}');
        return SessionChangeUnavailable('${error.runtimeType}');
    }
  }
}
