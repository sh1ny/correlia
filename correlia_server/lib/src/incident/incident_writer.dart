import 'dart:convert';

import 'package:serverpod/serverpod.dart';

import '../correlation/correlation_document.dart';
import '../correlation/correlation_policy.dart';
import '../correlation/group_key.dart';
import '../event/canonical_event.dart';
import '../event/event_timestamp.dart';
import '../matcher/matcher_regex.dart';
import 'incident_decider.dart';
import 'lock_key.dart';

/// A correlation group address: (tenant, rule ID, group digest).
final class GroupAddress {
  /// Creates an address.
  const GroupAddress(this.tenant, this.ruleId, this.groupDigest);

  /// The tenant of the group's alerts.
  final String tenant;

  /// The rule ID that scopes the group.
  final String ruleId;

  /// The group key digest.
  final String groupDigest;

  /// The group's advisory lock key (ADR 0039).
  int get lockKey =>
      groupLockKey(tenant: tenant, ruleId: ruleId, groupDigest: groupDigest);

  @override
  bool operator ==(Object other) =>
      other is GroupAddress &&
      other.tenant == tenant &&
      other.ruleId == ruleId &&
      other.groupDigest == groupDigest;

  @override
  int get hashCode => Object.hash(tenant, ruleId, groupDigest);

  @override
  String toString() => 'GroupAddress($tenant, $ruleId, $groupDigest)';
}

/// A group a rule version selected for a firing alert.
final class CandidateGroup {
  /// Creates a candidate.
  const CandidateGroup(this.rule, this.key, {required this.snapshotId});

  /// The rule version that selected the group.
  final CorrelationRule rule;

  /// The selected group key.
  final CorrelationGroupKey key;

  /// The configuration snapshot that holds [rule].
  final String snapshotId;
}

/// One applied alert change for the incident writer.
///
/// The caller passes only alert outcomes `applied` or `repaired`, each event
/// ID at most once per committed transaction (ADR 0039, C7).
sealed class AlertChange {
  const AlertChange(this.alertId, this.event, this.rawId);

  /// The `alerts` row ID.
  final int alertId;

  /// The applied canonical event.
  final CanonicalEvent event;

  /// The raw delivery that carried [event].
  final String rawId;
}

/// An applied firing observation and the groups rule evaluation selected.
final class AlertFired extends AlertChange {
  /// Creates a firing change with an unmodifiable copy of [candidates], so
  /// the groups [IncidentWriter.prepare] planned are the ones applied.
  AlertFired(
    super.alertId,
    super.event,
    super.rawId, {
    required List<CandidateGroup> candidates,
  }) : candidates = List.unmodifiable(candidates);

  /// At most one group per rule.
  final List<CandidateGroup> candidates;
}

/// An applied recovery observation.
final class AlertCleared extends AlertChange {
  /// Creates a recovery change.
  const AlertCleared(super.alertId, super.event, super.rawId);
}

/// What group discovery needs about one alert of a batch, before its alert
/// row is locked or, for a first-seen alert, created.
final class GroupDiscovery {
  /// Creates a discovery input. A first-seen alert has no [alertId] and so no
  /// memberships to find.
  const GroupDiscovery({
    required this.tenant,
    this.alertId,
    this.candidates = const [],
  });

  /// The discovery input of an applied [change].
  factory GroupDiscovery.of(AlertChange change) => GroupDiscovery(
    tenant: change.event.tenant,
    alertId: change.alertId,
    candidates: switch (change) {
      AlertFired(:final candidates) => candidates,
      AlertCleared() => const [],
    },
  );

  /// The tenant of the alert's event.
  final String tenant;

  /// The `alerts` row ID, or null for an alert not yet stored.
  final int? alertId;

  /// The groups rule evaluation selected, at most one per rule.
  final List<CandidateGroup> candidates;
}

/// An operator identity from authentication.
final class OperatorActor {
  /// Creates an actor.
  const OperatorActor(this.reference);

  /// The operator's reference; it must not be empty.
  final String reference;
}

/// A refused incident write.
final class IncidentWriteError implements Exception {
  /// Creates an error with a stable [code].
  const IncidentWriteError(this.code, [this.incidentId]);

  /// One of `group_not_locked`, `lock_set_stale`, `stale_version`,
  /// `incident_closed`, `actor_required`, `not_found`, `operator_scope`,
  /// `wrong_transaction` or `not_prepared`.
  final String code;

  /// The incident concerned, when there is one.
  final int? incidentId;

  /// Whether the caller rolls back and retries with a new lock set.
  bool get retryable => code == 'lock_set_stale';

  @override
  String toString() => 'IncidentWriteError($code, $incidentId)';
}

/// The effect counts of one alert change.
final class IncidentChangeResult {
  int opened = 0;
  int joined = 0;
  int rejoined = 0;
  int reopened = 0;
  int shrunk = 0;
  int resolved = 0;
  int crossed = 0;
}

/// The outcome of an operator action.
enum OperatorOutcome { applied, alreadyClosed }

