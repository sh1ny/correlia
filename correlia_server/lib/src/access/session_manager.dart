import 'dart:convert';
import 'dart:typed_data';

import 'access_rules.dart';
import 'key_check.dart';
import 'key_watch.dart';
import 'session_store.dart';

/// The reason a person's own ending of another of their sessions records.
const endedByPersonReason = 'ended';

/// The reason `people.endSessions` records.
const endedByAdminReason = 'admin';

/// The reason a removal records for each session it ends.
const endedByRemovalReason = 'removed';

/// The reason a lowered role records for each session it ends.
const endedByLoweredRoleReason = 'role lowered';

/// The access-event kind of an invitation; its detail is the role.
const personInvitedEventKind = 'person_invited';

/// The access-event kind of a role change; its detail is `<old> to <new>`.
const roleChangedEventKind = 'role_changed';

/// The access-event kind of a removal.
const personRemovedEventKind = 'person_removed';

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

/// An invitation committed: [personId] is the new person.
final class PersonInvited extends SessionChange {
  /// The invited person, as the invitation's transaction stored it.
  const PersonInvited(this.personId, this.invitedAt);

  /// The new person's id.
  final int personId;

  /// When the invitation's transaction stored the person.
  final DateTime invitedAt;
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

  /// An admin changed their own role (`own_role`).
  ownRole,

  /// The address already belongs to an invited or active person
  /// (`person_exists`).
  personExists,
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

