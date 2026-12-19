import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/db/sql_tx.dart';
import 'package:correlia_server/src/correlation/correlation_document.dart';
import 'package:correlia_server/src/correlation/correlation_evaluation.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../unit/correlation/fixture.dart';
import 'icinga2_pipeline.dart' show clearPipelineTables;

/// A hook that runs inside a harness transaction.
typedef TxHook = Future<void> Function(Session session, Transaction tx);

/// The observed second every test time is counted from.
final int baseSeconds = observed.seconds;

/// The observed time [seconds] after [baseSeconds], plus [nanos].
EventTimestamp at(int seconds, [int nanos = 0]) =>
    EventTimestamp.fromParts(baseSeconds + seconds, nanos);

/// A rule grouping by the label keys [keys].
Map<String, Object?> incidentRule(
  String id, {
  List<String> keys = const ['grp'],
  int count = 10,
  String unit = 'distinct_active_alerts',
  String? hostField,
  int? cap,
  int? reopen,
  Map<String, Object?>? when,
  bool acrossNamespaces = false,
}) => correlationRule(
  id,
  {
    'kind': 'same_labels',
    'keys': keys,
    if (acrossNamespaces) 'across_namespaces': true,
  },
  threshold: {
    'count': count,
    'unit': unit,
    'host_field': ?hostField,
  },
  cap: cap,
  reopen: reopen,
  when: when,
);

/// One ledger entry: (version, change kind, actor kind, actor reference,
/// cause event ID, cause raw ID).
typedef LedgerEntry = (int, String, String, String?, String?, String?);

/// Drives the incident writer the way the pipeline will: one transaction per
/// change, group locks first, then incident rows.
final class IncidentHarness {
  IncidentHarness(this.session);

  final Session session;
  final _alerts = <String, int>{};
  final _clock = DateTime.utc(2026, 11, 10, 12);
  var _observation = 0;
  var _tick = 0;

  /// The configuration whose rules select candidate groups.
  CorrelationDocument document = CorrelationDocument.parse(
    correlationSection([incidentRule('r')]),
  );

  /// The event ID and raw ID of the last change applied.
  String? lastEventId;
  String? lastRawId;

  /// Empties the alert, activity and incident tables.
  static Future<void> reset(Session session) async {
    await clearPipelineTables(session);
    await session.db.unsafeSimpleExecute(
      'TRUNCATE incidents, incident_alerts, incident_hosts, incident_links CASCADE',
    );
  }

  /// The snapshot ID of the current rules; each [publish] gets a new one.
  String snapshotId = 'snapshot-0';
  var _publication = 0;

  /// Replaces the published rules under a new snapshot ID.
  void publish(List<Map<String, Object?>> rules) {
    document = CorrelationDocument.parse(correlationSection(rules));
    snapshotId = 'snapshot-${++_publication}';
  }

  /// The wall-clock time of the next write.
  DateTime get now => _clock.add(Duration(seconds: _tick++));

  /// The `alerts` row of [name], created on first use, inside [transaction]
  /// when given.
  Future<int> alertId(String name, {Transaction? transaction}) async {
    final known = _alerts[name];
    if (known != null) return known;
    final rows = await session.db.unsafeQuery(
      '''INSERT INTO alerts (tenant, fingerprint, status, severity, summary,
"sourceInstance", "firingSince", "fenceEffectiveSeconds", "fenceEffectiveNanos",
"fenceObservedSeconds", "fenceObservedNanos", "fenceEventId", "lastObservedAt",
version, "createdAt", "updatedAt")
VALUES ('default', @name, 'firing', 'warning', @name, 'test', now(), 0, 0, 0, 0,
'00000000-0000-4000-8000-000000000001', now(), 1, now(), now()) RETURNING id''',
      parameters: QueryParameters.named({'name': name}),
      transaction: transaction,
    );
    return _alerts[name] = rows.single[0] as int;
  }

  /// An applied observation of alert [name].
  CanonicalEvent event(
    String name, {
    required EventTimestamp at,
    EventStatus status = EventStatus.firing,
    EventSeverity severity = EventSeverity.warning,
    Map<String, String> labels = const {'grp': 'g1'},
    Map<String, String> identity = const {},
    String namespace = 'ops',
  }) => correlationEvent(
    namespace: namespace,
    identity: identityComponents({'object': name, ...identity}),
    labels: labels,
    status: status,
    severity: severity,
    observation: 'o${_observation++}',
    observedAt: at,
  );