/// Writes incident state within the caller's transaction (ADR 0039).
///
/// Use one writer per transaction: [lockGroups] takes the transaction's whole
/// group lock set once, [prepare] locks the incident rows once, then the
/// caller applies the prepared changes in order. Every change to an incident
/// needs its group lock, and [apply] refuses a change [prepare] did not plan
/// with `not_prepared`.
///
/// An operator transaction acts on one incident only and applies no alert
/// change, so its single row lock keeps the ascending row order. A writer that
/// mixes the two, or acts on a second incident, fails with `operator_scope`.
final class IncidentWriter {
  /// Creates a writer for one transaction.
  IncidentWriter(this.session, {required this.beforeQuery});

  /// The session that owns the transaction.
  final Session session;

  /// Called before each statement: the caller's deadline and limits.
  final Future<void> Function() beforeQuery;

  Set<int>? _locked;

  /// The transaction that took [_locked]; its advisory locks are the only
  /// ones this writer can rely on.
  Transaction? _transaction;

  /// Whether [lockGroups] was called, whether or not it succeeded.
  bool _lockAttempted = false;

  /// Whether [prepare] was called, whether or not it succeeded.
  bool _prepareAttempted = false;

  /// The changes [prepare] locked the incident rows for, by identity; null
  /// until it succeeds.
  Set<AlertChange>? _planned;

  /// The incident of this transaction's operator actions, once one ran.
  int? _operated;

  /// Whether this transaction prepared or applied an alert change.
  bool _alertWork = false;

  void _beginAlertWork() {
    if (_operated case final id?) {
      throw IncidentWriteError('operator_scope', id);
    }
    _alertWork = true;
  }

  void _beginOperatorAction(int incidentId) {
    if (_alertWork || (_operated != null && _operated != incidentId)) {
      throw IncidentWriteError('operator_scope', incidentId);
    }
    _operated = incidentId;
  }

  /// The group lock keys this writer holds.
  Set<int> get lockedKeys => Set.unmodifiable(_locked ?? const <int>{});

  Future<List<Map<String, Object?>>> _query(
    Transaction tx,
    String sql, [
    Map<String, Object?> parameters = const {},
  ]) async {
    await beforeQuery();
    final result = await session.db.unsafeQuery(
      sql,
      parameters: QueryParameters.named(parameters),
      transaction: tx,
      timeoutInSeconds: 5,
    );
    return [
      for (final row in result) Map<String, Object?>.of(row.toColumnMap()),
    ];
  }

  /// The groups a transaction for [alerts] must lock: candidate groups, the
  /// groups of each stored alert's active memberships, and the group of its
  /// latest membership under each candidate rule.
  ///
  /// It runs before the alert rows are locked, so a membership can move before
  /// the lock; [prepare] repeats both lookups with the stored alert IDs and
  /// reports `lock_set_stale` when one needs a group outside the set.
  Future<Set<GroupAddress>> groupsFor(
    Transaction tx,
    List<GroupDiscovery> alerts,
  ) async {
    final groups = <GroupAddress>{};
    for (final alert in alerts) {
      final rules = <String>[];
      for (final candidate in alert.candidates) {
        groups.add(_address(alert.tenant, candidate));
        rules.add(candidate.rule.id);
      }
      final alertId = alert.alertId;
      if (alertId == null) continue;
      final rows = await _query(
        tx,
        '''SELECT i.tenant, i.rule_id, i.group_digest FROM incident_alerts m
JOIN incidents i ON i.id = m.incident_id
WHERE m.alert_id = @alert AND m.active
UNION
SELECT i.tenant, i.rule_id, i.group_digest FROM unnest(CAST(@rules AS text[])) r(rule_id)
CROSS JOIN LATERAL (
  SELECT m.incident_id FROM incident_alerts m
  WHERE m.alert_id = @alert AND m.rule_id = r.rule_id
  ORDER BY m.join_seq DESC LIMIT 1
) latest
JOIN incidents i ON i.id = latest.incident_id''',
        {'alert': alertId, 'rules': rules},
      );
      for (final row in rows) {
        groups.add(
          GroupAddress(
            row['tenant'] as String,
            row['rule_id'] as String,
            row['group_digest'] as String,
          ),
        );
      }
    }
    return groups;
  }

  /// The group of an existing incident, for an operator action.
  Future<GroupAddress> groupOf(Transaction tx, int incidentId) async {
    final rows = await _query(
      tx,
      'SELECT tenant, rule_id, group_digest FROM incidents WHERE id = @id',
      {'id': incidentId},
    );
    if (rows.isEmpty) throw IncidentWriteError('not_found', incidentId);
    final row = rows.single;
    return GroupAddress(
      row['tenant'] as String,
      row['rule_id'] as String,
      row['group_digest'] as String,
    );
  }

