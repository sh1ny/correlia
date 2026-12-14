import 'dart:convert';
import 'dart:typed_data';

import 'package:serverpod/serverpod.dart';

import '../correlation/correlation_document.dart';
import '../correlation/correlation_policy.dart';
import '../correlation/group_key.dart';
import '../event/canonical_event.dart';
import '../event/cloud_event.dart';
import '../event/event_timestamp.dart';
import '../matcher/matcher_regex.dart';
import '../state/ordering_key.dart';
import '../state/write_pages.dart';
import 'incident_decider.dart';
import 'lock_key.dart';

part 'incident_batch.dart';
part 'incident_operator_writer.dart';
part 'incident_store.dart';

/// A correlation group address: (tenant, rule ID, group digest).
final class GroupAddress {
  /// Creates an address.
  GroupAddress(this.tenant, this.ruleId, this.groupDigest);

  /// The tenant of the group's alerts.
  final String tenant;

  /// The rule ID that scopes the group.
  final String ruleId;

  /// The group key digest.
  final String groupDigest;

  /// The group's advisory lock key (ADR 0039).
  late final int lockKey = groupLockKey(
    tenant: tenant,
    ruleId: ruleId,
    groupDigest: groupDigest,
  );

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
  CandidateGroup(this.rule, this.key, {required this.snapshotId});

  GroupAddress? _address;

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
/// An operator transaction runs one awaited action on its declared incident or
/// pair (ADR 0042). It locks groups, moved alerts, then existing incident rows,
/// each in canonical order. A second operator action, even on the same
/// incident, or a mix of operator and alert changes fails with `operator_scope`.
final class IncidentWriter {
  /// Creates a writer for one transaction.
  IncidentWriter(
    this.session, {
    required this.beforeQuery,
    this.onWait,
    this.acquire,
    this.lockHangGuardForTest,
  });

  /// Probes ordered incident locks under the caller's processing deadline.
  final Future<List<Map<String, Object?>>> Function(
    Future<List<Map<String, Object?>>> Function(bool),
  )?
  acquire;

  /// Replaces the short database and driver lock-wait limits in fixtures.
  final Duration? lockHangGuardForTest;

  /// Reports only waits for contended locks that were eventually acquired.
  final void Function(Duration)? onWait;

  late final _IncidentBatch _batch;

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

