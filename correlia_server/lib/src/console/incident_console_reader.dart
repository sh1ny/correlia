import 'dart:convert';

import '../access/access_check.dart';
import '../correlation/correlation_document.dart';
import '../feed/feed_cursor.dart';
import '../access/access_pool.dart';
import '../generated/protocol.dart';
import 'incident_read_budget.dart';

const _tenant = 'default';
const _windowLimit = 500;

typedef _Row = Map<String, Object?>;

// Storage orders unknown below info for correlation, but the console follows
// the existing alert list. Display the stored current and peak values.
const _severityOrder = '''CASE current_severity WHEN 'critical' THEN 0
  WHEN 'error' THEN 1 WHEN 'warning' THEN 2 WHEN 'unknown' THEN 3
  WHEN 'info' THEN 4 ELSE 5 END''';

const _latestVisible = '''SELECT occurred_at FROM activity
  WHERE entity_kind='incident' AND entity_id=i.id AND correlia_console_visible(change_kind)
  ORDER BY entity_version DESC,id DESC LIMIT 1''';

/// Reads the bounded incident list and durable changes from one view.
final class IncidentConsoleReader {
  /// Uses the admitted read's short, read-only transaction, within the
  /// caller's [scope].
  IncidentConsoleReader(this._sql, this.scope);

  final IncidentReadSql _sql;

  /// What the caller may see. Any scope but all reads no rows and zero
  /// totals, with the cursor at the watermark (D9); whether rules exist is
  /// global and stays.
  final ResourceScope scope;

  Future<BigInt> _watermark() async => BigInt.parse(
    (await _sql.query(
          'SELECT pg_snapshot_xmin(pg_current_snapshot())::text',
        )).single[0]
        as String,
  );

  /// Returns an exact current window and the handover cursor.
  Future<ConsoleIncidentSnapshot> snapshot() async {
    final xmin = await _watermark();
    if (readsAsEmpty(scope)) return _empty(FeedCursor(xmin, BigInt.zero));
    return (await _view(FeedCursor(xmin, BigInt.zero), const [])).$1;
  }

  Future<ConsoleIncidentSnapshot> _empty(FeedCursor cursor) async {
    final active = await _sql.query('''
      SELECT (c."publicJson"::jsonb->'correlation')::text
      FROM ingest_active_config a JOIN ingest_config_snapshot c
        ON c."snapshotId"=a."snapshotId"
      WHERE a.singleton=1
    ''');
    return ConsoleIncidentSnapshot(
      rows: const [],
      openTotal: 0,
      endedTotal: 0,
      hiddenOpen: 0,
      hiddenResolved: 0,
      hasRules: active.any((row) => _definitions(row[0] as String?).isNotEmpty),
      cursor: cursor.encode(),
    );
  }

  /// Pages readable activity and includes the exact current window.
  Future<ConsoleIncidentFeed> feed(FeedCursor position, int limit) async {
    final xmin = await _watermark();
    if (position.txid > xmin ||
        (position.txid == xmin && position.id != BigInt.zero)) {
      throw InvalidCursorException(message: 'Invalid feed cursor');
    }
    if (readsAsEmpty(scope)) {
      return ConsoleIncidentFeed(
        window: await _empty(FeedCursor(xmin, BigInt.zero)),
        entries: const [],
        updates: const [],
        more: false,
        heldBack: false,
      );
    }
    final rows = await _sql.query(
      '''
      SELECT txid::text,id::text,entity_id,entity_version,change_kind,occurred_at,
        related_incident_id,entity_kind='incident' AND correlia_console_visible(change_kind)
      FROM activity WHERE (txid,id)>(@tx::xid8,@id::bigint) AND txid<@xmin::xid8
      ORDER BY txid,id LIMIT @limit
    ''',
      {
        'tx': '${position.txid}',
        'id': '${position.id}',
        'xmin': '$xmin',
        'limit': limit + 1,
      },
    );
    final entries = <SqlRow>[];
    final changed = <int>{};
    var next = position;
    for (final row in rows.take(limit)) {
      next = FeedCursor(
        BigInt.parse(row[0] as String),
        BigInt.parse(row[1] as String),
      );
      if (row[7] == true) {
        entries.add(row);
        changed.add(row[2] as int);
      }
    }
    final held =
        (await _sql.query(
              'SELECT EXISTS(SELECT 1 FROM activity WHERE txid>=@xmin::xid8)',
              {'xmin': '$xmin'},
            )).single[0]
            as bool;
    final (window, current) = await _view(next, changed);
    return ConsoleIncidentFeed(
      window: window,
      entries: [
        for (final row in entries)
          if (current.containsKey(row[2] as int))
            ConsoleIncidentChange(
              incidentId: '${row[2]}',
              incidentVersion: '${row[3]}',
              kind: row[4] as String,
              occurredAt: row[5] as DateTime,
              relatedIncidentId: _decimal(row[6]),
            ),
      ],
      updates: [
        for (final id in changed) ?current[id],
      ],
      more: rows.length > limit,
      heldBack: held,
    );
  }