  /// Takes every group lock of the transaction once, in ascending key order.
  ///
  /// A second call is a programming error: no group lock is taken after the
  /// first incident row lock. The writer accepts writes only once every lock
  /// is held; after a failed call it refuses them with `group_not_locked`.
  Future<void> lockGroups(Transaction tx, Set<GroupAddress> groups) async {
    if (_lockAttempted) {
      throw StateError('lockGroups runs once per transaction');
    }
    _lockAttempted = true;
    final keys = {for (final group in groups) group.lockKey}.toList()..sort();
    for (final key in keys) {
      await _query(tx, 'SELECT pg_advisory_xact_lock(@key)', {'key': key});
    }
    _transaction = tx;
    _locked = keys.toSet();
  }

  /// Locks the existing incident rows [changes] can touch, once, in ascending
  /// ID order (`FOR NO KEY UPDATE`).
  ///
  /// This is a lock plan only; each change re-reads its view under the locks.
  /// A second call is a programming error: it could lock a lower row after a
  /// higher one. [apply] accepts only the changes listed here.
  Future<void> prepare(Transaction tx, List<AlertChange> changes) async {
    final locked = _requireLocks(tx);
    _beginAlertWork();
    if (_prepareAttempted) {
      throw StateError('prepare runs once per transaction');
    }
    _prepareAttempted = true;
    final batch = List<AlertChange>.unmodifiable(changes);
    final ids = <int>{};
    for (final change in batch) {
      final rules = <String>[];
      final groups = <GroupAddress>[];
      if (change case AlertFired(:final candidates)) {
        for (final candidate in candidates) {
          rules.add(candidate.rule.id);
          groups.add(_address(change.event.tenant, candidate));
        }
      }
      final rows = await _query(
        tx,
        '''SELECT m.incident_id AS id, i.lock_key FROM incident_alerts m
JOIN incidents i ON i.id = m.incident_id
WHERE m.alert_id = @alert AND m.active
UNION
SELECT latest.incident_id, i.lock_key FROM unnest(CAST(@rules AS text[])) r(rule_id)
CROSS JOIN LATERAL (
  SELECT m.incident_id FROM incident_alerts m
  WHERE m.alert_id = @alert AND m.rule_id = r.rule_id
  ORDER BY m.join_seq DESC LIMIT 1
) latest
JOIN incidents i ON i.id = latest.incident_id''',
        {'alert': change.alertId, 'rules': rules},
      );
      for (final row in rows) {
        _checkStale(locked, row['lock_key'] as int, row['id'] as int);
        ids.add(row['id'] as int);
      }
      for (final group in groups) {
        _checkCandidate(locked, group);
        final latest = await _query(
          tx,
          '''SELECT id FROM incidents
WHERE tenant = @tenant AND rule_id = @rule AND group_digest = @digest
  AND status = 'open' AND admission_open
UNION
(SELECT id FROM incidents
WHERE tenant = @tenant AND rule_id = @rule AND group_digest = @digest
ORDER BY id DESC LIMIT 1)''',
          _groupParameters(group),
        );
        ids.addAll(latest.map((row) => row['id'] as int));
      }
    }
    final ordered = ids.toList()..sort();
    if (ordered.isNotEmpty) {
      await _query(
        tx,
        '''SELECT id FROM incidents WHERE id = ANY(CAST(@ids AS bigint[]))
ORDER BY id FOR NO KEY UPDATE''',
        {'ids': ordered},
      );
    }
    _planned = Set.identity()..addAll(batch);
  }

  /// Applies one alert change: updates every active membership of the alert,
  /// then places the alert under each candidate rule where it has none.
  Future<IncidentChangeResult> apply(
    Transaction tx,
    AlertChange change, {
    required DateTime now,
  }) async {
    final locked = _requireLocks(tx);
    _beginAlertWork();
    if (!(_planned?.contains(change) ?? false)) {
      throw const IncidentWriteError('not_prepared');
    }
    final result = IncidentChangeResult();
    final memberships = await _activeMemberships(tx, change.alertId, locked);
    switch (change) {
      case AlertCleared():
        for (final membership in memberships) {
          await _leave(tx, change, membership, now, result);
        }
      case AlertFired(:final candidates):
        final activeRules = {for (final m in memberships) m.ruleId};
        for (final membership in memberships) {
          await _repeat(tx, change, membership, now, result);
        }
        for (final candidate in candidates) {
          if (activeRules.contains(candidate.rule.id)) continue;
          await _place(tx, change, candidate, locked, now, result);
        }
    }
    return result;
  }

  // Operator actions.

  /// Records [actor] as the owner of an `open` or `resolved` incident.
  Future<OperatorOutcome> acknowledge(
    Transaction tx,
    int incidentId, {
    required int expectedVersion,
    required OperatorActor actor,
    required DateTime now,
  }) => _operate(
    tx,
    incidentId,
    expectedVersion,
    actor,
    now,
    kind: 'acknowledged',
    update: '''owner_ref = @actor, acknowledged_by = @actor,
acknowledged_at = @now''',
  );

