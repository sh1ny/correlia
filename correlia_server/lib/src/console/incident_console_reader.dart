import 'dart:convert';

import 'package:serverpod/serverpod.dart';

import '../correlation/correlation_document.dart';
import '../feed/activity_page.dart';
import '../feed/feed_cursor.dart';
import '../feed/source_names.dart';
import '../generated/protocol.dart';
import '../people/team_access.dart';
import 'incident_read_budget.dart';
import 'incident_search.dart';
import 'saved_views.dart';

const _tenant = 'default';
const _windowLimit = 500;
const _choiceLimit = 50;

typedef _Row = Map<String, Object?>;

/// The links of an incident that the person may read, and whether it has any
/// that they may not.
typedef IncidentRelations = ({
  List<ConsoleIncidentRelation> links,
  bool elsewhere,
});

// Storage orders unknown below info for correlation, but the console follows
// the existing alert list. Display the stored current and peak values.
const _severityOrder = '''CASE current_severity WHEN 'critical' THEN 0
  WHEN 'error' THEN 1 WHEN 'warning' THEN 2 WHEN 'unknown' THEN 3
  WHEN 'info' THEN 4 ELSE 5 END''';

const _latestVisible = '''SELECT occurred_at FROM activity
  WHERE entity_kind='incident' AND entity_id=i.id AND correlia_console_visible(change_kind)
  ORDER BY entity_version DESC,id DESC LIMIT 1''';

const _joinLatest = 'LEFT JOIN LATERAL ($_latestVisible) v ON true';
const _latestFirst = 'v.occurred_at DESC NULLS LAST';

const _joinOwner =
    "LEFT JOIN person owner ON 'person:'||owner.id::text=i.owner_ref";
const _ownerShown = 'COALESCE(owner.email,i.owner_ref)';

const _joinAlerts = '''JOIN incident_alerts m ON m.incident_id=i.id
  JOIN alerts a ON a.id=m.alert_id''';

/// Folds the case of [text] alike for every database language.
///
/// A language may fold an ASCII letter in its own way, as Turkish does with I.
String _fold(String text) =>
    '''(CASE WHEN $text COLLATE "C" ~ '^[\\u0001-\\u007f]*\$'
    THEN lower($text COLLATE "C") ELSE lower($text) END)''';

/// Reads the bounded incident list and durable changes from one view.
///
/// Incidents that the person may not read count nowhere and are never named.
final class IncidentConsoleReader {
  /// Uses the admitted read's short, read-only transaction.
  IncidentConsoleReader(this._sql, this._reader);

  final IncidentReadSql _sql;
  final TeamReader _reader;

  /// What the person may read in this view, found at the first use.
  late final Future<ReadScope> scope = _reader.open(_sql.query);

  /// The same for the list and its changes.
  late final Future<ListScope> _list = _reader.openList(_sql.query);

  Future<BigInt> _watermark() async => BigInt.parse(
    (await _sql.query(
          'SELECT pg_snapshot_xmin(pg_current_snapshot())::text',
        )).single[0]
        as String,
  );

  /// Returns an exact current window and the handover cursor.
  ///
  /// The window holds only what matches [query], or everything without one.
  Future<ConsoleIncidentSnapshot> snapshot([
    ConsoleIncidentQuery? query,
  ]) async {
    final xmin = await _watermark();
    return (await _view(FeedCursor(xmin, BigInt.zero), const [], query)).$1;
  }

