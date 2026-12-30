import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import '../people/team_access.dart';
import 'activity_page.dart';
import 'feed_cursor.dart';
import 'source_names.dart';

/// Reads a consistent alert snapshot and the durable activity feed.
final class FeedReader {
  /// Creates a reader for the request's database session.
  FeedReader(this.session);

  /// The request session used for each transaction.
  final Session session;

  Future<BigInt> _watermark(Transaction tx) async {
    final rows = await session.db.unsafeQuery(
      'SELECT pg_snapshot_xmin(pg_current_snapshot())::text',
      transaction: tx,
    );
    return BigInt.parse(rows.single[0] as String);
  }

  AlertView _view(Map<String, Object?> row) => AlertView(
    id: row['id'] as int,
    version: row['version'] as int,
    status: row['status'] as String,
    severity: row['severity'] as String,
    summary: row['summary'] as String,
    sourceInstance: row['sourceInstance'] as String,
    sourceName: row['source_name'] as String?,
    firingSince: row['firingSince'] as DateTime?,
    lastObservedAt: row['lastObservedAt'] as DateTime,
    generatorUrl: row['generatorUrl'] as String?,
  );

  /// Reads the bounded firing list of [reader] and the handover cursor in one
  /// snapshot. Alerts they may not read count nowhere.
  Future<AlertSnapshot> snapshot(TeamReader reader) => session.db.transaction((
    tx,
  ) async {
    await session.db.unsafeExecute(
      'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ',
      transaction: tx,
    );
    final watermark = await _watermark(tx);
    Future<List<DatabaseResultRow>> query(
      String sql,
      Map<String, Object?> values,
    ) => session.db.unsafeQuery(
      sql,
      parameters: QueryParameters.named(values),
      transaction: tx,
    );
    final scope = await reader.openList(query);
    final assigned = scope.teamIncidents(
      'incident_alerts ia '
      "JOIN alerts f ON f.id=ia.alert_id AND f.status='firing'",
    );
    final rows = await query('''
WITH $sourceNames, listed AS MATERIALIZED (
SELECT a.id, a.version, a.status, a.severity, a.summary, a."sourceInstance",
  a."firingSince", a."lastObservedAt", a."generatorUrl", count(*) OVER() AS total,
  CASE a.severity WHEN 'critical' THEN 0 WHEN 'error' THEN 1
    WHEN 'warning' THEN 2 WHEN 'unknown' THEN 3 WHEN 'info' THEN 4 ELSE 3 END AS rank
FROM alerts a CROSS JOIN ${ReadScope.caller}
LEFT JOIN ($assigned) t ON t.alert_id=a.id
${ReadScope.registered('a.team_id')}
WHERE a.status = 'firing' AND ${scope.readsAlert}
ORDER BY rank, a."firingSince" DESC NULLS LAST, a.id
LIMIT 500)
SELECT l.*, n.name AS source_name
FROM listed l LEFT JOIN source_names n ON n.id=l."sourceInstance"
ORDER BY l.rank, l."firingSince" DESC NULLS LAST, l.id
''', scope.parameters);
    final total = rows.isEmpty ? 0 : rows.first.toColumnMap()['total'] as int;
    return AlertSnapshot(
      alerts: rows.map((row) => _view(row.toColumnMap())).toList(),
      omittedCount: total - rows.length,
      cursor: FeedCursor(watermark, BigInt.zero).encode(),
      accessStamp: scope.accessStamp,
    );
  });

  /// The activity that the person behind [scope] may read here.
  ///
  /// The current rows decide, not those of the time of the entry. An alert is
  /// looked up for each entry: a join would first collect every alert.
  static String _readable(ReadScope scope) {
    final placed = scope.teamIncidents(
      '(SELECT * FROM incident_alerts WHERE alert_id=x.id) ia',
    );
    return '''
FROM activity a CROSS JOIN ${ReadScope.caller}
LEFT JOIN matcher_failure f ON a.entity_kind='matcher_failure' AND f.id=a.entity_id
WHERE CASE a.entity_kind
  WHEN 'alert' THEN (SELECT ${scope.readsAlert}
    FROM alerts x LEFT JOIN LATERAL ($placed) t ON true
    ${ReadScope.registered('x.team_id')} WHERE x.id=a.entity_id)
  WHEN 'incident' THEN EXISTS(SELECT 1
    FROM incidents i ${ActivityPage.peer(scope)}
    WHERE i.id=a.entity_id AND ${scope.reads('i')}
      AND ${ActivityPage.linkIsReadable}
      AND (a.change_kind<>'note_added' OR ${scope.acts('i')}))
  ELSE ${scope.readsNotices} END''';
  }

  /// Reads the next page of activity that [reader] may see, with the current
  /// state of its alerts, below the snapshot watermark.
  Future<FeedPage> feed(TeamReader reader, String cursor, int limit) async {
    final FeedCursor position;
    try {
      position = FeedCursor.parse(cursor);
    } on FormatException {
      throw InvalidCursorException(message: 'Invalid feed cursor');
    }
    return session.db.transaction((tx) async {
      await session.db.unsafeExecute(
        'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ',
        transaction: tx,
      );
      final watermark = await _watermark(tx);
      if (position.txid > watermark) {
        throw InvalidCursorException(message: 'Invalid feed cursor');
      }
      Future<List<DatabaseResultRow>> query(
        String sql,
        Map<String, Object?> values,
      ) => session.db.unsafeQuery(
        sql,
        parameters: QueryParameters.named(values),
        transaction: tx,
      );
      final scope = await reader.openList(query);
      final page = await ActivityPage.read(
        query,
        position: position,
        watermark: watermark,
        limit: limit,
        columns:
            'a.occurred_at,a.entity_kind,a.entity_id,a.entity_version,'
            'a.change_kind,f.snapshot_id,f.rule_id,f.failure_count',
        from: _readable(scope),
        parameters: scope.parameters,
      );
      final ids = {
        for (final row in page.rows)
          if (row['entity_kind'] == 'alert') row['entity_id'] as int,
      };
      final alerts = ids.isEmpty
          ? <AlertView>[]
          : (await query(
              '''
WITH $sourceNames
SELECT a.id, a.version, a.status, a.severity, a.summary, a."sourceInstance",
  a."firingSince", a."lastObservedAt", a."generatorUrl", n.name AS source_name
FROM alerts a LEFT JOIN source_names n ON n.id=a."sourceInstance"
WHERE a.id = ANY(@ids) ORDER BY a.id
''',
              {'ids': ids.toList()},
            )).map((row) => _view(row.toColumnMap())).toList();
      return FeedPage(
        entries: page.rows
            .map(
              (row) => FeedEntry(
                entityKind: row['entity_kind'] as String,
                entityId: row['entity_id'] as int,
                entityVersion: row['entity_version'] as int,
                changeKind: row['change_kind'] as String,
                occurredAt: row['occurred_at'] as DateTime,
                matcherFailure: switch (row['snapshot_id']) {
                  final String snapshot => MatcherFailureView(
                    snapshotId: snapshot,
                    ruleId: row['rule_id'] as String,
                    failureCount: row['failure_count'] as int,
                  ),
                  _ => null,
                },
              ),
            )
            .toList(),
        alerts: alerts,
        nextCursor: page.next.encode(),
        more: page.more,
        heldBack: page.held,
        accessStamp: scope.accessStamp,
      );
    });
  }
}