  /// Clears the owner of an `open` or `resolved` incident.
  Future<OperatorOutcome> unacknowledge(
    Transaction tx,
    int incidentId, {
    required int expectedVersion,
    required OperatorActor actor,
    required DateTime now,
  }) => _operate(
    tx,
    incidentId,
    expectedVersion,
    actor,
    now,
    kind: 'unacknowledged',
    update: 'owner_ref = NULL, acknowledged_by = NULL, acknowledged_at = NULL',
  );

  /// Closes an `open` or `resolved` incident and ends its admission.
  ///
  /// Still-firing members stay active members of the closed incident.
  Future<OperatorOutcome> close(
    Transaction tx,
    int incidentId, {
    required int expectedVersion,
    required OperatorActor actor,
    required DateTime now,
  }) => _operate(
    tx,
    incidentId,
    expectedVersion,
    actor,
    now,
    kind: 'closed',
    update: '''status = 'closed', admission_open = false,
admission_end = COALESCE(admission_end, 'close'), closed_at = @now,
closed_by = @actor''',
  );

  Future<OperatorOutcome> _operate(
    Transaction tx,
    int incidentId,
    int expectedVersion,
    OperatorActor actor,
    DateTime now, {
    required String kind,
    required String update,
  }) async {
    if (actor.reference.isEmpty) {
      throw const IncidentWriteError('actor_required');
    }
    final locked = _requireLocks(tx);
    _beginOperatorAction(incidentId);
    final rows = await _query(
      tx,
      'SELECT status, version, lock_key FROM incidents WHERE id = @id',
      {'id': incidentId},
    );
    if (rows.isEmpty) throw IncidentWriteError('not_found', incidentId);
    final row = rows.single;
    if (!locked.contains(row['lock_key'] as int)) {
      throw IncidentWriteError('group_not_locked', incidentId);
    }
    final status = IncidentStatus.parse(row['status'] as String);
    if (status == IncidentStatus.closed) {
      if (kind == 'closed') return OperatorOutcome.alreadyClosed;
      throw IncidentWriteError('incident_closed', incidentId);
    }
    if (row['version'] as int != expectedVersion) {
      throw IncidentWriteError('stale_version', incidentId);
    }
    final updated = await _query(
      tx,
      '''UPDATE incidents SET $update, version = version + 1, updated_at = @now
WHERE id = @id RETURNING version''',
      {
        'id': incidentId,
        'now': now,
        if (update.contains('@actor')) 'actor': actor.reference,
      },
    );
    await _entry(
      tx,
      incidentId,
      updated.single['version'] as int,
      kind,
      now,
      actor: actor,
    );
    return OperatorOutcome.applied;
  }

  // Pipeline effects.

  /// The lock keys held by [tx]; any other transaction holds none of them.
  Set<int> _requireLocks(Transaction tx) {
    final locked = _locked;
    if (locked == null) {
      throw const IncidentWriteError('group_not_locked');
    }
    if (!identical(tx, _transaction)) {
      throw const IncidentWriteError('wrong_transaction');
    }
    return locked;
  }

  void _checkStale(Set<int> locked, int lockKey, int incidentId) {
    if (!locked.contains(lockKey)) {
      throw IncidentWriteError('lock_set_stale', incidentId);
    }
  }

  void _checkCandidate(Set<int> locked, GroupAddress group) {
    if (!locked.contains(group.lockKey)) {
      throw const IncidentWriteError('group_not_locked');
    }
  }

  static GroupAddress _address(String tenant, CandidateGroup candidate) =>
      GroupAddress(tenant, candidate.rule.id, candidate.key.digest);

  static Map<String, Object?> _groupParameters(GroupAddress group) => {
    'tenant': group.tenant,
    'rule': group.ruleId,
    'digest': group.groupDigest,
  };

  Future<List<_Membership>> _activeMemberships(
    Transaction tx,
    int alertId,
    Set<int> locked,
  ) async {
    final rows = await _query(
      tx,
      '''SELECT m.incident_id, m.rule_id, m.severity, m.host_key, i.lock_key
FROM incident_alerts m JOIN incidents i ON i.id = m.incident_id
WHERE m.alert_id = @alert AND m.active ORDER BY m.incident_id''',
      {'alert': alertId},
    );
    return [
      for (final row in rows)
        if (locked.contains(row['lock_key'] as int))
          _Membership(
            row['incident_id'] as int,
            row['rule_id'] as String,
            _severity(row['severity'] as String),
            row['host_key'] as String?,
          )
        else
          throw IncidentWriteError(
            'lock_set_stale',
            row['incident_id'] as int,
          ),
    ];
  }

  Future<_Incident> _incident(Transaction tx, int id) async {
    final rows = await _query(tx, 'SELECT * FROM incidents WHERE id = @id', {
      'id': id,
    });
    return _Incident.fromRow(rows.single);
  }

  Future<_Incident?> _incidentWhere(
    Transaction tx,
    String where,
    Map<String, Object?> parameters,
  ) async {
    final rows = await _query(
      tx,
      'SELECT * FROM incidents WHERE $where',
      parameters,
    );
    return rows.isEmpty ? null : _Incident.fromRow(rows.single);
  }

