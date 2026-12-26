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