  /// The incident of this transaction's single operator action, once it starts.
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
    if (_alertWork || _operated != null) {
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
    bool groupLock = false,
  ]) async {
    await beforeQuery();
    if (lockHangGuardForTest case final guard? when groupLock) {
      final ms = guard.inMilliseconds;
      await session.db.unsafeSimpleExecute(
        "SET LOCAL statement_timeout='${ms}ms'; SET LOCAL lock_timeout='${ms}ms'",
        transaction: tx,
      );
    }
    final result = await session.db.unsafeQuery(
      sql,
      parameters: QueryParameters.named(parameters),
      transaction: tx,
      timeoutInSeconds: lockHangGuardForTest?.inSeconds ?? 5,
    );
    return [
      for (final row in result) row.toColumnMap(),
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
    final groups = {
      for (final alert in alerts)
        for (final candidate in alert.candidates)
          _address(alert.tenant, candidate),
    };
    final active = <int, Set<String>>{};
    await _readMemberships(tx, alerts, (row) {
      groups.add(_addressOf(row));
      if (row['active'] == true) {
        (active[row['alert_id'] as int] ??= {}).add(row['rule_id'] as String);
      }
    });
    // Count each alert/rule once per observation. A candidate already active
    // under that rule updates its membership rather than joining a second one.
    _plannedMemberships = 0;
    for (final alert in alerts) {
      final rules = active[alert.alertId];
      _plannedMemberships += alert.candidates.length;
      if (rules != null) {
        _plannedMemberships += rules.length;
        for (final candidate in alert.candidates) {
          if (rules.contains(candidate.rule.id)) _plannedMemberships--;
        }
      }
      if (_plannedMemberships >= 16384) break;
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

  int _plannedMemberships = 0;

  /// Takes every group lock of the transaction once, in ascending key order.
  ///
  /// A second call is a programming error: no group lock is taken after the
  /// first incident row lock. The writer accepts writes only once every lock
  /// is held; after a failed call it refuses them with `group_not_locked`.
  /// A pipeline caller uses [beforeWide] to reserve a turn before taking any
  /// lock for half the buckets or at least 16,384 planned memberships.
  Future<void> lockGroups(
    Transaction tx,
    Set<GroupAddress> groups, {
    Future<void> Function()? beforeWide,
  }) async {
    if (_lockAttempted) {
      throw StateError('lockGroups runs once per transaction');
    }
    _lockAttempted = true;
    final keys = {for (final group in groups) group.lockKey};
    final buckets = {for (final key in keys) (key >> 54) + 512}.toList()
      ..sort();
    if (buckets.length >= 512 || _plannedMemberships >= 16384) {
      await beforeWide?.call();
    }
    for (var start = 0; start < buckets.length;) {
      final end = start == 0
          ? 1
          : (start + statePageSize).clamp(0, buckets.length);
      final rows = await _query(
        tx,
        'SELECT correlia_lock_groups(@namespace, CAST(@buckets AS int[])) AS waited',
        {'namespace': 0x434f5252, 'buckets': buckets.sublist(start, end)},
        true,
      );
      final waited = rows.single['waited'] as int;
      if (waited > 0) onWait?.call(Duration(microseconds: waited));
      start = end;
    }
    _transaction = tx;
    _locked = keys;
  }

  /// Locks the existing incident rows [changes] can touch, once, in ascending
  /// ID order (`FOR NO KEY UPDATE`).
  ///
  /// Builds the transaction's ordered view after rechecking the exact groups.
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
    _batch = await _loadBatch(tx, batch, locked);
    _planned = Set.identity()..addAll(batch);
  }

  /// Applies one alert change: updates every active membership of the alert,
  /// then places the alert under each candidate rule where it has none.
  Future<IncidentChangeResult> apply(
    Transaction tx,
    AlertChange change, {
    required DateTime now,
  }) async => (await applyBatch(tx, [change], now: now)).single;

  /// Applies the prepared changes in order, writing each changed row once.
  ///
  /// [onEffect] receives the state at each ledger version, before later changes.
  Future<List<IncidentChangeResult>> applyBatch(
    Transaction tx,
    List<AlertChange> changes, {
    required DateTime now,
    void Function(IncidentEffect)? onEffect,
  }) async {
    _requireLocks(tx);
    _beginAlertWork();
    for (final change in changes) {
      if (!(_planned?.contains(change) ?? false)) {
        throw const IncidentWriteError('not_prepared');
      }
    }
    final results = [
      for (final change in changes) _batch.fold(change, now, onEffect),
    ];
    await _flush(tx, _batch);
    return results;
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
    void Function(OperatorIncidentEffect)? onEffect,
  }) => _operate(
    tx,
    incidentId,
    expectedVersion,
    actor,
    now,
    kind: 'closed',
    onEffect: onEffect,
    update: '''status = 'closed', admission_open = false,
admission_end = COALESCE(admission_end, 'close'), closed_at = @now,
closed_by = @actor''',
  );

  /// Appends private text on any incident status and advances its version.
  Future<OperatorOutcome> addNote(
    Transaction tx,
    int incidentId, {
    required int expectedVersion,
    required OperatorActor actor,
    required DateTime now,
    required String body,
  }) => _operate(
    tx,
    incidentId,
    expectedVersion,
    actor,
    now,
    kind: 'note_added',
    note: body,
  );

  Future<OperatorOutcome> _operate(
    Transaction tx,
    int incidentId,
    int expectedVersion,
    OperatorActor actor,
    DateTime now, {
    required String kind,
    String? update,
    String? note,
    void Function(OperatorIncidentEffect)? onEffect,
  }) async {
    if (actor.reference.isEmpty) {
      throw const IncidentWriteError('actor_required');
    }
    final locked = _requireLocks(tx);
    _beginOperatorAction(incidentId);
    final rows = await _query(
      tx,
      'SELECT status, version, lock_key FROM incidents WHERE id = @id FOR NO KEY UPDATE',
      {'id': incidentId},
    );
    if (rows.isEmpty) throw IncidentWriteError('not_found', incidentId);
    final row = rows.single;
    if (!locked.contains(row['lock_key'] as int)) {
      throw IncidentWriteError('group_not_locked', incidentId);
    }
    final status = IncidentStatus.parse(row['status'] as String);
    if (status == IncidentStatus.closed && note == null) {
      if (kind == 'closed') return OperatorOutcome.alreadyClosed;
      throw IncidentWriteError('incident_closed', incidentId);
    }
    if (row['version'] as int != expectedVersion) {
      throw IncidentWriteError('stale_version', incidentId);
    }
    final updated = await _query(
      tx,
      '''UPDATE incidents SET ${update == null ? '' : '$update, '}
version = version + 1, updated_at = @now WHERE id = @id
RETURNING ${onEffect == null ? 'version' : '*'}''',
      {
        'id': incidentId,
        'now': now,
        if (update?.contains('@actor') == true) 'actor': actor.reference,
      },
    );
    final version = updated.single['version'] as int;
    if (note != null) {
      await _query(
        tx,
        '''INSERT INTO incident_notes(incident_id,note_version,actor_ref,created_at,body)
VALUES (@id,@version,@actor,@now,@body)''',
        {
          'id': incidentId,
          'version': version,
          'actor': actor.reference,
          'now': now,
          'body': note,
        },
      );
    }
    final entry = await _operatorEntry(
      tx,
      incidentId,
      version,
      kind,
      now,
      actor,
    );
    if (onEffect != null) {
      final state = IncidentProjection._(
        _loadIncident(updated.single),
        kind,
        now,
      );
      onEffect(OperatorIncidentEffect(entry, state));
    }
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

  static GroupAddress _address(String tenant, CandidateGroup candidate) {
    final address = candidate._address;
    if (address != null && address.tenant == tenant) return address;
    return candidate._address = GroupAddress(
      tenant,
      candidate.rule.id,
      candidate.key.digest,
    );
  }

  Future<int> _operatorEntry(
    Transaction tx,
    int incidentId,
    int version,
    String kind,
    DateTime now,
    OperatorActor actor, {
    int? related,
  }) async =>
      (await _query(
            tx,
            '''INSERT INTO activity (occurred_at,entity_kind,entity_id,entity_version,
change_kind,actor_kind,actor_ref,related_incident_id)
VALUES (@now,'incident',@id,@version,@kind,'operator',@actor,@related)
RETURNING id''',
            {
              'now': now,
              'id': incidentId,
              'version': version,
              'kind': kind,
              'actor': actor.reference,
              'related': related,
            },
          )).single['id']
          as int;
}

/// [text] as stored for display: PostgreSQL text and `jsonb` cannot hold
/// NUL, so it becomes `%00`. The group digest and lock key keep the full
/// value.
String? _displayText(String? text) => text?.replaceAll('\u0000', '%00');