  Future<void> _repeat(
    Transaction tx,
    AlertFired change,
    _Membership membership,
    DateTime now,
    IncidentChangeResult result,
  ) async {
    final incident = await _incident(tx, membership.incidentId);
    final event = change.event;
    final hostKey = _hostKey(incident, event);
    if (hostKey != membership.hostKey) {
      await _moveHost(tx, incident.id, membership.hostKey, hostKey);
      await _query(
        tx,
        '''UPDATE incident_alerts SET host_key = @host
WHERE incident_id = @incident AND alert_id = @alert''',
        {'host': hostKey, 'incident': incident.id, 'alert': change.alertId},
      );
    }
    if (incident.status == IncidentStatus.open) {
      await _query(
        tx,
        '''UPDATE incidents SET observation_count = observation_count + 1
WHERE id = @id''',
        {'id': incident.id},
      );
    }
    if (event.severity != membership.severity) {
      await _query(
        tx,
        '''UPDATE incident_alerts SET severity = @severity
WHERE incident_id = @incident AND alert_id = @alert''',
        {
          'severity': event.severity.name,
          'incident': incident.id,
          'alert': change.alertId,
        },
      );
      await _moveSeverity(tx, incident.id, membership.severity, event.severity);
      await _visible(tx, incident.id, 'severity_changed', now, change);
    }
    await _maybeCross(tx, incident.id, change, now, result);
  }

  Future<void> _leave(
    Transaction tx,
    AlertCleared change,
    _Membership membership,
    DateTime now,
    IncidentChangeResult result,
  ) async {
    final incident = await _incident(tx, membership.incidentId);
    final observed = change.event.observedAt;
    final closed = incident.status == IncidentStatus.closed;
    await _query(
      tx,
      '''UPDATE incident_alerts SET active = false, left_seconds = @s,
left_nanos = @n, left_after_close = @closed
WHERE incident_id = @incident AND alert_id = @alert''',
      {
        's': observed.seconds,
        'n': observed.nanos,
        'closed': closed,
        'incident': incident.id,
        'alert': change.alertId,
      },
    );
    await _moveHost(tx, incident.id, membership.hostKey, null);
    final remaining = await _query(
      tx,
      '''UPDATE incidents SET active_members = active_members - 1,
${_severityColumn(membership.severity)} = ${_severityColumn(membership.severity)} - 1
WHERE id = @id RETURNING active_members''',
      {'id': incident.id},
    );
    await _refreshCurrent(tx, incident.id);
    result.shrunk++;
    if (!closed && remaining.single['active_members'] as int == 0) {
      await _query(
        tx,
        '''UPDATE incidents SET status = 'resolved', resolved_seconds = @s,
resolved_nanos = @n WHERE id = @id''',
        {'id': incident.id, 's': observed.seconds, 'n': observed.nanos},
      );
      await _visible(tx, incident.id, 'resolved', now, change);
      result.resolved++;
    } else {
      await _visible(tx, incident.id, 'member_left', now, change);
    }
  }

  Future<void> _place(
    Transaction tx,
    AlertFired change,
    CandidateGroup candidate,
    Set<int> locked,
    DateTime now,
    IncidentChangeResult result,
  ) async {
    final group = _address(change.event.tenant, candidate);
    _checkCandidate(locked, group);
    final latestRows = await _query(
      tx,
      '''SELECT incident_id, left_after_close FROM incident_alerts
WHERE alert_id = @alert AND rule_id = @rule ORDER BY join_seq DESC LIMIT 1''',
      {'alert': change.alertId, 'rule': candidate.rule.id},
    );
    LatestMembership? latestMembership;
    if (latestRows.isNotEmpty) {
      final incident = await _incident(
        tx,
        latestRows.single['incident_id'] as int,
      );
      _checkStale(locked, incident.lockKey, incident.id);
      latestMembership = LatestMembership(
        incident: incident.facts,
        leftAfterClose: latestRows.single['left_after_close'] as bool,
      );
    }
    final groupWhere =
        'tenant = @tenant AND rule_id = @rule AND group_digest = @digest';
    final admitting = await _incidentWhere(
      tx,
      "$groupWhere AND status = 'open' AND admission_open",
      _groupParameters(group),
    );
    final latest = admitting != null
        ? null
        : await _incidentWhere(
            tx,
            '$groupWhere ORDER BY id DESC LIMIT 1',
            _groupParameters(group),
          );
    final placement = decidePlacement(
      CandidateView(
        latestMembership: latestMembership,
        admitting: admitting?.facts,
        latest: latest?.facts,
        formerInAdmitting:
            admitting != null && await _hasRow(tx, admitting.id, change),
        formerInLatest: latest != null && await _hasRow(tx, latest.id, change),
      ),
      change.event.observedAt,
    );
    final int destination;
    switch (placement) {
      case RejoinLatest(:final incidentId):
        destination = incidentId;
        await _enter(tx, change, incidentId, former: true);
        await _visible(tx, incidentId, 'member_rejoined', now, change);
        result.rejoined++;
      case JoinAdmitting(:final incidentId, :final former):
        destination = incidentId;
        await _enter(tx, change, incidentId, former: former);
        await _visible(
          tx,
          incidentId,
          former ? 'member_rejoined' : 'member_joined',
          now,
          change,
        );
        former ? result.rejoined++ : result.joined++;
      case Reopen(:final incidentId, :final former):
        destination = incidentId;
        await _query(
          tx,
          '''UPDATE incidents SET status = 'open', resolved_seconds = NULL,
resolved_nanos = NULL WHERE id = @id''',
          {'id': incidentId},
        );
        await _enter(tx, change, incidentId, former: former);
        await _visible(tx, incidentId, 'reopened', now, change);
        result.reopened++;
      case OpenNew(:final endAdmissionOf, :final link):
        if (endAdmissionOf != null) {
          await _query(
            tx,
            '''UPDATE incidents SET admission_open = false, admission_end = 'cap'
WHERE id = @id''',
            {'id': endAdmissionOf},
          );
          await _visible(tx, endAdmissionOf, 'admission_ended', now, change);
        }
        destination = await _open(tx, change, candidate, group, now);
        if (link != null) {
          await _link(tx, link.predecessor, destination, link.reason, now);
        }
        await _enter(tx, change, destination, former: false);
        await _entry(tx, destination, 1, 'opened', now, change: change);
        result.opened++;
    }
    if (placement.closedLink case final closed?) {
      await _link(tx, closed, destination, LinkReason.closed, now);
    }
    await _maybeCross(tx, destination, change, now, result);
  }