  /// Pages readable activity and includes the exact current window.
  ///
  /// Only the window follows [query]. The activity is the same for every query.
  Future<ConsoleIncidentFeed> feed(
    FeedCursor position,
    int limit, [
    ConsoleIncidentQuery? query,
  ]) async {
    final xmin = await _watermark();
    if (position.txid > xmin ||
        (position.txid == xmin && position.id != BigInt.zero)) {
      throw InvalidCursorException(message: 'Invalid feed cursor');
    }
    final scope = await _list;
    final page = await ActivityPage.read(
      _sql.query,
      position: position,
      watermark: xmin,
      limit: limit,
      columns:
          'a.entity_id,a.entity_version,a.change_kind,a.occurred_at,'
          'p.id AS related',
      from:
          '''
FROM activity a JOIN incidents i ON i.id=a.entity_id
CROSS JOIN ${ReadScope.caller} ${ActivityPage.peer(scope)}
WHERE a.entity_kind='incident' AND i.tenant=@tenant
  AND i.crossed_version IS NOT NULL AND correlia_console_visible(a.change_kind)
  AND ${scope.reads('i')} AND ${ActivityPage.linkIsReadable}''',
      parameters: {'tenant': _tenant, ...scope.parameters},
    );
    final changed = {for (final row in page.rows) row['entity_id'] as int};
    final (window, current) = await _view(page.next, changed, query);
    return ConsoleIncidentFeed(
      window: window,
      entries: [
        for (final row in page.rows)
          ConsoleIncidentChange(
            incidentId: '${row['entity_id']}',
            incidentVersion: '${row['entity_version']}',
            kind: row['change_kind'] as String,
            occurredAt: row['occurred_at'] as DateTime,
            relatedIncidentId: _decimal(row['related']),
          ),
      ],
      updates: [for (final id in changed) current[id]!],
      more: page.more,
      heldBack: page.held,
    );
  }

  /// Finds the first names of [kind] that start with [prefix].
  Future<ConsoleNameResult> choices(
    ConsoleChoiceKind kind,
    String prefix,
  ) async {
    final scope = await _list;
    final rows = await _sql.query(
      '''
      WITH $sourceNames, choice AS (${_names(kind, scope)})
      SELECT id,label FROM choice
      WHERE starts_with(${_fold('label')},${_fold('@prefix::text')})
        OR starts_with(${_fold('term')},${_fold('@prefix::text')})
      ORDER BY term=@prefix::text DESC,
        ${_fold('term')}=${_fold('@prefix::text')} DESC,
        ${_fold('label')} COLLATE "C",id COLLATE "C"
      LIMIT ${_choiceLimit + 1}
    ''',
      {
        if (kind != .team) 'tenant': _tenant,
        'prefix': prefix,
        ...scope.parameters,
      },
    );
    return ConsoleNameResult(
      items: [
        for (final row in rows.take(_choiceLimit))
          ConsoleNameChoice(
            kind: kind,
            id: row[0] as String,
            label: row[1] as String,
          ),
      ],
      more: rows.length > _choiceLimit,
      accessStamp: scope.accessStamp,
    );
  }

  /// Selects `id`, `label` and the exact `term` of each name of [kind] that
  /// the person may read, or only of the parameter [one]. Needs [sourceNames].
  static String _names(ConsoleChoiceKind kind, ListScope scope, [String? one]) {
    String used(String column, {String? only, String join = ''}) =>
        '''
      SELECT ${one == null ? 'DISTINCT' : ''} $column AS id FROM incidents i $join
      CROSS JOIN ${ReadScope.caller}
      WHERE ${scope.reads('i')} AND i.tenant=@tenant
        AND i.crossed_version IS NOT NULL
        ${one == null ? '' : 'AND $column=${only ?? one} LIMIT 1'}''';
    return switch (kind) {
      .team =>
        '''
      SELECT t.team_id AS id,t.name AS label,t.team_id AS term
      FROM (SELECT key AS team_id,name FROM team) t
      CROSS JOIN ${ReadScope.caller} WHERE ${scope.reads('t')}
      ${one == null ? '' : 'AND t.team_id=$one'}''',
      .owner =>
        '''
      SELECT p.id::text AS id,p.email AS label,p.email AS term
      FROM (${used('i.owner_ref', only: "'person:'||$one")}) o
      JOIN person p ON 'person:'||p.id::text=o.id''',
      .rule => 'SELECT id,id AS label,id AS term FROM (${used('i.rule_id')}) r',
      .source =>
        '''
      SELECT s.id,COALESCE(names.name,s.id) AS label,s.id AS term
      FROM (${used('a."sourceInstance"', join: _joinAlerts)}) s
      LEFT JOIN source_names names ON names.id=s.id''',
    };
  }