  /// The candidate groups the current rules select for [event].
  Future<List<CandidateGroup>> candidates(CanonicalEvent event) async => [
    for (final decision in await evaluateCorrelationRules(
      document,
      event,
      regexTest: (_, _) => throw StateError('unexpected regex'),
    ))
      if (decision case CorrelationMatch(:final rule, :final key))
        CandidateGroup(rule, key, snapshotId: snapshotId),
  ];

  /// A firing change of alert [name].
  Future<AlertFired> firing(
    String name, {
    required int t,
    int nanos = 0,
    EventSeverity severity = EventSeverity.warning,
    Map<String, String> labels = const {'grp': 'g1'},
    Map<String, String> identity = const {},
    Transaction? transaction,
    String namespace = 'ops',
  }) async {
    final event = this.event(
      name,
      at: at(t, nanos),
      severity: severity,
      labels: labels,
      identity: identity,
      namespace: namespace,
    );
    return AlertFired(
      await alertId(name, transaction: transaction),
      event,
      _rawId(),
      candidates: await candidates(event),
    );
  }

  /// A recovery change of alert [name].
  Future<AlertCleared> clearing(
    String name, {
    required int t,
    Map<String, String> identity = const {},
  }) async => AlertCleared(
    await alertId(name),
    event(
      name,
      at: at(t),
      status: EventStatus.resolved,
      identity: identity,
    ),
    _rawId(),
  );

  String _rawId() =>
      '00000000-0000-4000-9000-${(_observation + 1000000).toString().padLeft(12, '0')}';

  /// Applies [changes] in order in one transaction on [via], or this
  /// harness's session.
  ///
  /// The hooks run inside the transaction: [onStart] first, [afterLock]
  /// after the group locks and before the incident row locks, and
  /// [beforeCommit] after the last change. [beforeQuery] is the writer's
  /// per-statement hook.
  Future<List<IncidentChangeResult>> applyAll(
    List<AlertChange> changes, {
    Session? via,
    TxHook? onStart,
    TxHook? afterLock,
    TxHook? beforeCommit,
    Future<void> Function()? beforeQuery,
  }) {
    final db = via ?? session;
    return db.db.transaction(($tx) async {
      // The writer's driver timeout follows its hang guard.
      final tx = ServerpodSqlTx(
        db,
        $tx,
        timeoutInSeconds: onStart == null ? 5 : 120,
      );
      await onStart?.call(db, $tx);
      final writer = IncidentWriter(
        db,
        beforeQuery: beforeQuery ?? () async {},
        lockHangGuardForTest: onStart == null
            ? null
            : const Duration(minutes: 2),
      );
      await writer.lockGroups(
        tx,
        await writer.groupsFor(tx, [
          for (final change in changes) GroupDiscovery.of(change),
        ]),
      );
      await afterLock?.call(db, $tx);
      await writer.prepare(tx, changes);
      final results = await writer.applyBatch(tx, changes, now: now);
      if (changes.isNotEmpty) {
        lastEventId = changes.last.event.eventId;
        lastRawId = changes.last.rawId;
      }
      await beforeCommit?.call(db, $tx);
      return results;
    });
  }

  /// Applies one change in its own transaction.
  Future<IncidentChangeResult> apply(AlertChange change) async =>
      (await applyAll([change])).single;

  /// Fires alert [name] in its own transaction.
  Future<IncidentChangeResult> fire(
    String name, {
    required int t,
    int nanos = 0,
    EventSeverity severity = EventSeverity.warning,
    Map<String, String> labels = const {'grp': 'g1'},
    Map<String, String> identity = const {},
    String namespace = 'ops',
  }) async => apply(
    await firing(
      name,
      t: t,
      nanos: nanos,
      severity: severity,
      labels: labels,
      identity: identity,
      namespace: namespace,
    ),
  );

  /// Clears alert [name] in its own transaction.
  Future<IncidentChangeResult> clear(
    String name, {
    required int t,
    Map<String, String> identity = const {},
  }) async => apply(await clearing(name, t: t, identity: identity));