  Future<bool> _hasRow(
    Transaction tx,
    int incidentId,
    AlertChange change,
  ) async => (await _query(
    tx,
    '''SELECT 1 FROM incident_alerts
WHERE incident_id = @incident AND alert_id = @alert''',
    {'incident': incidentId, 'alert': change.alertId},
  )).isNotEmpty;

  Future<int> _open(
    Transaction tx,
    AlertFired change,
    CandidateGroup candidate,
    GroupAddress group,
    DateTime now,
  ) async {
    final rule = candidate.rule;
    final observed = change.event.observedAt;
    final rows = await _query(
      tx,
      '''INSERT INTO incidents (tenant, rule_id, group_digest, lock_key,
group_namespace, display_parts, status, admission_open, opened_seconds,
opened_nanos, snapshot_id, threshold_unit, threshold_count, host_selector,
max_open_seconds, reopen_seconds, version, created_at, updated_at)
VALUES (@tenant, @rule, @digest, @lock, @namespace, CAST(@parts AS jsonb),
'open', true, @s, @n, @snapshot, @unit, @count, @host, @cap, @reopen, 1,
@now, @now) RETURNING id''',
      {
        ..._groupParameters(group),
        'lock': group.lockKey,
        'namespace': _displayText(candidate.key.namespace),
        'parts': jsonEncode([
          for (final part in candidate.key.parts)
            {
              'selector': _displayText(part.selector),
              'value': _displayText(part.value),
              'truncated': part.truncated,
              'digest': part.isDigest,
            },
        ]),
        's': observed.seconds,
        'n': observed.nanos,
        'snapshot': candidate.snapshotId,
        'unit': rule.threshold.unit.wire,
        'count': rule.threshold.count,
        'host': switch (rule.threshold.hostField?.path) {
          null => null,
          final path => encodeMatcherText(path),
        },
        'cap': rule.maxOpenSeconds,
        'reopen': rule.reopenSeconds,
        'now': now,
      },
    );
    return rows.single['id'] as int;
  }

  /// Makes the alert an active member: reactivates its row when [former],
  /// else inserts one. Updates counters and counts the observation.
  Future<void> _enter(
    Transaction tx,
    AlertFired change,
    int incidentId, {
    required bool former,
  }) async {
    final incident = await _incident(tx, incidentId);
    final event = change.event;
    final observed = event.observedAt;
    final hostKey = _hostKey(incident, event);
    final parameters = {
      'incident': incidentId,
      'alert': change.alertId,
      'severity': event.severity.name,
      'host': hostKey,
      's': observed.seconds,
      'n': observed.nanos,
    };
    if (former) {
      await _query(
        tx,
        '''UPDATE incident_alerts SET active = true, severity = @severity,
host_key = @host, last_joined_seconds = @s, last_joined_nanos = @n,
left_seconds = NULL, left_nanos = NULL, left_after_close = false,
join_seq = nextval('incident_join_seq')
WHERE incident_id = @incident AND alert_id = @alert''',
        parameters,
      );
    } else {
      await _query(
        tx,
        '''INSERT INTO incident_alerts (incident_id, alert_id, rule_id, active,
severity, host_key, first_joined_seconds, first_joined_nanos,
last_joined_seconds, last_joined_nanos, join_seq)
VALUES (@incident, @alert, @rule, true, @severity, @host, @s, @n, @s, @n,
nextval('incident_join_seq'))''',
        {...parameters, 'rule': incident.ruleId},
      );
    }
    await _moveHost(tx, incidentId, null, hostKey);
    final column = _severityColumn(event.severity);
    await _query(
      tx,
      '''UPDATE incidents SET active_members = active_members + 1,
$column = $column + 1, observation_count = observation_count + 1,
peak_severity = @peak WHERE id = @id''',
      {
        'id': incidentId,
        'peak': higherSeverity(incident.peak, event.severity)!.name,
      },
    );
    await _refreshCurrent(tx, incidentId);
  }

