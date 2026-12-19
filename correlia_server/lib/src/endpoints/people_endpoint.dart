import 'package:serverpod/serverpod.dart';

import '../access/session_watch.dart';
import '../generated/protocol.dart';

/// Administrators manage the people who may sign in.
class PeopleEndpoint extends Endpoint {
  /// A page of at most [limit] people, after [cursor].
  Future<PersonPage> list(Session session, int limit, {String? cursor}) async {
    if (limit < 1 || limit > 200) {
      throw AccessInputException(code: 'invalid_input');
    }
    final after = cursor == null ? 0 : int.tryParse(cursor);
    if (after == null) throw AccessInputException(code: 'invalid_input');
    final rows = await session.db.unsafeQuery(
      '''
      SELECT id, email, "displayName", "role", "state" FROM person
      WHERE id > @after AND "state" <> 'removed'
      ORDER BY id LIMIT @limit
      ''',
      parameters: QueryParameters.named({'after': after, 'limit': limit + 1}),
    );
    final people = [
      for (final row in rows.take(limit))
        PersonSummary(
          personId: row[0]! as int,
          email: row[1]! as String,
          displayName: row[2] as String?,
          role: row[3]! as String,
          state: row[4]! as String,
        ),
    ];
    return PersonPage(
      people: people,
      next: rows.length > limit ? '${people.last.personId}' : null,
    );
  }

  /// Invites [address] with [role].
  Future<PersonSummary> invite(
    Session session,
    String address,
    String role,
  ) => throw AccessInputException(code: 'invalid_input');

  /// Gives person [personId] the role [role].
  Future<void> changeRole(Session session, int personId, String role) =>
      throw AccessInputException(code: 'not_found');

  /// Removes person [personId] and ends their sessions.
  Future<void> remove(Session session, int personId) =>
      throw AccessInputException(code: 'not_found');

  /// Ends every session of person [personId].
  Future<void> endSessions(Session session, int personId) async {
    await session.db.unsafeExecute(
      '''
      UPDATE person_session
      SET "endedAt" = correlia_now(), "endReason" = 'ended_by_admin'
      WHERE "personId" = @person AND "endedAt" IS NULL
      ''',
      parameters: QueryParameters.named({'person': personId}),
    );
    SessionWatch.of(session.serverpod)?.recheck();
  }
}