  /// Finds the current name of each of [chosen] that the person may read.
  Future<List<ConsoleNameChoice>> _selected(
    Map<ConsoleChoiceKind, String> chosen,
    ListScope scope,
  ) async {
    if (chosen.isEmpty) return [];
    final each = [
      for (final kind in chosen.keys)
        "SELECT '${kind.name}' AS kind,id,label "
            "FROM (${_names(kind, scope, '@${kind.name}::text')}) n",
    ];
    final rows = await _sql.query(
      '''
      WITH $sourceNames
      ${each.join(' UNION ALL ')}
    ''',
      {
        if (chosen.keys.any((kind) => kind != .team)) 'tenant': _tenant,
        for (final MapEntry(:key, :value) in chosen.entries) key.name: value,
        ...scope.parameters,
      },
    );
    return [
      for (final row in rows)
        ConsoleNameChoice(
          kind: ConsoleChoiceKind.values.byName(row[0] as String),
          id: row[1] as String,
          label: row[2] as String,
        ),
    ]..sort((a, b) => a.kind.index.compareTo(b.kind.index));
  }

  /// Reads the links of a crossed incident without loading any details of the
  /// other incidents. The caller checks that the person may read [id].
  Future<IncidentRelations> related(int id) async {
    final scope = await this.scope;
    final rows = await _sql.query(
      '''
      WITH peers AS (
        SELECT successor_id AS peer,reason,created_at,true AS outgoing
        FROM incident_links WHERE predecessor_id=@id
        UNION ALL
        SELECT predecessor_id,reason,created_at,false
        FROM incident_links WHERE successor_id=@id
      ), found AS (
      SELECT p.id,p.team_id,p.crossed_version IS NOT NULL AS crossed,
        CASE WHEN i.merged_into_id=p.id OR p.merged_into_id=i.id THEN 'merge'
          WHEN i.split_from_id=p.id OR p.split_from_id=i.id THEN 'split'
          ELSE peers.reason END AS kind,
        CASE WHEN i.merged_into_id=p.id THEN true WHEN p.merged_into_id=i.id THEN false
          WHEN i.split_from_id=p.id THEN false WHEN p.split_from_id=i.id THEN true
          ELSE peers.outgoing END AS outgoing,
        CASE WHEN i.merged_into_id=p.id THEN i.closed_at WHEN p.merged_into_id=i.id THEN p.closed_at
          WHEN i.split_from_id=p.id THEN i.created_at WHEN p.split_from_id=i.id THEN p.created_at
          ELSE peers.created_at END AS occurred_at,
        p.opened_seconds,p.opened_nanos
      FROM peers JOIN incidents p ON p.id=peers.peer JOIN incidents i ON i.id=@id
      WHERE i.tenant=@tenant AND p.tenant=i.tenant AND i.crossed_version IS NOT NULL
      )
      SELECT hidden.elsewhere,p.* FROM (SELECT EXISTS(
        SELECT 1 FROM found p CROSS JOIN ${ReadScope.caller}
        WHERE NOT ${scope.reads('p')}) AS elsewhere) hidden
      LEFT JOIN (SELECT p.* FROM found p CROSS JOIN ${ReadScope.caller}
        WHERE ${scope.reads('p')}
        ORDER BY p.occurred_at,p.id LIMIT 16385) p ON true
      ORDER BY p.occurred_at,p.id
    ''',
      {'id': id, 'tenant': _tenant, ...scope.parameters},
    );
    if (rows.length > 16384) {
      throw IncidentConsoleException(code: 'console_read_failed');
    }
    return (
      links: [
        for (final row in rows.map((r) => r.toColumnMap()))
          if (row['id'] case final int peer)
            ConsoleIncidentRelation(
              incidentId: '$peer',
              kind: row['kind'] as String,
              outgoing: row['outgoing'] as bool,
              crossed: row['crossed'] as bool,
              occurredAt: row['occurred_at'] as DateTime,
              openedAt: _time(row, 'opened')!,
            ),
      ],
      elsewhere: rows.first[0] as bool,
    );
  }

