/// Session writes that every caller shares: the conditional expiry, the
/// last-use touch, ending a person's sessions, and their access events
/// (D3, D11, D18, D20, D23).
///
/// Every write first locks its rows in one statement and then samples the
/// database clock once, in its next statement, for both its deadline
/// predicates and the value it stores (D11).
library;

import 'key_check.dart';

/// How long a session lives after its last recorded use.
const sessionIdleLimit = Duration(hours: 12);

/// How long a session lives after sign-in, whatever its use.
const sessionAbsoluteLimit = Duration(days: 7);

/// The least time between two recorded uses of one session.
const sessionTouchInterval = Duration(minutes: 1);

/// The access-event kind of a sign-in.
const signInEventKind = 'sign_in';

/// The access-event kind of the first admin's creation from the claim.
const firstAdminCreatedEventKind = 'first_admin_created';

/// The access-event kind of one ended session; its detail is the reason.
const sessionEndedEventKind = 'session_ended';

/// The actor of server upkeep: expiries found by a lookup or the sweep.
const serverActor = 'server';

/// The SQL of a session's deadline: the earlier of its idle and absolute
/// ends (12 hours and 7 days), for a table aliased `s`.
const sessionDeadlineSql =
    'LEAST(s."lastUsedAt" + make_interval(hours => 12), '
    's."createdAt" + make_interval(days => 7))';

/// The one clock sample of a session write, as a CTE named `t`.
const clockSampleSql = "t AS (SELECT correlia_now() AT TIME ZONE 'UTC' AS now)";

/// A pause point of the session writes, for the test hooks.
enum SessionStep {
  /// A touch holds its row lock and has not sampled the clock yet.
  touchLocked,

  /// An expiry write holds its row lock and has not sampled the clock yet.
  expiryLocked,

  /// The sweep has read its expiry candidates and not yet updated them.
  sweepCandidatesRead,

  /// A sweep batch won its advisory lock.
  sweepLockWon,

  /// A sweep batch lost its advisory lock and is giving its place back.
  sweepLockLost,

  /// A sweep batch committed.
  sweepBatchCommitted,
}

/// The test hook of the session writes, run at each [SessionStep].
typedef SessionProbe = Future<void> Function(SessionStep step);

/// What an expiry write found once it held the row.
enum ExpiryResult {
  /// It ended the session at its deadline and recorded the event.
  ended,

  /// The session had already ended, by whatever ended it first.
  alreadyEnded,

  /// A touch had refreshed the session; it is live.
  live,
}

/// Ends session [sessionId] as expired at its deadline when the deadline
/// has passed by this statement's clock, and records one event; waits for
/// the row lock first.
Future<ExpiryResult> expireSession(
  SqlTx tx,
  int sessionId, {
  SessionProbe? probe,
}) async {
  final locked = await tx.query(
    'SELECT "endedAt" IS NOT NULL FROM person_session WHERE id = @id '
    'FOR UPDATE',
    {'id': sessionId},
  );
  if (locked.isEmpty || locked.single[0]! as bool) {
    return ExpiryResult.alreadyEnded;
  }
  await probe?.call(SessionStep.expiryLocked);
  final ended = await tx.query(
    '''
    WITH $clockSampleSql,
    ended AS (
      UPDATE person_session s
      SET "endedAt" = $sessionDeadlineSql, "endReason" = 'expired'
      FROM t
      WHERE s.id = @id AND s."endedAt" IS NULL
        AND $sessionDeadlineSql <= t.now
      RETURNING s.id, s."personId", s."endedAt")
    INSERT INTO access_event ("occurredAt", kind, "actorRef",
      "subjectPersonId", "subjectSessionId", "eventCount", detail)
    SELECT "endedAt", '$sessionEndedEventKind', '$serverActor', "personId",
      id, 1, 'expired'
    FROM ended
    RETURNING 1
    ''',
    {'id': sessionId},
  );
  return ended.isEmpty ? ExpiryResult.live : ExpiryResult.ended;
}

