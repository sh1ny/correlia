import '../feed/source_names.dart';
import '../generated/protocol.dart';
import '../people/team_access.dart';
import 'incident_console_reader.dart';
import 'incident_read_budget.dart';

const _firstSize = 50;
const _pageSize = 200;
const _excludeLimit = 10000;
const _relationLimit = 16384;

typedef _Row = Map<String, Object?>;
typedef _Anchor = ({bool departed, int rank, int seconds, int nanos, int id});

Never _bad() => throw IncidentConsoleException(code: 'invalid_member_request');

int _integer(String value) {
  if (value.length > 20 || value.isEmpty) _bad();
  final number = int.tryParse(value);
  if (number == null || '$number' != value) _bad();
  return number;
}

/// Parses a positive canonical PostgreSQL ID without truncation.
int incidentMemberId(String value) {
  final number = _integer(value);
  if (number <= 0) _bad();
  return number;
}

List<int> _distinctIds(List<String>? values, int limit) {
  if (values == null || values.isEmpty) return const [];
  if (values.length > limit) _bad();
  final ids = <int>{};
  for (final value in values) {
    if (!ids.add(incidentMemberId(value))) _bad();
  }
  return ids.toList();
}

/// Parses a capped set of member IDs for targeted refresh.
List<int> incidentRefreshIds(List<String> values) =>
    _distinctIds(values, _pageSize);

final class _MemberCursor {
  const _MemberCursor(
    this.incident,
    this.lower,
    this.upper,
    this.reorder,
    this.anchor,
  );

  final int incident;
  final int? lower;
  final int upper;
  final int reorder;
  final _Anchor anchor;

  factory _MemberCursor.parse(String value) {
    if (value.length > 256) _bad();
    final parts = value.split('.');
    if (parts case [
      'm1',
      final id,
      final after,
      final through,
      final reorder,
      final departed,
      final rank,
      final seconds,
      final nanos,
      final alert,
    ]) {
      final lower = after == '-' ? null : incidentMemberId(after);
      final upper = incidentMemberId(through);
      final revision = _integer(reorder);
      final severity = _integer(rank);
      final ns = _integer(nanos);
      if ((lower != null && lower > upper) ||
          revision < 0 ||
          severity < 0 ||
          severity > 4 ||
          ns < 0 ||
          ns >= 1000000000 ||
          (departed != '0' && departed != '1')) {
        _bad();
      }
      return _MemberCursor(incidentMemberId(id), lower, upper, revision, (
        departed: departed == '1',
        rank: severity,
        seconds: _integer(seconds),
        nanos: ns,
        id: incidentMemberId(alert),
      ));
    }
    _bad();
  }

  String encode() =>
      'm1.$incident.${lower ?? '-'}.$upper.$reorder.${anchor.departed ? 1 : 0}.${anchor.rank}.${anchor.seconds}.${anchor.nanos}.${anchor.id}';
}

/// A validated, mutually exclusive first page, continuation or rebase.
final class IncidentMemberRequest {
  IncidentMemberRequest._(
    this.id,
    this._cursor,
    this._lower,
    this._upper,
    this._exclude,
    this._size,
  );

  /// Rejects inconsistent intervals, page sizes and exclusions before lookup.
  factory IncidentMemberRequest.parse(
    String incidentId, {
    String? cursor,
    String? afterPlacement,
    String? throughPlacement,
    List<String>? excludedIds,
    int? limit,
  }) {
    final id = incidentMemberId(incidentId);
    if (cursor != null) {
      if (afterPlacement != null ||
          throughPlacement != null ||
          excludedIds != null ||
          (limit != null && limit != _pageSize)) {
        _bad();
      }
      final parsed = _MemberCursor.parse(cursor);
      if (parsed.incident != id) _bad();
      return IncidentMemberRequest._(
        id,
        parsed,
        parsed.lower,
        parsed.upper,
        const [],
        _pageSize,
      );
    }
    final lower = afterPlacement == null
        ? null
        : incidentMemberId(afterPlacement);
    final upper = throughPlacement == null
        ? null
        : incidentMemberId(throughPlacement);
    if (excludedIds != null && upper == null ||
        lower != null && upper != null && lower > upper) {
      _bad();
    }
    final size = lower == null && upper == null ? _firstSize : _pageSize;
    if (limit != null && limit != size) _bad();
    return IncidentMemberRequest._(
      id,
      null,
      lower,
      upper,
      _distinctIds(excludedIds, _excludeLimit),
      size,
    );
  }

  /// The crossed incident to read.
  final int id;
  final _MemberCursor? _cursor;
  final int? _lower;
  final int? _upper;
  final List<int> _exclude;
  final int _size;
}

const _rank =
    "CASE m.severity WHEN 'critical' THEN 0 WHEN 'error' THEN 1 WHEN 'warning' THEN 2 WHEN 'unknown' THEN 3 ELSE 4 END";
const _cohort =
    '''((@lower::bigint IS NULL AND m.first_placement_version IS NULL) OR
  (m.first_placement_version > coalesce(@lower::bigint,0) AND m.first_placement_version<=@upper::bigint))''';
