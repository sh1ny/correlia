import 'package:serverpod/serverpod.dart';

import '../access/access_check.dart';
import '../access/access_grant.dart';
import '../access/access_rules.dart';
import '../access/guarded_endpoints.dart';
import '../access/people_list.dart';
import '../access/session_answers.dart';
import '../access/session_manager.dart';
import '../access/sign_in_address.dart';
import '../access/sign_in_runtime.dart';

import '../generated/protocol.dart';

/// Administrators manage the people who may sign in.
class PeopleEndpoint extends Endpoint {
  // No stored session log for account calls (D27).
  @override
  bool get logSessions => false;

  /// A page of at most [limit] people (1 to 100), after [cursor], in
  /// address order, or with [namePrefix] in name order; [addressPrefix]
  /// or [namePrefix], not both, keeps the people whose address or name
  /// starts with it, ignoring case.
  Future<PersonPage> list(
    Session session,
    int limit, {
    String? cursor,
    String? addressPrefix,
    String? namePrefix,
  }) async {
    final query = PeopleQuery.parse(
      limit,
      cursor: cursor,
      addressPrefix: addressPrefix,
      namePrefix: namePrefix,
    );
    if (query == null) throw AccessInputException(code: 'invalid_input');
    final page = await readPeoplePage(
      query,
      (sql, parameters) => accountRead(session, sql, parameters),
    );
    return PersonPage(
      people: [for (final person in page.people) _summary(person)],
      next: page.next,
    );
  }

  /// Invites [address] as [role], with [displayName] if given.
  Future<PersonSummary> invite(
    Session session,
    String address,
    String role, {
    String? displayName,
  }) async {
    final invitation = parseInvitation(address, role, displayName);
    if (invitation == null) throw AccessInputException(code: 'invalid_input');
    final caller = _caller(session);
    final result = settleSessionChange(
      session,
      await _manager(session).invite(
        adminId: caller.personId,
        adminSessionId: caller.sessionId,
        address: invitation.address,
        role: invitation.role,
        displayName: invitation.displayName,
      ),
    );
    final personId = switch (result) {
      PersonInvited(:final personId) => personId,
      _ => throw answerUnavailable(session),
    };
    final rows = await accountRead(
      session,
      '''
      SELECT id, email, "displayName", role, state, "invitedAt", "lastSignInAt"
      FROM person WHERE id = @id
      ''',
      {'id': personId},
    );
    return _summary(_listed(rows.single));
  }

  /// Gives person [personId] the role [role].
  Future<void> changeRole(Session session, int personId, String role) async {
    final parsedRole = PersonRole.parse(role);
    if (parsedRole == null) throw AccessInputException(code: 'invalid_input');
    final caller = _caller(session);
    settleSessionChange(
      session,
      await _manager(session).changeRole(
        adminId: caller.personId,
        adminSessionId: caller.sessionId,
        targetId: personId,
        role: parsedRole,
      ),
    );
  }

  /// Removes person [personId] and ends their sessions.
  Future<void> remove(Session session, int personId) async {
    final caller = _caller(session);
    settleSessionChange(
      session,
      await _manager(session).remove(
        adminId: caller.personId,
        adminSessionId: caller.sessionId,
        targetId: personId,
      ),
    );
  }

  /// Ends every session of person [personId] and voids their pending
  /// code; refused with `own_account` for the caller's own id.
  Future<void> endSessions(Session session, int personId) async {
    final caller = _caller(session);
    settleSessionChange(
      session,
      await _manager(session).endPersonSessions(
        adminId: caller.personId,
        adminSessionId: caller.sessionId,
        targetId: personId,
      ),
    );
  }

  PersonCaller _caller(Session session) => switch (AccessGrant.of(session)) {
    AccessGrant(caller: final PersonCaller caller) => caller,
    _ => throw answerUnavailable(session),
  };

  SessionManager _manager(Session session) =>
      SignInRuntime.sessionsOf(session.serverpod) ??
      (throw answerUnavailable(session));
}

ListedPerson _listed(List<Object?> row) => (
  personId: row[0]! as int,
  email: row[1]! as String,
  displayName: row[2] as String?,
  role: row[3]! as String,
  state: row[4]! as String,
  invitedAt: row[5]! as DateTime,
  lastSignInAt: row[6] as DateTime?,
);

PersonSummary _summary(ListedPerson person) => PersonSummary(
  personId: person.personId,
  email: person.email,
  displayName: person.displayName,
  role: person.role,
  state: person.state,
  invitedAt: person.invitedAt,
  lastSignInAt: person.lastSignInAt,
);
