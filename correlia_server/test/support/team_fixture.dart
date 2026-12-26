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