  /// Reads links for a crossed incident without loading either peer's details.
  Future<List<ConsoleIncidentRelation>> related(int id) async {
    final rows = await _sql.query(
      '''
      WITH peers AS (
        SELECT successor_id AS peer,reason,created_at,true AS outgoing
        FROM incident_links WHERE predecessor_id=@id
        UNION ALL
        SELECT predecessor_id,reason,created_at,false
        FROM incident_links WHERE successor_id=@id
      )
      SELECT p.id,p.crossed_version IS NOT NULL AS crossed,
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
      ORDER BY occurred_at,p.id LIMIT 16385
    ''',
      {'id': id, 'tenant': _tenant},
    );
    if (rows.length > 16384) {
      throw IncidentConsoleException(code: 'console_read_failed');
    }
    return [
      for (final row in rows.map((r) => r.toColumnMap()))
        ConsoleIncidentRelation(
          incidentId: '${row['id']}',
          kind: row['kind'] as String,
          outgoing: row['outgoing'] as bool,
          crossed: row['crossed'] as bool,
          occurredAt: row['occurred_at'] as DateTime,
          openedAt: _time(row, 'opened')!,
        ),
    ];
  }

  Future<(ConsoleIncidentSnapshot, Map<int, ConsoleIncidentView>)> _view(
    FeedCursor cursor,
    Iterable<int> changed,
  ) async {
    final counts = (await _sql.query(
      '''
      SELECT count(*) FILTER(WHERE crossed_version IS NOT NULL AND status='open'),
        count(*) FILTER(WHERE crossed_version IS NOT NULL AND status<>'open'),
        count(*) FILTER(WHERE crossed_version IS NULL AND status='open'),
        count(*) FILTER(WHERE crossed_version IS NULL AND status='resolved')
      FROM incidents WHERE tenant=@tenant
    ''',
      const {'tenant': _tenant},
    )).single;
    final open = await _sql.query(
      '''
      SELECT id FROM incidents WHERE tenant=@tenant AND status='open' AND crossed_version IS NOT NULL
      ORDER BY $_severityOrder,opened_seconds DESC,opened_nanos DESC,id LIMIT $_windowLimit
    ''',
      const {'tenant': _tenant},
    );
    final take = _windowLimit - open.length;
    final ordered = [for (final row in open) row[0] as int];
    if (take != 0 && (counts[1] as int) != 0) {
      final ended = await _sql.query(
        '''
        SELECT i.id FROM incidents i LEFT JOIN LATERAL ($_latestVisible) v ON true
        WHERE i.tenant=@tenant AND i.status<>'open' AND i.crossed_version IS NOT NULL
        ORDER BY v.occurred_at DESC NULLS LAST,i.id LIMIT @take
      ''',
        {'tenant': _tenant, 'take': take},
      );
      ordered.addAll(ended.map((r) => r[0] as int));
    }
    final selected = {...ordered, ...changed};
    final rows = selected.isEmpty
        ? const <SqlRow>[]
        : await _sql.query(
            '''
      SELECT i.id,i.version,i.status,i.rule_id,i.snapshot_id,i.group_namespace,i.display_parts::text,
        i.current_severity,i.peak_severity,i.owner_ref,i.acknowledged_at,i.active_members,
        i.opened_seconds,i.opened_nanos,i.resolved_seconds,i.resolved_nanos,i.closed_at,i.closed_by,
        i.reopened_seconds,i.reopened_nanos,i.prior_resolved_seconds,i.prior_resolved_nanos,
        i.reopen_seconds,i.max_open_seconds,i.admission_end,i.split_from_id,i.merged_into_id,i.merged_member_count,
        v.occurred_at AS last_change,split.actor_ref AS split_by,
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
      FROM incidents i LEFT JOIN LATERAL ($_latestVisible) v ON true
      CROSS JOIN LATERAL (SELECT count(*) AS total,
        count(*) FILTER(WHERE m.active OR m.left_after_close) AS at_close
        FROM incident_alerts m WHERE m.incident_id=i.id) members
      LEFT JOIN LATERAL (SELECT actor_ref FROM activity a
        WHERE i.split_from_id IS NOT NULL AND a.entity_kind='incident' AND a.entity_id=i.id
          AND a.change_kind='split_opened' AND a.entity_version=1 LIMIT 1) split ON true
      WHERE i.tenant=@tenant AND i.id=ANY(@ids::bigint[]) AND i.crossed_version IS NOT NULL
    ''',
            {'tenant': _tenant, 'ids': selected.toList()},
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
    final actors = await actorLabels(_sql, [
      for (final row in rowMaps)
        for (final column in const ['owner_ref', 'closed_by', 'split_by'])
          ?row[column] as String?,
    ]);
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
      current[id] = _project(row, ruleId, ruleState, actors);
    }
    return (
      ConsoleIncidentSnapshot(
        rows: [for (final id in ordered) current[id]!],
        openTotal: counts[0] as int,
        endedTotal: counts[1] as int,
        hiddenOpen: counts[2] as int,
        hiddenResolved: counts[3] as int,
        hasRules: active.isNotEmpty,
        cursor: cursor.encode(),
      ),
      current,
    );
  }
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

/// Labels each actor reference of [references] with its kind (D13): a
/// person's name, or their address when they have none, marked removed
/// when removed; a machine's name.
Future<Map<String, ConsoleActor>> actorLabels(
  IncidentReadSql sql,
  Iterable<String> references,
) async {
  final people = <int>{
    for (final reference in references)
      if (reference.startsWith(_personPrefix))
        ?int.tryParse(reference.substring(_personPrefix.length)),
  };
  final found = people.isEmpty
      ? const <SqlRow>[]
      : await sql.query(
          '''
          SELECT id,"displayName",email,state='removed' FROM person
          WHERE id=ANY(@ids::bigint[])
        ''',
          {'ids': people.toList()},
        );
  final labels = {
    for (final row in found)
      if (row case [
        final int id,
        final String? name,
        final String email,
        final bool removed,
      ])
        '$_personPrefix$id': ConsoleActor(
          kind: 'person',
          label: name ?? email,
          removed: removed,
        ),
  };
  return {
    for (final reference in references)
      reference:
          labels[reference] ??
          (reference.startsWith(_personPrefix)
              // A person reference names a row that is never deleted;
              // without one, show the reference as a removed person.
              ? ConsoleActor(kind: 'person', label: reference, removed: true)
              : ConsoleActor(
                  kind: 'machine',
                  label: reference,
                  removed: false,
                )),
  };
}

const _personPrefix = 'person:';

ConsoleIncidentView _project(
  _Row row,
  String ruleId,
  String? ruleState,
  Map<String, ConsoleActor> actors,
) => ConsoleIncidentView(
  id: '${row['id']}',
  version: '${row['version']}',
  status: row['status'] as String,
  ruleId: ruleId,
  ruleState: ruleState,
  namespace: row['group_namespace'] as String?,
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
  owner: actors[row['owner_ref']],
  acknowledgedAt: row['acknowledged_at'] as DateTime?,
  firing: row['active_members'] as int,
  // An active member of a manually closed incident was firing at close.
  // Later clears keep the original evidence in left_after_close.
  firingAtClose: row['firing_at_close'] as int?,
  members: row['members'] as int,
  openedAt: _time(row, 'opened')!,
  resolvedAt: _time(row, 'resolved'),
  closedAt: row['closed_at'] as DateTime?,
  closedBy: actors[row['closed_by']],
  lastChange: row['last_change'] as DateTime?,
  reopenedAt: _time(row, 'reopened'),
  previousResolveAt: _time(row, 'prior_resolved'),
  wasReopened: row['was_reopened'] as bool,
  reopenSeconds: row['reopen_seconds'] as int,
  canReopen: row['can_reopen'] as bool,
  capSeconds: row['max_open_seconds'] as int?,
  admissionEnd: row['admission_end'] as String?,
  splitFrom: _decimal(row['split_from_id']),
  splitBy: actors[row['split_by']],
  mergedInto: _decimal(row['merged_into_id']),
  mergedMembers: row['merged_member_count'] as int?,
);