const _order =
    'NOT m.active,$_rank,m.first_joined_seconds,m.first_joined_nanos,m.alert_id';

_Anchor _key(_Row row) => (
  departed: row['active'] != true,
  rank: row['display_rank'] as int,
  seconds: row['first_joined_seconds'] as int,
  nanos: row['first_joined_nanos'] as int,
  id: row['alert_id'] as int,
);

/// Pages member identities before fetching details or related incident numbers.
final class IncidentMemberReader {
  /// Uses the same admitted view for membership, alert details and links.
  IncidentMemberReader(this._sql, TeamReader reader)
    : _incidents = IncidentConsoleReader(_sql, reader);

  final IncidentReadSql _sql;
  final IncidentConsoleReader _incidents;

  /// Finds the parent before anything else reads stored state. A hidden one
  /// answers like a missing one.
  Future<(int, int, int)> _incident(int id) async {
    final scope = await _incidents.scope;
    final rows = await _sql.query(
      '''
      SELECT version,coalesce(member_reorder_version,0),active_members
      FROM incidents i CROSS JOIN ${ReadScope.caller}
      WHERE tenant='default' AND i.id=@id AND crossed_version IS NOT NULL
        AND ${scope.reads('i')}
    ''',
      {'id': id, ...scope.parameters},
    );
    if (rows.isEmpty) throw IncidentConsoleException(code: 'not_found');
    return (
      rows.single[0] as int,
      rows.single[1] as int,
      rows.single[2] as int,
    );
  }

  /// Returns a page through one fixed placement interval or rejects stale order.
  Future<ConsoleIncidentMembers> page(IncidentMemberRequest request) async {
    final (version, reorder, firing) = await _incident(request.id);
    final cursor = request._cursor;
    final lower = request._lower;
    final upper = request._upper ?? version;
    if (upper > version || (lower != null && lower > upper)) _bad();
    final keys = {'id': request.id, 'lower': lower, 'upper': upper};
    final anchor = cursor?.anchor;
    if (cursor != null && anchor != null) {
      if (cursor.reorder > reorder) _bad();
      if (cursor.reorder < reorder) {
        final changed = await _sql.query(
          '''
          SELECT EXISTS (SELECT 1 FROM incident_alerts m
            WHERE m.incident_id=@id AND m.last_reorder_version>@reorder AND $_cohort)
        ''',
          {...keys, 'reorder': cursor.reorder},
        );
        if (changed.single[0] == true) {
          throw IncidentConsoleException(code: 'stale_member_page');
        }
      }
      final boundary = await _sql.query(
        '''
        SELECT m.active,$_rank AS display_rank,m.first_joined_seconds,m.first_joined_nanos,m.alert_id
        FROM incident_alerts m WHERE m.incident_id=@id AND m.alert_id=@alert AND $_cohort
      ''',
        {...keys, 'alert': anchor.id},
      );
      if (boundary.isEmpty || _key(boundary.single.toColumnMap()) != anchor) {
        _bad();
      }
    }
    final counts = (await _sql.query('''
      SELECT count(*),count(*) FILTER(WHERE $_cohort) FROM incident_alerts m WHERE m.incident_id=@id
    ''', keys)).single;
    final scope = await _incidents.scope;
    final result = await _sql.query(
      '''
      WITH $sourceNames, page AS MATERIALIZED (
        SELECT m.*,$_rank AS display_rank FROM incident_alerts m
        WHERE m.incident_id=@id AND $_cohort AND NOT (m.alert_id=ANY(@exclude::bigint[]))
          AND (@anchor::bigint IS NULL OR ($_order)>(@departed::boolean,@rank::int,@sec::bigint,@nanos::int,@anchor::bigint))
        ORDER BY $_order LIMIT @limit
      )
      ${_details(scope)} ORDER BY NOT m.active,m.display_rank,m.first_joined_seconds,m.first_joined_nanos,m.alert_id
    ''',
      {
        ...keys,
        ...scope.parameters,
        'exclude': request._exclude,
        'limit': request._size + 1,
        'anchor': anchor?.id,
        'departed': anchor?.departed,
        'rank': anchor?.rank,
        'sec': anchor?.seconds,
        'nanos': anchor?.nanos,
      },
    );
    final members = result
        .take(request._size)
        .map((r) => r.toColumnMap())
        .toList();
    final related = cursor == null && lower == null
        ? await _incidents.related(request.id)
        : null;
    return ConsoleIncidentMembers(
      rows: await _project(request.id, members, related),
      throughPlacement: '$upper',
      nextCursor: result.length > request._size
          ? _MemberCursor(
              request.id,
              lower,
              upper,
              reorder,
              _key(members.last),
            ).encode()
          : null,
      total: counts[0] as int,
      firing: firing,
      cohortTotal: counts[1] as int,
      related: related?.links,
      linkedElsewhere: related?.elsewhere,
    );
  }