  /// An admin write holds every lock and has not rechecked the caller.
  afterLocks,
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
    await _lockAdmin(
      tx,
      adminId: adminId,
      adminSessionId: adminSessionId,
      targetId: targetId,
      own: SessionRefusal.ownAccount,
    );
    final ended = await endSessions(
      tx,
      personId: targetId,
      reason: endedByAdminReason,
      actor: 'person:$adminId',
    );
    await _voidCode(tx, targetId);
    return SessionsEnded(current: false, ended: ended);
  });

  /// Invites [address], already in its stored form, as [role] with
  /// [displayName], for the admin [adminId] calling from [adminSessionId].
  Future<SessionChange> invite({
    required int adminId,
    required int adminSessionId,
    required String address,
    required PersonRole role,
    String? displayName,
  }) => _run('Invitation', (tx) async {
    await _lockAdmin(tx, adminId: adminId, adminSessionId: adminSessionId);
    final invited = await insertInvitation(
      tx,
      address: address,
      role: role,
      displayName: displayName,
      actor: 'person:$adminId',
    );
    if (invited == null) throw const _Refused(SessionRefusal.personExists);
    return PersonInvited(invited.id, invited.invitedAt);
  });

  /// Gives [targetId] the role [role], for the admin [adminId] calling from
  /// [adminSessionId]. A lower role ends the person's sessions and voids
  /// their pending code; a higher or equal one keeps both.
  Future<SessionChange> changeRole({
    required int adminId,
    required int adminSessionId,
    required int targetId,
    required PersonRole role,
  }) => _run('Role change', (tx) async {
    final target = await _lockAdmin(
      tx,
      adminId: adminId,
      adminSessionId: adminSessionId,
      targetId: targetId,
      own: SessionRefusal.ownRole,
    );
    final old = PersonRole.parse(target!.role);
    if (old == role) return const SessionsEnded(current: false, ended: []);
    final actor = 'person:$adminId';
    await tx.query(
      '''
      WITH $clockSampleSql,
      changed AS (
        UPDATE person SET role = @role WHERE id = @id RETURNING id)
      INSERT INTO access_event ("occurredAt", kind, "actorRef",
        "subjectPersonId", "subjectSessionId", "eventCount", detail)
      SELECT t.now, '$roleChangedEventKind', @actor, changed.id, NULL, 1,
        @detail
      FROM t, changed
      ''',
      {
        'id': targetId,
        'role': role.name,
        'actor': actor,
        'detail': '${target.role} to ${role.name}',
      },
    );
    // A stored role that is not a role counts as the highest, so any
    // change from it ends the sessions.
    if (old != null && role.index >= old.index) {
      return const SessionsEnded(current: false, ended: []);
    }
    final ended = await endSessions(
      tx,
      personId: targetId,
      reason: endedByLoweredRoleReason,
      actor: actor,
    );
    await _voidCode(tx, targetId);
    return SessionsEnded(current: false, ended: ended);
  });

  /// Removes [targetId], ending their sessions and voiding their pending
  /// code, for the admin [adminId] calling from [adminSessionId].
  Future<SessionChange> remove({
    required int adminId,
    required int adminSessionId,
    required int targetId,
  }) => _run('Removal', (tx) async {
    await _lockAdmin(
      tx,
      adminId: adminId,
      adminSessionId: adminSessionId,
      targetId: targetId,
      own: SessionRefusal.ownAccount,
    );
    final actor = 'person:$adminId';
    await tx.query(
      '''
      WITH $clockSampleSql,
      removed AS (
        UPDATE person SET state = 'removed', "emailKey" = NULL
        WHERE id = @id RETURNING id)
      INSERT INTO access_event ("occurredAt", kind, "actorRef",
        "subjectPersonId", "subjectSessionId", "eventCount", detail)
      SELECT t.now, '$personRemovedEventKind', @actor, removed.id, NULL, 1,
        NULL
      FROM t, removed
      ''',
      {'id': targetId, 'actor': actor},
    );
    final ended = await endSessions(
      tx,
      personId: targetId,
      reason: endedByRemovalReason,
      actor: actor,
    );
    await _voidCode(tx, targetId);
    return SessionsEnded(current: false, ended: ended);
  });

  /// Takes an admin write's locks in the order of D18: the guard, the
  /// caller's and [targetId]'s person rows in id order, then the caller's
  /// session and the target's live sessions in id order. Then rechecks
  /// that the caller's session is live and the caller an active admin,
  /// refuses [own] when the target is the caller, and returns the target,
  /// refusing a missing or removed one.
  Future<({String role, String state})?> _lockAdmin(
    SqlTx tx, {
    required int adminId,
    required int adminSessionId,
    int? targetId,
    SessionRefusal own = SessionRefusal.ownAccount,
  }) async {
    await probe?.call(SessionChangeStep.beforeLocks);
    final guard = await tx.query(
      'SELECT generation FROM first_admin WHERE slot = 1 FOR UPDATE',
    );
    if (guard.isEmpty) throw StateError('no first-admin row');
    final target = targetId ?? adminId;
    final people = {
      for (final row in await tx.query(
        '''
        SELECT id, role, state FROM person WHERE id IN (@admin, @target)
        ORDER BY id FOR UPDATE
        ''',
        {'admin': adminId, 'target': target},
      ))
        row[0]! as int: (role: row[1]! as String, state: row[2]! as String),
    };
    final sessions = await tx.query(
      '''
      SELECT id, "endedAt" FROM person_session
      WHERE id = @caller OR ("personId" = @target AND "endedAt" IS NULL)
      ORDER BY id FOR UPDATE
      ''',
      {'caller': adminSessionId, 'target': target},
    );
    await probe?.call(SessionChangeStep.afterLocks);
    final callerLive = sessions.any(
      (row) => row[0] == adminSessionId && row[1] == null,
    );
    if (!callerLive) throw const _Refused(SessionRefusal.signedOut);
    final admin = people[adminId];
    if (admin?.role != 'admin' || admin?.state != 'active') {
      throw const _Refused(SessionRefusal.forbidden);
    }
    if (targetId == null) return null;
    if (targetId == adminId) throw _Refused(own);
    final found = people[targetId];
    if (found == null || found.state == 'removed') {
      throw const _Refused(SessionRefusal.notFound);
    }
    return found;
  }

  Future<void> _voidCode(SqlTx tx, int personId) async {
    await tx.query('DELETE FROM sign_in_code WHERE "personId" = @id', {
      'id': personId,
    });
  }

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

  Future<SessionChange> _run<T extends SessionChange>(
    String what,
    Future<T> Function(SqlTx tx) body,
  ) async {
    switch (await transact<T>(body)) {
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

/// The sort key of [text]: the UTF-8 bytes of its lower-case form, whose
/// byte order is code-point order (`emailSort` and `nameSort`).
Uint8List sortKey(String text) =>
    Uint8List.fromList(utf8.encode(text.toLowerCase()));

/// Inserts the invitation of [address], already in its stored form, as
/// [role] named [displayName], with its access event naming [actor], in the
/// caller's transaction; returns the new person's id, or null when the
/// address belongs to an invited or active person already.
Future<({int id, DateTime invitedAt})?> insertInvitation(
  SqlTx tx, {
  required String address,
  required PersonRole role,
  required String? displayName,
  required String actor,
}) async {
  final taken = await tx.query(
    'SELECT 1 FROM person WHERE "emailKey" = @address',
    {'address': address},
  );
  if (taken.isNotEmpty) return null;
  final rows = await tx.query(
    '''
    WITH $clockSampleSql,
    invited AS (
      INSERT INTO person ("email", "emailKey", "emailSort", "displayName",
        "nameSort", "role", "state", "invitedAt", "codeChallenge",
        "codeHourCount")
      SELECT @address, @address, @addressSort, @name, @nameSort, @role,
        'invited', t.now, 0, 0
      FROM t
      RETURNING id, "invitedAt"),
    events AS (
      INSERT INTO access_event ("occurredAt", kind, "actorRef",
        "subjectPersonId", "subjectSessionId", "eventCount", detail)
      SELECT "invitedAt", '$personInvitedEventKind', @actor, id, NULL, 1,
        @role
      FROM invited)
    SELECT id, "invitedAt" FROM invited
    ''',
    {
      'address': address,
      'addressSort': sortKey(address),
      'name': displayName,
      'nameSort': sortKey(displayName ?? ''),
      'role': role.name,
      'actor': actor,
    },
  );
  return (
    id: rows.single[0]! as int,
    invitedAt: rows.single[1]! as DateTime,
  );
}