  Future<(ConsoleIncidentSnapshot, Map<int, ConsoleIncidentView>)> _view(
    FeedCursor cursor,
    Iterable<int> changed,
    ConsoleIncidentQuery? query,
  ) async {
    final scope = await _list;
    final readable = '${ReadScope.caller} WHERE ${scope.reads('i')} AND';
    final status = query?.status ?? .all;
    final levels = switch (query?.severity ?? .any) {
      .any => null,
      .critical => const ['critical'],
      .error => const ['critical', 'error'],
      .warning => const ['critical', 'error', 'warning'],
    };
    final search = IncidentSearch.of(query);
    // Seconds and nanoseconds as stored. The displayed time is less exact.
    final bounds = [
      if (search.from != null)
        ' AND (i.opened_seconds,i.opened_nanos)>=(@fromSeconds,@fromNanos)',
      if (search.until != null)
        ' AND (i.opened_seconds,i.opened_nanos)<(@untilSeconds,@untilNanos)',
    ].join();
    final names = [
      switch (search.team) {
        null => '',
        'none' => ' AND i.team_id IS NULL',
        'mine' =>
          ' AND EXISTS (SELECT 1 FROM team_member mine '
              'WHERE mine.team_id=i.team_id AND mine.person_id=@callerId::uuid)',
        _ => ' AND i.team_id=@team',
      },
      switch (search.owner) {
        null => '',
        'free' => ' AND i.owner_ref IS NULL',
        'me' => " AND i.owner_ref='person:'||@callerId::uuid::text",
        // An ID that matches nobody is no person.
        _ =>
          " AND i.owner_ref='person:'||@owner::text "
              'AND EXISTS (SELECT 1 FROM person WHERE id=@owner::text::uuid)',
      },
      if (search.rule != null) ' AND i.rule_id=@rule',
      if (search.source != null)
        ' AND EXISTS (SELECT 1 FROM incident_alerts m '
            'JOIN alerts a ON a.id=m.alert_id '
            'WHERE m.incident_id=i.id AND a."sourceInstance"=@source)',
    ].join();
    final restricted = levels != null || bounds.isNotEmpty || names.isNotEmpty;
    const crossedOpen = "i.crossed_version IS NOT NULL AND i.status='open'";
    const crossedEnded = "i.crossed_version IS NOT NULL AND i.status<>'open'";
    // An open incident matches by its current severity, an ended one by its peak.
    String matching(String crossed, String severity) =>
        '$crossed${levels == null ? '' : ' AND i.$severity=ANY(@levels::text[])'}$bounds$names';
    final openMatch = matching(crossedOpen, 'current_severity');
    final endedMatch = matching(crossedEnded, 'peak_severity');
    final parameters = {
      'tenant': _tenant,
      'levels': ?levels,
      if (search.from case final from?) ...{
        'fromSeconds': from.seconds,
        'fromNanos': from.nanos,
      },
      if (search.until case final until?) ...{
        'untilSeconds': until.seconds,
        'untilNanos': until.nanos,
      },
      for (final MapEntry(:key, :value) in search.names.entries)
        key.name: value,
      ...scope.parameters,
    };
    const newest = 'i.opened_seconds DESC,i.opened_nanos DESC';
    final (join, order) = switch (query?.sort ?? .severity) {
      .severity => ('', '$_severityOrder,$newest'),
      .newest => ('', newest),
      .changed => (_joinLatest, _latestFirst),
    };
    final group = query?.group;
    // What two open incidents of one group have in common. Null is a group.
    final identity = switch (group) {
      null => null,
      .team => 'i.team_id',
      .rule => 'i.rule_id',
      .owner => _ownerShown,
    };
    // The text path finds every count and place with one statement. It also
    // looks up the alerts of a source once, where the counts below would do it
    // for each incident.
    final found = search.text == null && search.source == null
        ? null
        : await _sql.query(
            _search(
              readable: readable,
              candidate: switch (status) {
                .all => '($openMatch) OR ($endedMatch)',
                .open => openMatch,
                .ended => endedMatch,
              },
              open: crossedOpen,
              ended: crossedEnded,
              join: join,
              order: order,
              identity: identity,
            ),
            {...parameters, 'text': search.text ?? ''},
          );
    final counts =
        found?.first ??
        (await _sql.query(
          '''
      SELECT count(*) FILTER(WHERE $crossedOpen),
        count(*) FILTER(WHERE $crossedEnded),
        count(*) FILTER(WHERE i.crossed_version IS NULL AND i.status='open'),
        count(*) FILTER(WHERE i.crossed_version IS NULL AND i.status='resolved')
        ${!restricted ? '' : ''',
        count(*) FILTER(WHERE $openMatch),
        count(*) FILTER(WHERE $endedMatch)'''}
      FROM incidents i CROSS JOIN $readable i.tenant=@tenant
    ''',
          parameters,
        )).single;
    final matched = restricted || found != null ? 4 : 0;
    final matchedOpen = status == .ended ? 0 : counts[matched] as int;
    final matchedEnded = status == .open ? 0 : counts[matched + 1] as int;
    final ordered = <int>[
      for (final row in found ?? const <DatabaseResultRow>[])
        if (row[6] case final int id) id,
    ];
    final groupCounts = identity == null
        ? null
        : {
            for (final row in found ?? const <DatabaseResultRow>[])
              if (row[8] case final int size) '${row[6]}': size,
          };
    if (found == null && matchedOpen != 0) {
      final open = await _sql.query('''
        SELECT i.id${_size(identity)} FROM incidents i $join
        ${group == .owner ? _joinOwner : ''} CROSS JOIN $readable
          i.tenant=@tenant AND $openMatch
        ORDER BY $order,i.id LIMIT $_windowLimit
      ''', parameters);
      ordered.addAll(open.map((r) => r[0] as int));
      groupCounts?.addAll({for (final row in open) '${row[0]}': row[1] as int});
    }
    final take = _windowLimit - ordered.length;
    if (found == null && take != 0 && matchedEnded != 0) {
      final ended = await _sql.query(
        '''
        SELECT i.id FROM incidents i $_joinLatest
        CROSS JOIN $readable i.tenant=@tenant AND $endedMatch
        ORDER BY $_latestFirst,i.id LIMIT @take
      ''',
        {...parameters, 'take': take},
      );
      ordered.addAll(ended.map((r) => r[0] as int));
    }
    final selected = {...ordered, ...changed};
    // Only a complete stored reference names a person. Old machine names and
    // unknown or damaged references match nobody and stay as they are.
    final rows = selected.isEmpty
        ? const <DatabaseResultRow>[]
        : await _sql.query(
            '''
      WITH $sourceNames
      SELECT i.id,i.version,i.status,i.rule_id,i.snapshot_id,i.group_namespace,i.display_parts::text,
        names.name AS namespace_source_name,
        i.current_severity,i.peak_severity,i.acknowledged_at,i.active_members,
        i.opened_seconds,i.opened_nanos,i.resolved_seconds,i.resolved_nanos,i.closed_at,
        i.reopened_seconds,i.reopened_nanos,i.prior_resolved_seconds,i.prior_resolved_nanos,
        i.reopen_seconds,i.max_open_seconds,i.admission_end,
        CASE WHEN ${scope.reads('origin')} THEN i.split_from_id END AS split_from_id,
        CASE WHEN ${scope.reads('target')} THEN i.merged_into_id END AS merged_into_id,
        CASE WHEN ${scope.reads('target')} THEN i.merged_member_count END AS merged_member_count,
        v.occurred_at AS last_change,
        ${group == .team ? 'team.key AS team_key,team.name AS team_name,' : ''}
        $_ownerShown AS owner,owner.active IS FALSE AS owner_removed,
        COALESCE(closer.email,i.closed_by) AS closed_by,closer.active IS FALSE AS closed_by_removed,
        COALESCE(splitter.email,split.actor_ref) AS split_by,splitter.active IS FALSE AS split_by_removed,
        (i.reopened_seconds IS NOT NULL OR EXISTS (SELECT 1 FROM activity a
          WHERE a.entity_kind='incident' AND a.entity_id=i.id AND a.change_kind='reopened')) AS was_reopened,
        members.total AS members,
        CASE WHEN i.status='closed' AND i.merged_into_id IS NULL THEN members.at_close END AS firing_at_close,
        (i.status='resolved' AND i.resolved_seconds IS NOT NULL
          AND i.split_from_id IS NULL AND i.reopen_seconds>0 AND i.admission_open
          AND NOT EXISTS (SELECT 1 FROM incidents newer
            WHERE (newer.tenant,newer.rule_id,newer.group_digest)=(i.tenant,i.rule_id,i.group_digest)
              AND ((newer.split_from_id IS NULL AND newer.id>i.id)
                   OR (newer.status='open' AND newer.admission_open)))) AS can_reopen
      FROM incidents i $_joinLatest
      CROSS JOIN LATERAL (SELECT count(*) AS total,
        count(*) FILTER(WHERE m.active OR m.left_after_close) AS at_close
        FROM incident_alerts m WHERE m.incident_id=i.id) members
      LEFT JOIN LATERAL (SELECT actor_ref FROM activity a
        WHERE i.split_from_id IS NOT NULL AND a.entity_kind='incident' AND a.entity_id=i.id
          AND a.change_kind='split_opened' AND a.entity_version=1 LIMIT 1) split ON true
      ${group == .team ? 'LEFT JOIN team ON team.key=i.team_id' : ''}
      $_joinOwner
      LEFT JOIN person closer ON 'person:'||closer.id::text=i.closed_by
      LEFT JOIN person splitter ON 'person:'||splitter.id::text=split.actor_ref AND i.status='open'
      LEFT JOIN incidents origin ON origin.id=i.split_from_id
      LEFT JOIN incidents target ON target.id=i.merged_into_id
      LEFT JOIN source_names names ON names.id=i.group_namespace
      CROSS JOIN $readable
        i.tenant=@tenant AND i.id=ANY(@ids::bigint[]) AND i.crossed_version IS NOT NULL
    ''',
            {
              'tenant': _tenant,
              'ids': selected.toList(),
              ...scope.parameters,
            },
          );
    final rowMaps = [for (final row in rows) row.toColumnMap()];
    final configs = await _sql.query(
      '''
      SELECT c."snapshotId", (c."publicJson"::jsonb->'correlation')::text,
        c."snapshotId"=a."snapshotId" AS active
      FROM ingest_config_snapshot c LEFT JOIN ingest_active_config a ON a.singleton=1
      WHERE c."snapshotId"=a."snapshotId" OR c."snapshotId"=ANY(@ids::text[])
    ''',
      {
        'ids': {
          for (final row in rowMaps) row['snapshot_id'] as String,
        }.toList(),
      },
    );
    var active = const <String, String>{};
    final opening = <String, Map<String, String>>{};
    for (final row in configs) {
      final definitions = _definitions(row[1] as String?);
      opening[row[0] as String] = definitions;
      if (row[2] == true) active = definitions;
    }
    final current = <int, ConsoleIncidentView>{};
    for (final row in rowMaps) {
      final id = row['id'] as int;
      final ruleId = row['rule_id'] as String;
      final original = opening[row['snapshot_id']]?[ruleId];
      final actual = active[ruleId];
      final ruleState = actual == null
          ? 'removed'
          : original == null
          ? null
          : actual == original
          ? 'unchanged'
          : 'edited';
      current[id] = _project(row, ruleId, ruleState);
    }
    return (
      ConsoleIncidentSnapshot(
        rows: [for (final id in ordered) current[id]!],
        openTotal: counts[0] as int,
        endedTotal: counts[1] as int,
        matchedOpen: matchedOpen,
        matchedEnded: matchedEnded,
        hiddenOpen: counts[2] as int,
        hiddenResolved: counts[3] as int,
        hasRules: active.isNotEmpty,
        cursor: cursor.encode(),
        accessStamp: scope.accessStamp,
        summaryMatches: {
          for (final row in found ?? const <DatabaseResultRow>[])
            if (row[7] case final bool current) '${row[6]}': current,
        },
        groupCounts: groupCounts,
        selectedNames: search.hasNames
            ? await _selected(search.names, scope)
            : null,
        savedViews: await SavedViews.read(_sql, scope),
      ),
      current,
    );
  }
}