  /// The member's host contribution: a hex digest of the host value, so a
  /// NUL in the value never reaches the database.
  String? _hostKey(_Incident incident, CanonicalEvent event) =>
      incident.threshold.unit == ThresholdUnit.distinctHosts
      ? incident.threshold
            .contribution(event, activeMember: true, applied: true)
            ?.key
      : null;

  Future<void> _moveHost(
    Transaction tx,
    int incidentId,
    String? from,
    String? to,
  ) async {
    if (from == to) return;
    if (from != null) {
      final left = await _query(
        tx,
        '''UPDATE incident_hosts SET members = members - 1
WHERE incident_id = @id AND host_key = @host AND members > 1
RETURNING members''',
        {'id': incidentId, 'host': from},
      );
      if (left.isEmpty) {
        await _query(
          tx,
          '''DELETE FROM incident_hosts WHERE incident_id = @id
AND host_key = @host''',
          {'id': incidentId, 'host': from},
        );
        await _query(
          tx,
          'UPDATE incidents SET distinct_hosts = distinct_hosts - 1 WHERE id = @id',
          {'id': incidentId},
        );
      }
    }
    if (to != null) {
      final added = await _query(
        tx,
        '''INSERT INTO incident_hosts (incident_id, host_key, members)
VALUES (@id, @host, 1)
ON CONFLICT (incident_id, host_key) DO UPDATE
SET members = incident_hosts.members + 1 RETURNING members''',
        {'id': incidentId, 'host': to},
      );
      if (added.single['members'] as int == 1) {
        await _query(
          tx,
          'UPDATE incidents SET distinct_hosts = distinct_hosts + 1 WHERE id = @id',
          {'id': incidentId},
        );
      }
    }
  }

  Future<void> _moveSeverity(
    Transaction tx,
    int incidentId,
    EventSeverity from,
    EventSeverity to,
  ) async {
    final rows = await _query(
      tx,
      'SELECT peak_severity FROM incidents WHERE id = @id',
      {'id': incidentId},
    );
    final peak = higherSeverity(
      _optionalSeverity(rows.single['peak_severity'] as String?),
      to,
    );
    await _query(
      tx,
      '''UPDATE incidents SET ${_severityColumn(from)} = ${_severityColumn(from)} - 1,
${_severityColumn(to)} = ${_severityColumn(to)} + 1, peak_severity = @peak
WHERE id = @id''',
      {'id': incidentId, 'peak': peak!.name},
    );
    await _refreshCurrent(tx, incidentId);
  }

  Future<void> _refreshCurrent(Transaction tx, int incidentId) => _query(
    tx,
    '''UPDATE incidents SET current_severity = CASE
WHEN active_critical > 0 THEN 'critical' WHEN active_error > 0 THEN 'error'
WHEN active_warning > 0 THEN 'warning' WHEN active_info > 0 THEN 'info'
WHEN active_unknown > 0 THEN 'unknown' END WHERE id = @id''',
    {'id': incidentId},
  );

  Future<void> _maybeCross(
    Transaction tx,
    int incidentId,
    AlertFired change,
    DateTime now,
    IncidentChangeResult result,
  ) async {
    final incident = await _incident(tx, incidentId);
    final count = switch (incident.threshold.unit) {
      ThresholdUnit.distinctActiveAlerts => incident.activeMembers,
      ThresholdUnit.distinctHosts => incident.distinctHosts,
      ThresholdUnit.observations => incident.observationCount,
    };
    if (!crossesNow(
      status: incident.status,
      crossed: incident.crossed,
      count: count,
      threshold: incident.threshold.count,
    )) {
      return;
    }
    final observed = change.event.observedAt;
    final version = incident.version + 1;
    await _query(
      tx,
      '''UPDATE incidents SET crossed_seconds = @s, crossed_nanos = @n,
crossed_version = @version, version = @version, updated_at = @now
WHERE id = @id''',
      {
        'id': incidentId,
        's': observed.seconds,
        'n': observed.nanos,
        'version': version,
        'now': now,
      },
    );
    await _entry(
      tx,
      incidentId,
      version,
      'threshold_crossed',
      now,
      change: change,
    );
    result.crossed++;
  }

