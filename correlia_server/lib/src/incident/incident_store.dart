part of 'incident_writer.dart';

typedef _Row = Map<String, Object?>;

GroupAddress _addressOf(_Row row) => GroupAddress(
  row['tenant'] as String,
  row['rule_id'] as String,
  row['group_digest'] as String,
);

EventTimestamp? _at(_Row row, String prefix) =>
    switch (row['${prefix}_seconds']) {
      final int seconds => EventTimestamp.fromParts(
        seconds,
        row['${prefix}_nanos'] as int,
      ),
      _ => null,
    };

_Member _member(_Row row) => _Member(
  row['alert_id'] as int,
  row['incident_id'] as int,
  row['rule_id'] as String,
  _at(row, 'first_joined')!,
  _at(row, 'last_joined')!,
  row['join_seq'] as int,
  EventSeverity.values.byName(row['severity'] as String),
  row['host_key'] as String?,
  left: _at(row, 'left'),
  afterClose: row['left_after_close'] as bool,
  firstPlacementVersion: row['first_placement_version'] as int?,
  lastReorderVersion: row['last_reorder_version'] as int?,
  rejoined: row['rejoined'] as bool?,
  departure: switch (row['departure_kind']) {
    final String kind => _Departure.values.byName(kind),
    _ => null,
  },
  departureIncident: row['departure_incident_id'] as int?,
);

_Incident _loadIncident(_Row row) {
  final policy = IncidentPolicy(
    threshold: CorrelationThreshold(
      row['threshold_count'] as int,
      ThresholdUnit.values.firstWhere((u) => u.wire == row['threshold_unit']),
      hostField: switch (row['host_selector']) {
        final String path => GroupSelector.parse(decodeMatcherText(path)),
        _ => null,
      },
    ),
    maxOpenSeconds: row['max_open_seconds'] as int?,
    reopenSeconds: row['reopen_seconds'] as int,
  );
  final i =
      _Incident(
          row['id'] as int,
          _addressOf(row),
          row['snapshot_id'] as String,
          policy,
          _at(row, 'opened')!,
          row['updated_at'] as DateTime,
        )
        ..status = IncidentStatus.parse(row['status'] as String)
        ..admissionEnd = AdmissionEnd.parse(row['admission_end'] as String?)
        ..version = row['version'] as int
        ..observations = row['observation_count'] as int
        ..activeMembers = row['active_members'] as int
        ..distinctHosts = row['distinct_hosts'] as int
        ..resolvedAt = _at(row, 'resolved')
        ..reopenedAt = _at(row, 'reopened')
        ..priorResolvedAt = _at(row, 'prior_resolved')
        ..memberReorderVersion = row['member_reorder_version'] as int?
        ..crossedAt = _at(row, 'crossed')
        ..crossedVersion = row['crossed_version'] as int?;
  if (row['peak_severity'] case final String peak) {
    i.peak = EventSeverity.values.byName(peak);
  }
  for (final severity in severityOrder) {
    i.counts[severity] = row['active_${severity.name}'] as int;
  }
  return i;
}