/// A column with the number of open matches in the group of each, or nothing
/// without an [identity]. It counts them all, also those behind the limit.
String _size(String? identity) =>
    identity == null ? '' : ',count(*) OVER (PARTITION BY $identity) AS size';

/// Selects the four unfiltered totals, both match totals and the window in its
/// order. Each row ends with an ID and, for a match by an alert's summary
/// alone, whether that alert is a current one. With an [identity] the [_size]
/// of the group of an open match follows.
///
/// Every step reads only what the step before it left, first the incidents
/// that the person may read. So a hidden match changes nothing here.
String _search({
  required String readable,
  required String candidate,
  required String open,
  required String ended,
  required String join,
  required String order,
  required String? identity,
}) {
  String has(String value) => 'strpos(lower($value),lower(@text))>0';
  return '''
WITH readable AS MATERIALIZED (
  SELECT i.id,i.rule_id,i.owner_ref,i.display_parts,i.status,i.crossed_version,
    i.current_severity,i.peak_severity,i.opened_seconds,i.opened_nanos,i.team_id
  FROM incidents i CROSS JOIN $readable i.tenant=@tenant
), candidates AS MATERIALIZED (
  SELECT i.id,i.status,i.current_severity,i.opened_seconds,i.opened_nanos,${identity == null ? '' : '$identity AS identity,'}
    ${has('i.id::text')} OR ${has('i.rule_id')}
      OR COALESCE(${has(_ownerShown)},false)
      OR EXISTS (SELECT 1 FROM jsonb_array_elements(i.display_parts) part
        WHERE ${has("part->>'value'")}) AS direct
  FROM readable i $_joinOwner
  WHERE $candidate
), summaries AS (
  SELECT m.incident_id,bool_or(m.active) AS current
  FROM candidates i JOIN incident_alerts m ON m.incident_id=i.id
  JOIN alerts a ON a.id=m.alert_id
  WHERE NOT i.direct AND ${has('a.summary')} GROUP BY m.incident_id
), matches AS MATERIALIZED (
  SELECT i.*,s.current FROM candidates i LEFT JOIN summaries s ON s.incident_id=i.id
  WHERE i.direct OR s.current IS NOT NULL
), totals AS (
  SELECT count(*) FILTER(WHERE $open),count(*) FILTER(WHERE $ended),
    count(*) FILTER(WHERE i.crossed_version IS NULL AND i.status='open'),
    count(*) FILTER(WHERE i.crossed_version IS NULL AND i.status='resolved'),
    (SELECT count(*) FROM matches WHERE status='open'),
    (SELECT count(*) FROM matches WHERE status<>'open')
  FROM readable i
), first AS MATERIALIZED (
  SELECT i.id,i.current${_size(identity == null ? null : 'i.identity')},row_number() OVER (ORDER BY $order,i.id) AS place
  FROM matches i $join WHERE i.status='open' ORDER BY place LIMIT $_windowLimit
), last AS (
  SELECT i.id,i.current${identity == null ? '' : ',NULL::bigint'},$_windowLimit+row_number() OVER (ORDER BY $_latestFirst,i.id) AS place
  FROM matches i $_joinLatest WHERE i.status<>'open'
  ORDER BY place LIMIT $_windowLimit-(SELECT count(*) FROM first)
)
SELECT totals.*,w.id,w.current${identity == null ? '' : ',w.size'} FROM totals
LEFT JOIN (SELECT * FROM first UNION ALL SELECT * FROM last) w ON true
ORDER BY w.place''';
}