  /// Runs an operator action on [incidentId] in its own transaction on
  /// [via], with the hooks of [applyAll].
  Future<OperatorOutcome> operate(
    int incidentId,
    Future<OperatorOutcome> Function(
      IncidentWriter writer,
      SqlTx tx,
      DateTime now,
    )
    action, {
    Session? via,
    TxHook? onStart,
    TxHook? afterLock,
  }) {
    final db = via ?? session;
    final counter = operation = StatementCounter();
    return db.db.transaction(($tx) async {
      // The writer's driver timeout follows its hang guard.
      final tx = ServerpodSqlTx(
        db,
        $tx,
        timeoutInSeconds: onStart == null ? 5 : 120,
      );
      await onStart?.call(db, $tx);
      final writer = IncidentWriter(
        db,
        beforeQuery: counter.hook,
        lockHangGuardForTest: onStart == null
            ? null
            : const Duration(minutes: 2),
      );
      await writer.lockGroups(tx, {await writer.groupOf(tx, incidentId)});
      await afterLock?.call(db, $tx);
      return counter.during(() => action(writer, tx, now));
    });
  }

  /// The statement count of the last [operate] call: [StatementCounter.last]
  /// is the action's own count, null when the action never ran.
  StatementCounter? operation;

  /// Closes [incidentId] with its current version, or [version].
  Future<OperatorOutcome> close(
    int incidentId, {
    int? version,
    String actor = 'operator-a',
    Session? via,
    TxHook? onStart,
    TxHook? afterLock,
  }) async {
    final expected = version ?? (await incident(incidentId))['version'] as int;
    return operate(
      incidentId,
      (writer, tx, now) => writer.close(
        tx,
        incidentId,
        expectedVersion: expected,
        actor: OperatorActor(actor),
        now: now,
      ),
      via: via,
      onStart: onStart,
      afterLock: afterLock,
    );
  }

  /// Acknowledges [incidentId] as [actor] with its current version.
  Future<OperatorOutcome> acknowledge(int incidentId, String actor) async {
    final expected = (await incident(incidentId))['version'] as int;
    return operate(
      incidentId,
      (writer, tx, now) => writer.acknowledge(
        tx,
        incidentId,
        expectedVersion: expected,
        actor: OperatorActor(actor),
        now: now,
      ),
    );
  }

  /// Clears the owner of [incidentId] as [actor] with its current version.
  Future<OperatorOutcome> unacknowledge(int incidentId, String actor) async {
    final expected = (await incident(incidentId))['version'] as int;
    return operate(
      incidentId,
      (writer, tx, now) => writer.unacknowledge(
        tx,
        incidentId,
        expectedVersion: expected,
        actor: OperatorActor(actor),
        now: now,
      ),
    );
  }

  /// Rows of [sql].
  Future<List<Map<String, dynamic>>> rows(
    String sql, [
    Map<String, Object?> parameters = const {},
  ]) async => [
    for (final row in await session.db.unsafeQuery(
      sql,
      parameters: QueryParameters.named(parameters),
    ))
      row.toColumnMap(),
  ];

  /// The incident row [id].
  Future<Map<String, dynamic>> incident(int id) async =>
      (await rows('SELECT * FROM incidents WHERE id = @id', {'id': id})).single;

  /// Every incident ID, oldest first.
  Future<List<int>> incidentIds() async => [
    for (final row in await rows('SELECT id FROM incidents ORDER BY id'))
      row['id'] as int,
  ];

  /// The incident IDs of rule [ruleId], oldest first.
  Future<List<int>> incidentsOf(String ruleId) async => [
    for (final row in await rows(
      'SELECT id FROM incidents WHERE rule_id = @rule ORDER BY id',
      {'rule': ruleId},
    ))
      row['id'] as int,
  ];

  /// The status of incident [id].
  Future<String> status(int id) async =>
      (await incident(id))['status'] as String;

  /// The membership row of alert [name] in incident [id], or null.
  Future<Map<String, dynamic>?> membership(int id, String name) async {
    final found = await rows(
      'SELECT * FROM incident_alerts WHERE incident_id = @id AND alert_id = @alert',
      {'id': id, 'alert': await alertId(name)},
    );
    return found.isEmpty ? null : found.single;
  }

  /// The incidents where alert [name] is an active member.
  Future<List<int>> activeIn(String name) async => [
    for (final row in await rows(
      '''SELECT incident_id FROM incident_alerts
WHERE alert_id = @alert AND active ORDER BY incident_id''',
      {'alert': await alertId(name)},
    ))
      row['incident_id'] as int,
  ];

