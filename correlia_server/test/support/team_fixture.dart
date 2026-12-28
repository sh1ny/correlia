import 'package:correlia_server/src/feed/feed_reader.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/people/team_access.dart';
import 'package:serverpod/serverpod.dart';

/// Adds an active person with [role] who has no team and cannot sign in.
Future<PersonRow> addReader(
  Session session, {
  PersonRole role = PersonRole.viewer,
}) {
  final id = const Uuid().v4obj();
  return PersonRow.db.insertRow(
    session,
    PersonRow(
      authUserId: id,
      email: '$id@example.test',
      role: role,
      active: true,
    ),
  );
}

/// The caller of a direct read by [person].
TeamReader teamReader(
  PersonRow person, [
  TeamAccess access = const TeamAccess(),
]) => TeamReader(person.authUserId, access);

/// Refuses everything to everyone, installation admins included.
final class NoAccess extends TeamAccess {
  /// The refusing rules.
  const NoAccess();

  @override
  String allows(
    TeamRight right, {
    required String person,
    required String incident,
  }) => 'false';

  @override
  String readsNotices({required String person}) => 'false';
}

/// SQL that gives [person] only [role] in [team], or no role when it is null.
///
/// Creates the team. Only tests can do that in this release.
String teamGrant(Object person, String team, String? role) => role == null
    ? "DELETE FROM team_member WHERE person_id='$person' AND team_id='$team'"
    : '''
WITH added AS (INSERT INTO team VALUES ('$team','$team') ON CONFLICT DO NOTHING)
INSERT INTO team_member VALUES ('$person','$team','$role')
ON CONFLICT (person_id,team_id) DO UPDATE SET role=excluded.role''';

/// SQL that assigns [incident] to [team], which it creates.
String teamIncident(int incident, String team) =>
    '''
WITH added AS (INSERT INTO team VALUES ('$team','$team') ON CONFLICT DO NOTHING)
UPDATE incidents SET team_id='$team' WHERE id=$incident''';

/// Replaces every team and person with [teams], one [role] member of each, an
/// installation admin and an outsider without a team.
Future<Map<String, PersonRow>> teamPeople(
  Session session,
  List<String> teams, {
  String role = 'viewer',
}) async {
  await session.db.unsafeSimpleExecute('TRUNCATE team,person CASCADE');
  final people = {
    'outsider': await addReader(session),
    'admin': await addReader(session, role: PersonRole.admin),
  };
  for (final team in teams) {
    final person = people[team] = await addReader(session);
    await session.db.unsafeExecute(teamGrant(person.id!, team, role));
  }
  return people;
}

/// The names of the [people] who see each firing alert, by its summary.
Future<Map<String, Set<String>>> alertReaders(
  Session session,
  Map<String, PersonRow> people,
) async {
  final seen = <String, Set<String>>{};
  for (final MapEntry(key: name, value: person) in people.entries) {
    final page = await FeedReader(session).snapshot(teamReader(person));
    for (final alert in page.alerts) {
      (seen[alert.summary] ??= {}).add(name);
    }
  }
  return seen;
}