extension _IncidentStore on IncidentWriter {
  // Read every active rule, even if the pinned document no longer contains it.
  // Latest inactive rows only matter for rules that can place a new member.
  Future<void> _readMemberships(
    Transaction tx,
    List<GroupDiscovery> inputs,
    void Function(_Row) visit,
  ) async {
    final wanted = <int, Set<String>>{};
    for (final input in inputs) {
      if (input.alertId case final id?) {
        final rules = wanted[id] ??= {};
        for (final c in input.candidates) {
          rules.add(c.rule.id);
        }
      }
    }
    // Seek on the active index before joining incidents. An active membership
    // is already the latest join for that alert and rule.
    for (final ids in statePages(wanted.keys)) {
      var alert = 0;
      var rule = '';
      while (true) {
        final rows = await _query(
          tx,
          '''
WITH page AS MATERIALIZED (
  SELECT * FROM incident_alerts
  WHERE active AND alert_id=ANY(CAST(@ids AS bigint[]))
    AND (alert_id,rule_id)>(@alert,@rule)
  ORDER BY alert_id,rule_id LIMIT $statePageSize
)
SELECT m.*,i.tenant,i.group_digest,i.lock_key FROM page m JOIN incidents i ON i.id=m.incident_id
ORDER BY m.alert_id,m.rule_id''',
          {'ids': ids, 'alert': alert, 'rule': rule},
        );
        for (final row in rows) {
          visit(row);
          alert = row['alert_id'] as int;
          rule = row['rule_id'] as String;
          wanted[alert]!.remove(rule);
        }
        if (rows.length < statePageSize) break;
      }
    }
    // Probe each remaining candidate just once, independently of the number
    // of active membership pages (including rules removed since admission).
    final pairs = wanted.entries.expand(
      (e) => e.value.map((rule) => (e.key, rule)),
    );
    for (final page in statePages(pairs)) {
      final rows = await _query(
        tx,
        '''
SELECT m.*,i.tenant,i.group_digest,i.lock_key
FROM unnest(@ids::bigint[],@rules::text[]) w(id,rule)
CROSS JOIN LATERAL (
  SELECT * FROM incident_alerts WHERE alert_id=w.id AND rule_id=w.rule
  ORDER BY join_seq DESC LIMIT 1
) m JOIN incidents i ON i.id=m.incident_id''',
        {
          'ids': [for (final pair in page) pair.$1],
          'rules': [for (final pair in page) pair.$2],
        },
      );
      for (final row in rows) {
        visit(row);
      }
    }
  }