/// Records one use of session [sessionId], skipping a locked row: true
/// when the row was free. The use is stored only while the session is
/// live, both deadlines are ahead and the last use is at least
/// [sessionTouchInterval] old, all by this statement's clock, so a use
/// never moves the last use back or revives a session.
Future<bool> touchSession(
  SqlTx tx,
  int sessionId, {
  SessionProbe? probe,
}) async {
  final locked = await tx.query(
    'SELECT id FROM person_session WHERE id = @id FOR UPDATE SKIP LOCKED',
    {'id': sessionId},
  );
  if (locked.isEmpty) return false;
  await probe?.call(SessionStep.touchLocked);
  await tx.query(
    '''
    WITH $clockSampleSql
    UPDATE person_session s SET "lastUsedAt" = t.now
    FROM t
    WHERE s.id = @id AND s."endedAt" IS NULL
      AND $sessionDeadlineSql > t.now
      AND s."lastUsedAt" <= t.now - make_interval(secs => @touch)
    ''',
    {'id': sessionId, 'touch': sessionTouchInterval.inSeconds},
  );
  return true;
}

/// Records one use of each of [sessionIds], as a stream batch's touch
/// does: one statement locks the rows in id order, skipping locked ones,
/// then one statement samples the clock once and updates only the rows it
/// locked, under the rules of [touchSession] (D11, D15). Returns how many
/// uses it recorded.
Future<int> touchSessions(
  SqlTx tx,
  List<int> sessionIds, {
  SessionProbe? probe,
}) async {
  final locked = await tx.query(
    'SELECT id FROM person_session WHERE id = ANY(@ids) '
    'ORDER BY id FOR UPDATE SKIP LOCKED',
    {'ids': sessionIds},
  );
  if (locked.isEmpty) return 0;
  await probe?.call(SessionStep.touchLocked);
  final touched = await tx.query(
    '''
    WITH $clockSampleSql
    UPDATE person_session s SET "lastUsedAt" = t.now
    FROM t
    WHERE s.id = ANY(@ids) AND s."endedAt" IS NULL
      AND $sessionDeadlineSql > t.now
      AND s."lastUsedAt" <= t.now - make_interval(secs => @touch)
    RETURNING s.id
    ''',
    {
      'ids': [for (final row in locked) row[0]! as int],
      'touch': sessionTouchInterval.inSeconds,
    },
  );
  return touched.length;
}

/// Ends the live sessions of [personId] (only [sessionId] when given, and
/// never [exceptSessionId]) with [reason], one event each naming [actor],
/// at one clock sample; returns the ended session ids in id order.
/// Sessions that ended first keep their own ending.
Future<List<int>> endSessions(
  SqlTx tx, {
  required int personId,
  required String reason,
  required String actor,
  int? sessionId,
  int? exceptSessionId,
}) async {
  await tx.query(
    '''
    SELECT id FROM person_session
    WHERE "personId" = @person AND "endedAt" IS NULL
      AND (@session::bigint IS NULL OR id = @session)
      AND (@except::bigint IS NULL OR id <> @except)
    ORDER BY id FOR UPDATE
    ''',
    {'person': personId, 'session': sessionId, 'except': exceptSessionId},
  );
  final ended = await tx.query(
    '''
    WITH $clockSampleSql,
    ended AS (
      UPDATE person_session s SET "endedAt" = t.now, "endReason" = @reason
      FROM t
      WHERE s."personId" = @person AND s."endedAt" IS NULL
        AND (@session::bigint IS NULL OR s.id = @session)
        AND (@except::bigint IS NULL OR s.id <> @except)
      RETURNING s.id, s."endedAt"),
    events AS (
      INSERT INTO access_event ("occurredAt", kind, "actorRef",
        "subjectPersonId", "subjectSessionId", "eventCount", detail)
      SELECT "endedAt", '$sessionEndedEventKind', @actor, @person, id, 1,
        @reason
      FROM ended)
    SELECT id FROM ended ORDER BY id
    ''',
    {
      'person': personId,
      'session': sessionId,
      'except': exceptSessionId,
      'reason': reason,
      'actor': actor,
    },
  );
  return [for (final row in ended) row[0]! as int];
}
