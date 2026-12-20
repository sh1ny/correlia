import 'package:serverpod/serverpod.dart';

import '../access/access_check.dart';
import '../access/access_grant.dart';
import '../access/guarded_endpoints.dart';
import '../access/session_answers.dart';
import '../access/session_manager.dart';
import '../access/session_secret.dart';
import '../access/session_store.dart' show sessionDeadlineSql;
import '../access/sign_in_runtime.dart';
import '../generated/protocol.dart';

/// The signed-in person's own sessions.
class SessionsEndpoint extends Endpoint {
  // No stored session log for account calls (D27).
  @override
  bool get logSessions => false;

  PersonCaller _caller(Session session) => switch (AccessGrant.of(session)) {
    AccessGrant(caller: final PersonCaller caller) => caller,
    _ => throw AccessRefused(reason: AccessRefusedReason.signedOut),
  };

  /// The caller's live sessions, newest first.
  Future<List<SessionSummary>> listMine(Session session) async {
    final caller = _caller(session);
    final rows = await accountRead(
      session,
      '''
      SELECT s.id, s.handle, s.browser, s."createdAt", s."lastUsedAt"
      FROM person_session s
      WHERE s."personId" = @person AND s."endedAt" IS NULL
        -- Past a deadline is not live, recorded or not.
        AND $sessionDeadlineSql > (correlia_now() AT TIME ZONE 'UTC')
      ORDER BY s."createdAt" DESC, s.id DESC
      ''',
      {'person': caller.personId},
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

  /// Ends the caller's session named [handle]; when that is the caller's
  /// current session, it ends as a sign-out does and the reply clears the
  /// cookie.
  Future<SessionEnded> end(Session session, String handle) async {
    final caller = _caller(session);
    final bytes = parseSessionHandle(handle);
    if (bytes == null) throw AccessInputException(code: 'invalid_input');
    final manager = SignInRuntime.sessionsOf(session.serverpod);
    if (manager == null) throw answerUnavailable(session);
    final result = await manager.endOne(
      personId: caller.personId,
      callerSessionId: caller.sessionId,
      handle: bytes,
    );
    final current = switch (settleSessionChange(session, result)) {
      SessionsEnded(:final current) => current,
      _ => false,
    };
    if (current) {
      if (session.serverpod.config.authCookie case final cookie?) {
        session.setResponseCookie(cookie.buildClearCookieHeader());
      }
    }
    return SessionEnded(current: current);
  }

  /// Ends every other session of the caller.
  Future<void> endAllOthers(Session session) async {
    final caller = _caller(session);
    final manager = SignInRuntime.sessionsOf(session.serverpod);
    if (manager == null) throw answerUnavailable(session);
    settleSessionChange(
      session,
      await manager.endAllOthers(
        personId: caller.personId,
        callerSessionId: caller.sessionId,
      ),
    );
  }
}