  Future<void> _link(
    Transaction tx,
    int predecessor,
    int successor,
    LinkReason reason,
    DateTime now,
  ) => _query(
    tx,
    '''INSERT INTO incident_links (predecessor_id, successor_id, reason, created_at)
VALUES (@p, @s, @reason, @now) ON CONFLICT DO NOTHING''',
    {'p': predecessor, 's': successor, 'reason': reason.wire, 'now': now},
  );

  /// Raises the version by one and writes one entry for a visible effect.
  Future<void> _visible(
    Transaction tx,
    int incidentId,
    String kind,
    DateTime now,
    AlertChange change,
  ) async {
    final rows = await _query(
      tx,
      '''UPDATE incidents SET version = version + 1, updated_at = @now
WHERE id = @id RETURNING version''',
      {'id': incidentId, 'now': now},
    );
    await _entry(
      tx,
      incidentId,
      rows.single['version'] as int,
      kind,
      now,
      change: change,
    );
  }

  Future<void> _entry(
    Transaction tx,
    int incidentId,
    int version,
    String kind,
    DateTime now, {
    AlertChange? change,
    OperatorActor? actor,
  }) => _query(
    tx,
    '''INSERT INTO activity (occurred_at, entity_kind, entity_id,
entity_version, change_kind, actor_kind, actor_ref, cause_event_id,
cause_raw_id)
VALUES (@now, 'incident', @id, @version, @kind, @actor_kind, @actor,
CAST(@event AS uuid), CAST(@raw AS uuid))''',
    {
      'now': now,
      'id': incidentId,
      'version': version,
      'kind': kind,
      'actor_kind': actor == null ? 'pipeline' : 'operator',
      'actor': actor?.reference,
      'event': change?.event.eventId,
      'raw': change?.rawId,
    },
  );
}

String _severityColumn(EventSeverity severity) => 'active_${severity.name}';

EventSeverity _severity(String name) => EventSeverity.values.byName(name);

EventSeverity? _optionalSeverity(String? name) =>
    name == null ? null : _severity(name);

final class _Membership {
  const _Membership(this.incidentId, this.ruleId, this.severity, this.hostKey);
  final int incidentId;
  final String ruleId;
  final EventSeverity severity;
  final String? hostKey;
}

final class _Incident {
  _Incident._(Map<String, Object?> row, this.threshold)
    : id = row['id'] as int,
      ruleId = row['rule_id'] as String,
      lockKey = row['lock_key'] as int,
      status = IncidentStatus.parse(row['status'] as String),
      activeMembers = row['active_members'] as int,
      distinctHosts = row['distinct_hosts'] as int,
      observationCount = row['observation_count'] as int,
      crossed = row['crossed_version'] != null,
      version = row['version'] as int,
      peak = _optionalSeverity(row['peak_severity'] as String?),
      admissionOpen = row['admission_open'] as bool,
      admissionEnd = AdmissionEnd.parse(row['admission_end'] as String?),
      openedAt = EventTimestamp.fromParts(
        row['opened_seconds'] as int,
        row['opened_nanos'] as int,
      ),
      resolvedAt = row['resolved_seconds'] == null
          ? null
          : EventTimestamp.fromParts(
              row['resolved_seconds'] as int,
              row['resolved_nanos'] as int,
            ),
      maxOpenSeconds = row['max_open_seconds'] as int?,
      reopenSeconds = row['reopen_seconds'] as int;

  /// Decodes an `incidents` row; the row itself is not kept.
  factory _Incident.fromRow(Map<String, Object?> row) => _Incident._(
    row,
    CorrelationThreshold(
      row['threshold_count'] as int,
      ThresholdUnit.values.firstWhere(
        (unit) => unit.wire == row['threshold_unit'],
      ),
      hostField: switch (row['host_selector'] as String?) {
        null => null,
        final path => GroupSelector.parse(decodeMatcherText(path)),
      },
    ),
  );

  final int id;
  final String ruleId;
  final int lockKey;
  final IncidentStatus status;
  final int activeMembers;
  final int distinctHosts;
  final int observationCount;
  final bool crossed;
  final int version;
  final EventSeverity? peak;
  final bool admissionOpen;
  final AdmissionEnd? admissionEnd;
  final EventTimestamp openedAt;
  final EventTimestamp? resolvedAt;
  final int? maxOpenSeconds;
  final int reopenSeconds;
  final CorrelationThreshold threshold;

  IncidentFacts get facts => IncidentFacts(
    id: id,
    status: status,
    admissionOpen: admissionOpen,
    admissionEnd: admissionEnd,
    openedAt: openedAt,
    resolvedAt: resolvedAt,
    policy: IncidentPolicy(
      threshold: threshold,
      maxOpenSeconds: maxOpenSeconds,
      reopenSeconds: reopenSeconds,
    ),
  );
}

/// [text] as stored for display: PostgreSQL text and `jsonb` cannot hold
/// NUL, so it becomes `%00`. The group digest and lock key keep the full
/// value.
String? _displayText(String? text) => text?.replaceAll('\u0000', '%00');
