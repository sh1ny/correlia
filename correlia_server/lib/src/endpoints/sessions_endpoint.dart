import 'package:serverpod/serverpod.dart';

import '../access/access_check.dart';
import '../access/access_grant.dart';
import '../access/session_secret.dart';
import '../access/session_watch.dart';
import '../generated/protocol.dart';

/// The signed-in person's own sessions.
class SessionsEndpoint extends Endpoint {
  PersonCaller _caller(Session session) => switch (AccessGrant.of(session)) {
    AccessGrant(caller: final PersonCaller caller) => caller,
    _ => throw AccessRefused(reason: AccessRefusedReason.signedOut),
  };

  /// The caller's live sessions, newest first.
  Future<List<SessionSummary>> listMine(Session session) async {
    final caller = _caller(session);
    final rows = await session.db.unsafeQuery(
      '''
      SELECT id, handle, browser, "createdAt", "lastUsedAt"
      FROM person_session
      WHERE "personId" = @person AND "endedAt" IS NULL
      ORDER BY "createdAt" DESC, id DESC
      ''',
      parameters: QueryParameters.named({'person': caller.personId}),
    );
    return [
      for (final row in rows)
        SessionSummary(
          handle: base64UrlNoPad(row[1]! as List<int>),
          browser: row[2]! as String,
          createdAt: row[3]! as DateTime,
          lastUsedAt: row[4]! as DateTime,
          current: row[0] == caller.sessionId,
        ),
    ];
  }

  /// Ends the caller's session named [handle].
  Future<void> end(Session session, String handle) async {
    final caller = _caller(session);
    final bytes = parseSessionHandle(handle);
    if (bytes == null) throw AccessInputException(code: 'invalid_input');
    await session.db.unsafeExecute(
      '''
      UPDATE person_session
      SET "endedAt" = correlia_now(), "endReason" = 'ended'
      WHERE "personId" = @person AND handle = @handle AND "endedAt" IS NULL
      ''',
      parameters: QueryParameters.named({
        'person': caller.personId,
        'handle': bytes,
      }),
    );
    SessionWatch.of(session.serverpod)?.recheck();
  }

  /// Ends every other session of the caller.
  Future<void> endAllOthers(Session session) async {
    final caller = _caller(session);
    await session.db.unsafeExecute(
      '''
      UPDATE person_session
      SET "endedAt" = correlia_now(), "endReason" = 'ended'
      WHERE "personId" = @person AND id <> @current AND "endedAt" IS NULL
      ''',
      parameters: QueryParameters.named({
        'person': caller.personId,
        'current': caller.sessionId,
      }),
    );
    SessionWatch.of(session.serverpod)?.recheck();
  }
}