  Future<_IncidentBatch> _loadBatch(
    Transaction tx,
    List<AlertChange> changes,
    Set<int> locked,
  ) async {
    final batch = _IncidentBatch();
    final ids = <int>{};
    final byAlert = <int, Set<int>>{};
    await _readMemberships(
      tx,
      [for (final c in changes) GroupDiscovery.of(c)],
      (row) {
        final id = row['incident_id'] as int;
        _checkStale(locked, row['lock_key'] as int, id);
        ids.add(id);
        final m = _member(row);
        batch.remember(m);
        (byAlert[m.alert] ??= {}).add(id);
      },
    );
    final pairs = <(int, GroupAddress)>{};
    var slots = 0;
    for (final change in changes.whereType<AlertFired>()) {
      for (final c in change.candidates) {
        final group = IncidentWriter._address(change.event.tenant, c);
        _checkCandidate(locked, group);
        pairs.add((change.alertId, group));
        slots++;
      }
    }
    for (final page in statePages(pairs)) {
      final rows = await _query(
        tx,
        '''
SELECT w.alert_id AS requested,i.id AS destination,m.*
FROM json_to_recordset(@pairs::json) AS w(alert_id bigint,tenant text,rule_id text,digest text)
CROSS JOIN LATERAL (
  SELECT id FROM incidents WHERE tenant=w.tenant AND rule_id=w.rule_id AND group_digest=w.digest
    AND status='open' AND admission_open
  UNION
  (SELECT id FROM incidents WHERE tenant=w.tenant AND rule_id=w.rule_id AND group_digest=w.digest
     AND split_from_id IS NULL ORDER BY id DESC LIMIT 1)
) i LEFT JOIN incident_alerts m ON m.incident_id=i.id AND m.alert_id=w.alert_id''',
        {
          'pairs': jsonEncode([
            for (final (id, g) in page)
              {
                'alert_id': id,
                'tenant': g.tenant,
                'rule_id': g.ruleId,
                'digest': g.groupDigest,
              },
          ]),
        },
      );
      for (final row in rows) {
        final id = row['destination'] as int;
        ids.add(id);
        final alert = row['requested'] as int;
        (byAlert[alert] ??= {}).add(id);
        // Keep the same object in the active and latest indexes: a clear
        // changes the history used by a later re-fire in this very batch.
        if (row['incident_id'] != null &&
            !batch.members.containsKey((id, alert))) {
          batch.remember(_member(row));
        }
      }
    }
    for (final page in statePages(ids.toList()..sort())) {
      Future<List<_Row>> lock(bool probe) => _query(
        tx,
        '''SELECT * FROM incidents WHERE id = ANY(CAST(@ids AS bigint[]))
ORDER BY id FOR NO KEY UPDATE${probe ? ' NOWAIT' : ''}''',
        {'ids': page},
      );
      final rows = await (acquire?.call(lock) ?? lock(false));
      for (final row in rows) {
        batch.index(_loadIncident(row), ordinary: row['split_from_id'] == null);
      }
    }
    final hosts = <(int, String)>{};
    for (final m in batch.members.values) {
      if (m.host case final host? when m.left == null) {
        hosts.add((m.incident, host));
      }
    }
    for (final change in changes.whereType<AlertFired>()) {
      final relevant = byAlert[change.alertId];
      if (relevant == null) continue;
      for (final id in relevant) {
        if (batch.incidents[id]!.contribution(change.event) case final host?) {
          hosts.add((id, host));
        }
      }
    }
    for (final page in statePages(hosts)) {
      final rows = await _query(
        tx,
        '''SELECT h.* FROM incident_hosts h JOIN
        unnest(@ids::bigint[],@hosts::text[]) w(incident_id,host_key) USING(incident_id,host_key)''',
        {
          'ids': [for (final pair in page) pair.$1],
          'hosts': [for (final pair in page) pair.$2],
        },
      );
      for (final r in rows) {
        batch.hosts[(r['incident_id'] as int, r['host_key'] as String)] =
            r['members'] as int;
      }
    }
    // One possible open and join per candidate. Sequence gaps are not counts.
    for (var n = slots; n > 0; n -= statePageSize) {
      final rows = await _query(
        tx,
        '''SELECT nextval('incidents_id_seq') AS incident,
        nextval('incident_join_seq') AS seq FROM generate_series(1,@n::int)''',
        {'n': n.clamp(1, statePageSize)},
      );
      for (final row in rows) {
        batch.newIds.add(row['incident'] as int);
        batch.joins.add(row['seq'] as int);
      }
    }
    return batch;
  }

  Future<void> _writePages(
    Transaction tx,
    String sql,
    Iterable<_Row> rows,
  ) async {
    for (final page in writePages(rows)) {
      await beforeQuery();
      await session.db.unsafeExecute(
        sql,
        parameters: QueryParameters.named({'rows': page.data}),
        transaction: tx,
        timeoutInSeconds: 5,
      );
    }
  }

  Future<void> _flushMemberships(
    Transaction tx,
    _IncidentBatch b, {
    _Incident? moveDestination,
  }) async {
    // Release active slots before inserting their replacements.
    await _writePages(
      tx,
      _saveMembers,
      b.touched.where((m) => m.left != null).map(_memberRow),
    );
    final active = b.touched.where((m) => m.left == null).map(_memberRow);
    if (moveDestination == null) {
      await _writePages(tx, _saveMembers, active);
    } else {
      for (final page in writePages(active)) {
        final rows = await _query(tx, _saveMovedMembers, {'rows': page.data});
        if (rows.single['last_reorder_version'] case final int version) {
          moveDestination.memberReorderVersion = version;
        }
      }
    }
    await _writePages(
      tx,
      '''WITH incoming AS MATERIALIZED (
      SELECT * FROM json_populate_recordset(NULL::incident_hosts,@rows::json)
    ), removed AS (DELETE FROM incident_hosts h USING incoming x
      WHERE h.incident_id=x.incident_id AND h.host_key=x.host_key AND x.members=0)
    INSERT INTO incident_hosts SELECT * FROM incoming WHERE members>0
    ON CONFLICT(incident_id,host_key) DO UPDATE SET members=excluded.members''',
      b.moved.map(
        (k) => {'incident_id': k.$1, 'host_key': k.$2, 'members': b.hosts[k]},
      ),
    );
  }