  /// Returns the current facts for loaded member IDs and any requested links.
  Future<ConsoleIncidentMemberRefresh> refresh(
    int id,
    List<int> alertIds, {
    required bool includeRelated,
  }) async {
    await _incident(id);
    final scope = await _incidents.scope;
    final rows = alertIds.isEmpty
        ? const <_Row>[]
        : (await _sql.query(
            '''
      WITH $sourceNames, page AS MATERIALIZED (
        SELECT m.*,$_rank AS display_rank FROM incident_alerts m
        WHERE m.incident_id=@id AND m.alert_id=ANY(@alerts::bigint[])
      ) ${_details(scope)} ORDER BY m.alert_id
    ''',
            {'id': id, 'alerts': alertIds, ...scope.parameters},
          )).map((r) => r.toColumnMap()).toList();
    final related = includeRelated ? await _incidents.related(id) : null;
    return ConsoleIncidentMemberRefresh(
      rows: await _project(id, rows, related),
      related: related?.links,
      linkedElsewhere: related?.elsewhere,
    );
  }

  Future<List<ConsoleIncidentMember>> _project(
    int id,
    List<_Row> rows,
    IncidentRelations? related,
  ) async {
    if (rows.isEmpty) return const [];
    final links = related?.links.length ?? 0;
    final scope = await _incidents.scope;
    final peers = await _sql.query(
      '''
      SELECT m.alert_id,i.id FROM incident_alerts m JOIN incidents i ON i.id=m.incident_id
      CROSS JOIN ${ReadScope.caller}
      WHERE ${scope.reads('i')} AND m.active AND m.alert_id=ANY(@ids::bigint[]) AND m.incident_id<>@id
        AND i.tenant='default' AND i.crossed_version IS NOT NULL
      ORDER BY m.alert_id,i.id LIMIT @limit
    ''',
      {
        'id': id,
        'ids': [for (final row in rows) row['alert_id'] as int],
        'limit': _relationLimit - links + 1,
        ...scope.parameters,
      },
    );
    if (peers.length + links > _relationLimit) {
      throw IncidentConsoleException(code: 'console_read_failed');
    }
    final byAlert = <int, List<String>>{};
    for (final row in peers) {
      (byAlert[row[0] as int] ??= []).add('${row[1]}');
    }
    return [
      for (final row in rows)
        projectIncidentMember(row, byAlert[row['alert_id']] ?? const []),
    ];
  }
}

/// The facts of each member. A move to an incident that the person may not read
/// leaves only that the alert is no longer a member.
String _details(ReadScope scope) {
  final moved = scope.reads('d');
  return '''SELECT m.alert_id,m.active,m.severity,m.rejoined,m.display_rank,
  m.first_joined_seconds,m.first_joined_nanos,m.last_joined_seconds,m.last_joined_nanos,
  CASE WHEN $moved THEN m.left_seconds END AS left_seconds,m.left_nanos,
  $moved AND m.left_after_close AS left_after_close,
  CASE WHEN $moved THEN m.departure_kind END AS departure_kind,
  CASE WHEN $moved THEN m.departure_incident_id END AS departure_incident_id,
  a.summary,a."sourceInstance" AS source_instance,names.name AS source_name,a."generatorUrl" AS generator_url
  FROM page m LEFT JOIN alerts a ON a.id=m.alert_id
  LEFT JOIN source_names names ON names.id=a."sourceInstance"
  LEFT JOIN incidents d ON d.id=m.departure_incident_id CROSS JOIN ${ReadScope.caller}''';
}

DateTime? _time(_Row row, String name) => switch (row['${name}_seconds']) {
  final int seconds => DateTime.fromMicrosecondsSinceEpoch(
    seconds * Duration.microsecondsPerSecond +
        (row['${name}_nanos'] as int) ~/ 1000,
    isUtc: true,
  ),
  _ => null,
};

String? _sourceUrl(String? value) {
  if (value == null) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri.toString();
}

/// Projects a membership even when the left join found no alert details.
ConsoleIncidentMember projectIncidentMember(
  Map<String, Object?> row,
  List<String> alsoIn,
) {
  final first = _time(row, 'first_joined')!;
  final last = _time(row, 'last_joined')!;
  final rejoined =
      row['rejoined'] == true ||
      row['first_joined_seconds'] != row['last_joined_seconds'] ||
      row['first_joined_nanos'] != row['last_joined_nanos'];
  return ConsoleIncidentMember(
    alertId: '${row['alert_id']}',
    active: row['active'] as bool,
    severity: row['severity'] as String,
    summary: row['summary'] as String?,
    source: row['source_instance'] as String?,
    sourceName: row['source_name'] as String?,
    sourceUrl: _sourceUrl(row['generator_url'] as String?),
    firstJoined: first,
    lastJoined: last,
    rejoined: rejoined,
    leftAt: _time(row, 'left'),
    departure:
        row['departure_kind'] as String? ??
        (row['left_after_close'] == true ? 'cleared' : null),
    departureIncidentId: switch (row['departure_incident_id']) {
      final int id => '$id',
      _ => null,
    },
    alsoIn: alsoIn,
  );
}
