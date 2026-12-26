import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';

import 'people.dart';

/// What a person may do with one incident.
enum TeamRight {
  /// See that the incident exists.
  read,

  /// Change the incident and use its private notes.
  act,
}

/// The one place that decides what people may read and do in teams.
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

  /// An SQL condition that is true when [person] may read the stored notices
  /// that Correlia itself writes. They belong to no alert, incident or team.
  String readsNotices({required String person}) => "$person.role='admin'";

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

/// The person behind one protected read and the rules that apply to them.
final class TeamReader {
  /// A read by the person signed in as [authUserId].
  const TeamReader(this.authUserId, this.access);

  /// The read that [session] asks for.
  TeamReader.of(Session session, this.access)
    : authUserId = session.authenticated?.authUserId;

  /// Who is signed in, or null when nobody is.
  final UuidValue? authUserId;

  /// The rules of the server that got the call.
  final TeamAccess access;

  /// Finds the person in the database view that [query] reads from.
  ///
  /// The view decides, not the admission before it. Throws
  /// [People.notSignedIn] when the person is no longer active there.
  Future<ReadScope> open(
    Future<List<DatabaseResultRow>> Function(String, Map<String, Object?>)
    query,
  ) async {
    final rows = await query(
      'SELECT id::text,role FROM person '
      'WHERE "authUserId"=@caller::uuid AND active',
      {'caller': authUserId?.uuid},
    );
    if (rows.isEmpty) throw People.notSignedIn;
    return ReadScope._(
      access,
      rows.single[0] as String,
      rows.single[1] as String,
    );
  }
}

/// What one person may read in one database view.
///
/// Every condition names the person as `c`. A statement that uses one joins
/// [caller] and binds [parameters]. Apply it before ranking, counting or
/// limiting: a later filter would let hidden rows change those.
final class ReadScope {
  ReadScope._(this._access, String id, String role)
    : parameters = {'callerId': id, 'callerRole': role};

  final TeamAccess _access;

  /// The values of [caller].
  final Map<String, Object?> parameters;

  /// The person as the one-row table `c`.
  static const caller =
      '(SELECT @callerId::uuid AS id,@callerRole::text AS role) c';

  /// True when the person may read [incident], a row with a `team_id`.
  String reads(String incident) =>
      _access.allows(.read, person: 'c', incident: incident);

  /// True when the person may read Correlia's own notices.
  String get readsNotices => _access.readsNotices(person: 'c');

  /// Whether the person reads each alert through a team incident, as a query
  /// of `alert_id` and `readable` over [placements].
  ///
  /// Only incidents that crossed their threshold and have a team count,
  /// whether or not the alert is still in them. An alert without one has no
  /// row, and then its own team key decides: see [readsAlert].
  String teamIncidents(String placements) =>
      '''
SELECT ia.alert_id,bool_or(${reads('i')}) AS readable
FROM $placements JOIN incidents i ON i.id=ia.incident_id CROSS JOIN $caller
WHERE i.crossed_version IS NOT NULL AND i.team_id IS NOT NULL
GROUP BY ia.alert_id''';

  /// The registered team of [key] as the table `k`. A key that no team has
  /// gives no row, which leaves the alert without a team.
  static String registered(String key) =>
      'LEFT JOIN (SELECT key AS team_id FROM team) k ON k.team_id=$key';

  /// True when the person may read an alert with [teamIncidents] as `t` and
  /// [registered] joined.
  ///
  /// A refusal by its incidents is final. It never falls through to the key.
  String get readsAlert => 'coalesce(t.readable,${reads('k')})';
}