  Future<void> _flush(Transaction tx, _IncidentBatch b) async {
    // End admissions before inserting their replacements.
    for (final opening in [false, true]) {
      await _writePages(
        tx,
        opening ? _insertIncidents : _updateIncidents,
        b.changed
            .where((i) => (i.opening != null) == opening)
            .map(_incidentRow),
      );
    }
    await _flushMemberships(tx, b);
    await _writePages(
      tx,
      '''INSERT INTO incident_links
      SELECT * FROM json_populate_recordset(NULL::incident_links,@rows::json) ON CONFLICT DO NOTHING''',
      b.links.map(
        (l) => {
          'predecessor_id': l.from,
          'successor_id': l.to,
          'reason': l.reason.wire,
          'created_at': b.time.toIso8601String(),
        },
      ),
    );
    if (b.entries.isNotEmpty) {
      final at = b.time.toIso8601String();
      await _writePages(
        tx,
        '''WITH written AS (
        INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind,cause_event_id,cause_raw_id)
        SELECT t,'incident',i,v,k,'pipeline',e,r FROM json_to_recordset(@rows::json)
          AS entry(t timestamptz,i bigint,v bigint,k text,e uuid,r uuid)
        RETURNING occurred_at,entity_id,entity_version,change_kind,cause_event_id)
      INSERT INTO incident_notification_intents(incident_id,kind,version,cause_event_id,created_at)
      SELECT entity_id,change_kind,entity_version,cause_event_id,occurred_at FROM written
      WHERE change_kind='threshold_crossed' ''',
        b.entries.map(
          (e) => {
            't': at,
            'i': e.id,
            'v': e.version,
            'k': e.kind,
            'e': e.change.event.eventId,
            'r': e.change.rawId,
          },
        ),
      );
    }
    for (final i in b.changed) {
      i.opening = null;
    }
    b.changed.clear();
    b.touched.clear();
    b.links.clear();
    b.moved.clear();
    b.entries.clear();
  }
}

_Row _incidentRow(_Incident i) => {
  'id': i.id,
  'status': i.status.wire,
  'version': i.version,
  'updated_at': i.updatedAt.toIso8601String(),
  'admission_open': i.admissionOpen,
  'admission_end': i.admissionEnd?.wire,
  'active_members': i.activeMembers,
  'distinct_hosts': i.distinctHosts,
  'observation_count': i.observations,
  'current_severity': currentSeverity(i.counts)?.name,
  'peak_severity': i.peak?.name,
  for (final s in severityOrder) 'active_${s.name}': i.counts[s] ?? 0,
  'resolved_seconds': i.resolvedAt?.seconds,
  'resolved_nanos': i.resolvedAt?.nanos,
  'reopened_seconds': i.reopenedAt?.seconds,
  'reopened_nanos': i.reopenedAt?.nanos,
  'prior_resolved_seconds': i.priorResolvedAt?.seconds,
  'prior_resolved_nanos': i.priorResolvedAt?.nanos,
  'member_reorder_version': i.memberReorderVersion,
  'crossed_seconds': i.crossedAt?.seconds,
  'crossed_nanos': i.crossedAt?.nanos,
  'crossed_version': i.crossedVersion,
  if (i.opening case final c?) ...{
    'tenant': i.group.tenant,
    'rule_id': i.group.ruleId,
    'team_id': c.rule.team,
    'group_digest': i.group.groupDigest,
    'lock_key': i.group.lockKey,
    'group_namespace': _displayText(c.key.namespace),
    'display_parts': [
      for (final p in c.key.parts)
        {
          'selector': _displayText(p.selector),
          'value': _displayText(p.value),
          'truncated': p.truncated,
          'digest': p.isDigest,
        },
    ],
    'opened_seconds': i.openedAt.seconds,
    'opened_nanos': i.openedAt.nanos,
    'snapshot_id': i.snapshotId,
    'threshold_unit': i.policy.threshold.unit.wire,
    'threshold_count': i.policy.threshold.count,
    'max_open_seconds': i.policy.maxOpenSeconds,
    'reopen_seconds': i.policy.reopenSeconds,
    'created_at': i.updatedAt.toIso8601String(),
    'host_selector': switch (i.policy.threshold.hostField?.path) {
      null => null,
      final path => encodeMatcherText(path),
    },
  },
};