  /// The ledger of incident [id] as (version, change kind), in write order.
  Future<List<(int, String)>> ledger(int id) async => [
    for (final row in await rows(
      '''SELECT entity_version, change_kind FROM activity
WHERE entity_kind = 'incident' AND entity_id = @id ORDER BY id''',
      {'id': id},
    ))
      (row['entity_version'] as int, row['change_kind'] as String),
  ];

  /// The ledger of incident [id] with each entry's actor and cause:
  /// (version, change kind, actor kind, actor reference, cause event ID,
  /// cause raw ID), in write order.
  Future<List<LedgerEntry>> entries(int id) async => [
    for (final row in await rows(
      '''SELECT entity_version, change_kind, actor_kind, actor_ref,
cause_event_id::text AS event, cause_raw_id::text AS raw FROM activity
WHERE entity_kind = 'incident' AND entity_id = @id ORDER BY id''',
      {'id': id},
    ))
      (
        row['entity_version'] as int,
        row['change_kind'] as String,
        row['actor_kind'] as String,
        row['actor_ref'] as String?,
        row['event'] as String?,
        row['raw'] as String?,
      ),
  ];

  /// The links as (predecessor, successor, reason), ordered.
  Future<List<(int, int, String)>> links() async => [
    for (final row in await rows(
      '''SELECT predecessor_id, successor_id, reason FROM incident_links
ORDER BY predecessor_id, successor_id''',
    ))
      (
        row['predecessor_id'] as int,
        row['successor_id'] as int,
        row['reason'] as String,
      ),
  ];

  /// Asserts every incident's stored counters equal a recount of its
  /// membership and host rows.
  Future<void> expectCountersMatch() async {
    final drift = await rows('''
WITH recount AS (
  SELECT i.id,
    i.active_members = (SELECT count(*) FROM incident_alerts m
      WHERE m.incident_id = i.id AND m.active) AS members_ok,
    i.distinct_hosts = (SELECT count(*) FROM incident_hosts h
      WHERE h.incident_id = i.id) AS hosts_ok,
    NOT EXISTS (
      SELECT 1 FROM incident_hosts h WHERE h.incident_id = i.id
        AND h.members <> (SELECT count(*) FROM incident_alerts m
          WHERE m.incident_id = i.id AND m.active AND m.host_key = h.host_key)
    ) AND NOT EXISTS (
      SELECT 1 FROM incident_alerts m WHERE m.incident_id = i.id AND m.active
        AND m.host_key IS NOT NULL AND NOT EXISTS (
          SELECT 1 FROM incident_hosts h
          WHERE h.incident_id = i.id AND h.host_key = m.host_key)
    ) AS host_refs_ok,
    (i.active_critical, i.active_error, i.active_warning, i.active_info,
     i.active_unknown) = (
      SELECT count(*) FILTER (WHERE severity = 'critical'),
        count(*) FILTER (WHERE severity = 'error'),
        count(*) FILTER (WHERE severity = 'warning'),
        count(*) FILTER (WHERE severity = 'info'),
        count(*) FILTER (WHERE severity = 'unknown')
      FROM incident_alerts m WHERE m.incident_id = i.id AND m.active
    ) AS severities_ok,
    i.current_severity IS NOT DISTINCT FROM (
      SELECT m.severity FROM incident_alerts m
      WHERE m.incident_id = i.id AND m.active
      ORDER BY array_position(
        ARRAY['critical','error','warning','info','unknown'], m.severity)
      LIMIT 1
    ) AS current_ok
  FROM incidents i
)
SELECT * FROM recount
WHERE NOT (members_ok AND hosts_ok AND host_refs_ok AND severities_ok
  AND current_ok)''');
    expect(drift, isEmpty, reason: 'stored counters differ from a recount');
  }
}

/// Counts a writer's statements through its per-statement hook.
final class StatementCounter {
  int _total = 0;

  /// The statements the writer ran so far.
  int get total => _total;

  /// The statements the last [during] call ran, whether it returned or
  /// failed; null before the first call.
  int? last;

  /// The writer's `beforeQuery` hook.
  Future<void> hook() async => _total++;

  /// Runs [call] and records in [last] how many statements it ran.
  Future<T> during<T>(Future<T> Function() call) async {
    final before = _total;
    try {
      return await call();
    } finally {
      last = _total - before;
    }
  }
}
