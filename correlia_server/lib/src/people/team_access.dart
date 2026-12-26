import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';

/// What a person may do with one incident.
enum TeamRight {
  /// See that the incident exists.
  read,

  /// Change the incident and use its private notes.
  act,
}

/// The one place that decides what people may do with incidents.
///
/// A role in the incident's team decides, or the installation role when the
/// incident has no team. Installation admins may do everything.
class TeamAccess {
  /// The rules that apply in production.
  const TeamAccess();

  /// An SQL condition that is true when [person] has [right] on [incident].
  ///
  /// Both name a row of their table in the surrounding statement.
  String allows(
    TeamRight right, {
    required String person,
    required String incident,
  }) {
    String member(String condition) =>
        'EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=$person.id '
        'AND m.team_id=$incident.team_id$condition)';
    return switch (right) {
      .read =>
        "($person.role='admin' OR $incident.team_id IS NULL OR ${member('')})",
      .act =>
        "($person.role='admin' OR CASE WHEN $incident.team_id IS NULL "
            "THEN $person.role='incidentOperator' "
            "ELSE ${member(" AND m.role='operator'")} END)",
    };
  }

  /// The start of an SQL statement: `decision` holds one row for the active
  /// caller, or none when there is no such person.
  ///
  /// `actor` is the person's name in records. `refusal` is null only when they
  /// may act on every incident named in [parameters]. Otherwise it is the code
  /// of the first rule that refuses them. One statement checks all incidents,
  /// so a change of roles cannot fall between two of them.
  String get decision =>
      '''
WITH caller AS MATERIALIZED (
  SELECT p.id,p.role,p.role IN ('admin','incidentOperator') OR EXISTS (
    SELECT 1 FROM team_member m WHERE m.person_id=p.id AND m.role='operator'
  ) AS operates
  FROM person p WHERE p."authUserId"=@caller::uuid AND p.active
), decision AS MATERIALIZED (
  SELECT 'person:'||c.id AS actor,CASE
    WHEN NOT c.operates THEN 'operator_access_denied'
    WHEN num_nonnulls(@first::bigint,@second::bigint)=0 THEN 'invalid_input'
    WHEN named.readable<num_nonnulls(@first::bigint,@second::bigint)
      THEN 'not_found'
    WHEN NOT named.act THEN 'operator_access_denied'
  END AS refusal
  FROM caller c CROSS JOIN LATERAL (
    SELECT count(*) AS readable,
      bool_and(${allows(.act, person: 'c', incident: 'i')}) AS act
    FROM incidents i
    WHERE c.operates AND i.id IN (@first::bigint,@second::bigint)
      AND ${allows(.read, person: 'c', incident: 'i')}
  ) named
)''';

  /// The values [decision] needs for the caller of [session].
  ///
  /// [incidents] holds the one or two different incidents the call names, or
  /// none when the input was malformed.
  static Map<String, Object?> parameters(
    Session session,
    List<int> incidents,
  ) => {
    'caller': session.authenticated?.authUserId.uuid,
    'first': incidents.elementAtOrNull(0),
    'second': incidents.elementAtOrNull(1),
  };
}