_Row _memberRow(_Member m) => {
  'incident_id': m.incident,
  'alert_id': m.alert,
  'rule_id': m.rule,
  'active': m.left == null,
  'severity': m.severity.name,
  'host_key': m.host,
  'join_seq': m.sequence,
  'first_joined_seconds': m.first.seconds,
  'first_joined_nanos': m.first.nanos,
  'last_joined_seconds': m.last.seconds,
  'last_joined_nanos': m.last.nanos,
  'left_seconds': m.left?.seconds,
  'left_nanos': m.left?.nanos,
  'left_after_close': m.afterClose,
  'first_placement_version': m.firstPlacementVersion,
  'last_reorder_version': m.lastReorderVersion,
  'rejoined': m.rejoined,
  'departure_kind': m.departure?.name,
  'departure_incident_id': m.departureIncident,
};

const _insertIncidents = '''INSERT INTO incidents
  SELECT * FROM json_populate_recordset(NULL::incidents,@rows::json)''';
const _updateIncidents = '''UPDATE incidents i SET
  status=x.status,admission_open=x.admission_open,admission_end=x.admission_end,
  resolved_seconds=x.resolved_seconds,resolved_nanos=x.resolved_nanos,
  reopened_seconds=x.reopened_seconds,reopened_nanos=x.reopened_nanos,
  prior_resolved_seconds=x.prior_resolved_seconds,prior_resolved_nanos=x.prior_resolved_nanos,
  member_reorder_version=x.member_reorder_version,
  active_members=x.active_members,active_critical=x.active_critical,active_error=x.active_error,
  active_warning=x.active_warning,active_info=x.active_info,active_unknown=x.active_unknown,
  distinct_hosts=x.distinct_hosts,observation_count=x.observation_count,
  current_severity=x.current_severity,peak_severity=x.peak_severity,
  crossed_seconds=x.crossed_seconds,crossed_nanos=x.crossed_nanos,crossed_version=x.crossed_version,
  version=x.version,updated_at=x.updated_at
  FROM json_populate_recordset(NULL::incidents,@rows::json) x WHERE i.id=x.id''';
const _upsertMembers = '''INSERT INTO incident_alerts
  SELECT * FROM json_populate_recordset(NULL::incident_alerts,@rows::json)
  ON CONFLICT(incident_id,alert_id) DO UPDATE SET active=excluded.active,severity=excluded.severity,
    host_key=excluded.host_key,last_joined_seconds=excluded.last_joined_seconds,
    last_joined_nanos=excluded.last_joined_nanos,left_seconds=excluded.left_seconds,
    left_nanos=excluded.left_nanos,join_seq=excluded.join_seq,left_after_close=excluded.left_after_close,
    departure_kind=excluded.departure_kind,departure_incident_id=excluded.departure_incident_id''';

const _saveMembers = '''$_upsertMembers,
    last_reorder_version=excluded.last_reorder_version,rejoined=excluded.rejoined''';

// For a conflict the destination already has the member. Preserve its first
// placement and join, and report a reorder instead of classifying a new join.
const _saveMovedMembers =
    '''WITH moved AS (
  $_upsertMembers,last_reorder_version=excluded.first_placement_version,rejoined=true
  RETURNING last_reorder_version
) SELECT max(last_reorder_version) AS last_reorder_version FROM moved''';