String? _decimal(Object? id) => id == null ? null : '$id';

DateTime? _time(_Row row, String name) => switch (row['${name}_seconds']) {
  final int seconds => DateTime.fromMicrosecondsSinceEpoch(
    seconds * Duration.microsecondsPerSecond +
        (row['${name}_nanos'] as int) ~/ 1000,
    isUtc: true,
  ),
  _ => null,
};

Map<String, String> _definitions(String? source) {
  if (source == null) return const {};
  final canonical = CorrelationDocument.parse(
    jsonDecode(source),
    fromSnapshot: true,
  ).snapshotJson;
  final rules = canonical['rules'] as List<Object?>?;
  if (rules == null) return const {};
  return {
    for (final rule in rules.cast<_Row>())
      rule['id'] as String: jsonEncode(rule),
  };
}

ConsoleIncidentView _project(_Row row, String ruleId, String? ruleState) =>
    ConsoleIncidentView(
      id: '${row['id']}',
      version: '${row['version']}',
      status: row['status'] as String,
      ruleId: ruleId,
      ruleState: ruleState,
      namespace: row['group_namespace'] as String?,
      namespaceSourceName: row['namespace_source_name'] as String?,
      parts: [
        for (final part
            in (jsonDecode(row['display_parts'] as String) as List<Object?>)
                .cast<_Row>())
          ConsoleIncidentPart(
            selector: part['selector'] as String,
            value: part['value'] as String?,
            shortened: part['truncated'] as bool,
            hashed: part['digest'] as bool,
          ),
      ],
      currentSeverity: row['current_severity'] as String?,
      peakSeverity: row['peak_severity'] as String?,
      owner: row['owner'] as String?,
      ownerRemoved: row['owner_removed'] as bool,
      acknowledgedAt: row['acknowledged_at'] as DateTime?,
      firing: row['active_members'] as int,
      // An active member of a manually closed incident was firing at close.
      // Later clears keep the original evidence in left_after_close.
      firingAtClose: row['firing_at_close'] as int?,
      members: row['members'] as int,
      openedAt: _time(row, 'opened')!,
      resolvedAt: _time(row, 'resolved'),
      closedAt: row['closed_at'] as DateTime?,
      closedBy: row['closed_by'] as String?,
      closedByRemoved: row['closed_by_removed'] as bool,
      lastChange: row['last_change'] as DateTime?,
      reopenedAt: _time(row, 'reopened'),
      previousResolveAt: _time(row, 'prior_resolved'),
      wasReopened: row['was_reopened'] as bool,
      reopenSeconds: row['reopen_seconds'] as int,
      canReopen: row['can_reopen'] as bool,
      capSeconds: row['max_open_seconds'] as int?,
      admissionEnd: row['admission_end'] as String?,
      splitFrom: _decimal(row['split_from_id']),
      splitBy: row['split_by'] as String?,
      splitByRemoved: row['split_by_removed'] as bool,
      mergedInto: _decimal(row['merged_into_id']),
      mergedMembers: row['merged_member_count'] as int?,
      teamKey: row['team_key'] as String?,
      teamName: row['team_name'] as String?,
    );
