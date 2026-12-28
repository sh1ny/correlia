import 'package:serverpod/serverpod.dart';

import '../event/canonical_event.dart';
import '../event/event_timestamp.dart';
import 'ordering_key.dart';
import 'transition.dart';
import 'write_pages.dart';

/// Evidence for one alert decision or lock-only webhook retention check.
final class StateInput {
  const StateInput(
    this.event, {
    required this.duplicate,
    this.reconcile = false,
    this.eligibility = StreamEligibility.ready,
  });
  final CanonicalEvent event;
  final bool duplicate;
  final bool reconcile;
  final StreamEligibility eligibility;
}

DateTime _date(EventTimestamp value) => DateTime.fromMicrosecondsSinceEpoch(
  value.seconds * 1000000 + value.nanos ~/ 1000,
  isUtc: true,
);
EventTimestamp _timestamp(DateTime value) =>
    EventTimestamp.parse(value.toUtc().toIso8601String());

Observation _observation(CanonicalEvent event, Duration skew) {
  String? generator;
  for (final link in event.links) {
    if (link.relation == 'generator') {
      // Keep the canonical href unchanged; PostgreSQL text cannot hold NUL.
      generator = link.href.replaceAll('\u0000', '%00');
      break;
    }
  }
  return Observation(
    status: event.status,
    severity: event.severity,
    summary: event.summary,
    sourceInstance: event.observer.sourceInstance,
    firingSince: event.startsAt == null ? null : _date(event.startsAt!),
    generatorUrl: generator,
    orderingKey: OrderingKey.fromSource(
      sourceTime: event.sourceTime!,
      observedAt: event.observedAt,
      eventId: event.eventId,
      skewAllowance: skew,
    ),
  );
}

/// The team key that the winning [event] gives its alert.
///
/// PostgreSQL text cannot hold NUL, and no team key contains one.
String? _teamKey(CanonicalEvent? event) {
  final team = event?.labels['team'];
  return team == null || team.contains('\u0000') ? null : team;
}

typedef _Row = Map<String, Object?>;
typedef _Item = ({StateInput input, Observation observation});

/// Input order is fixed before either read of the alert fence.
final class AlertBatch {
  AlertBatch._(List<StateInput> inputs, Duration skew) {
    for (final input in inputs) {
      (groups[input.event.fingerprint] ??= []).add((
        input: input,
        observation: _observation(input.event, skew),
      ));
    }
    fingerprints = groups.keys.toList()..sort();
    for (final group in groups.values) {
      group.sort((a, b) {
        if (a.input.duplicate != b.input.duplicate) {
          return a.input.duplicate ? 1 : -1;
        }
        return a.observation.orderingKey.compareTo(b.observation.orderingKey);
      });
    }
  }
  final groups = <String, List<_Item>>{};
  late final List<String> fingerprints;
}

/// Decisions in fingerprint and ordering-key order, including lock-only inputs.
final class AlertPlan {
  final outcomes = <CanonicalEvent, StreamDecision>{};
  final ids = <String, int>{};
  final active = <String>{};
  final _updates = <_Row>[];
  final _entries = <_Row>[];
}

/// Acquires ordered alert rows and applies the same fold to both reads.
/// A forecast owns no writes: only the locked fold may advance a fence,
/// supply the definitive alert IDs or append activity.
final class AlertStateService {
  const AlertStateService(
    this.session, {
    required this.skewAllowance,
    required this.beforeQuery,
    this.acquire,
  });
  final Session session;
  final Duration skewAllowance;
  final Future<void> Function() beforeQuery;
  final Future<DatabaseResult> Function(
    Future<DatabaseResult> Function(bool probe),
  )?
  acquire;

  AlertBatch order(List<StateInput> inputs) =>
      AlertBatch._(inputs, skewAllowance);

  Future<Map<CanonicalEvent, StreamDecision>> apply(
    Transaction tx,
    List<StateInput> inputs, {
    required String rawId,
    required DateTime now,
  }) async {
    final plan = await locked(tx, order(inputs), now);
    await write(tx, plan, rawId, now);
    return plan.outcomes;
  }

  Future<DatabaseResult> _query(Transaction tx, String sql, _Row args) async {
    await beforeQuery();
    return session.db.unsafeQuery(
      sql,
      parameters: QueryParameters.named(args),
      transaction: tx,
      timeoutInSeconds: 5,
    );
  }

  Future<AlertPlan> forecast(Transaction tx, AlertBatch batch) async {
    final rows = <String, _Row>{};
    for (final page in statePages(batch.fingerprints)) {
      final result = await _query(
        tx,
        '''SELECT a.*,false AS created,EXISTS(
        SELECT 1 FROM incident_alerts m WHERE m.active AND m.alert_id=a.id) AS member
        FROM alerts a WHERE a.tenant=@tenant AND a.fingerprint=ANY(@keys::text[])''',
        {
          'keys': page,
          'tenant': batch.groups[page.first]!.first.input.event.tenant,
        },
      );
      for (final r in result) {
        final row = r.toColumnMap();
        rows[row['fingerprint'] as String] = row;
      }
    }
    return _fold(batch, rows, null, null);
  }

  /// Locks or inserts the alerts of [batch] and folds its inputs over them.
  ///
  /// [finals] maps each selected event to its enriched form, which gives the
  /// alert its team. A winner that is missing there gives none. Without the map
  /// the events of [batch] are final.
  ///
  /// The initial insert can be the only write. Freshness-only updates must
  /// preserve the key.
  Future<AlertPlan> locked(
    Transaction tx,
    AlertBatch batch,
    DateTime now, {
    Map<CanonicalEvent, CanonicalEvent>? finals,
  }) async {
    String? teamOf(CanonicalEvent event) =>
        _teamKey(finals == null ? event : finals[event]);
    final rows = <String, _Row>{};
    final readOnly = <String>[];
    for (final page in statePages(batch.fingerprints)) {
      final requests = <_Row>[];
      for (final key in page) {
        final group = batch.groups[key]!;
        _Item? candidate;
        var lock = false;
        for (final item in group) {
          final input = item.input;
          lock |=
              !input.reconcile || input.eligibility == StreamEligibility.ready;
          if (!input.duplicate &&
              input.eligibility == StreamEligibility.ready &&
              input.event.status != EventStatus.info) {
            candidate = item;
            break;
          }
        }
        if (!lock) {
          readOnly.add(key);
          continue;
        }
        requests.add({
          'tenant': group.first.input.event.tenant,
          'fingerprint': key,
          if (candidate case (:final input, :final observation)?) ...{
            ..._fields(decideTransition(null, observation).state!, now),
            'team_id': teamOf(input.event),
          },
        });
      }
      for (final page in writePages(requests)) {
        Future<DatabaseResult> get(bool probe) => session.db.unsafeQuery(
          '''SELECT (a.item).*,a.created
        FROM correlia_lock_alerts(@requests::json,@probe) a''',
          parameters: QueryParameters.named({
            'requests': page.data,
            'probe': probe,
          }),
          transaction: tx,
          timeoutInSeconds: 5,
        );
        if (acquire == null) await beforeQuery();
        final result = await (acquire?.call(get) ?? get(false));
        for (final r in result) {
          final row = r.toColumnMap();
          rows[row['fingerprint'] as String] = row;
        }
      }
    }
    for (final page in statePages(readOnly)) {
      final result = await _query(
        tx,
        '''SELECT a.*,false AS created FROM alerts a
        WHERE tenant=@tenant AND fingerprint=ANY(@keys::text[])''',
        {
          'keys': page,
          'tenant': batch.groups[page.first]!.first.input.event.tenant,
        },
      );
      for (final r in result) {
        final row = r.toColumnMap();
        rows[row['fingerprint'] as String] = row;
      }
    }
    // A conflicting insert or lock wait can have crossed a commit. Take a new
    // statement snapshot now that no other writer can move these memberships.
    for (final page in statePages(
      rows.values.where((r) => r['created'] == false),
    )) {
      final result = await _query(
        tx,
        '''SELECT a.fingerprint FROM alerts a
        WHERE a.id=ANY(@ids::bigint[]) AND EXISTS(
          SELECT 1 FROM incident_alerts m WHERE m.alert_id=a.id AND m.active)''',
        {
          'ids': [for (final row in page) row['id'] as int],
        },
      );
      for (final row in result) {
        rows[row[0]]!['member'] = true;
      }
    }
    return _fold(batch, rows, now, teamOf);
  }

  AlertPlan _fold(
    AlertBatch batch,
    Map<String, _Row> rows,
    DateTime? now,
    String? Function(CanonicalEvent)? teamOf,
  ) {
    final plan = AlertPlan();
    for (final fingerprint in batch.fingerprints) {
      final row = rows[fingerprint];
      final created = row?['created'] == true;
      if (row != null) plan.ids[fingerprint] = row['id'] as int;
      if (row?['member'] == true) plan.active.add(fingerprint);
      var state = row == null || created ? null : _fromRow(row);
      var tombstone = row?['silent_tombstone'] == true;
      var team = created ? null : row?['team_id'] as String?;
      var dirty = false, updated = false;
      for (final (:input, :observation) in batch.groups[fingerprint]!) {
        final d = decideStreamTransition(
          state,
          observation,
          reconcile: input.reconcile,
          duplicate: input.duplicate,
          eligibility: input.eligibility,
        );
        plan.outcomes[input.event] = d;
        final result = d.transition;
        if (result == null) continue;
        state = result.state!;
        if (now == null) continue;
        dirty = true;
        if (d.outcome == StreamOutcome.tombstoned) tombstone = true;
        if (d.outcome == StreamOutcome.applied ||
            d.outcome == StreamOutcome.repaired) {
          updated = true;
          team = teamOf!(input.event);
        }
        if (result.activityKind case final kind?) {
          tombstone = false;
          plan._entries.add({
            'i': row!['id'],
            'v': state.version,
            'e': input.event.eventId,
            'k': switch (kind) {
              ActivityKind.created => 'created',
              ActivityKind.resolved => 'resolved',
              ActivityKind.refired => 'refired',
              ActivityKind.severityChanged => 'severity_changed',
              ActivityKind.displayChanged => 'display_changed',
            },
          });
        }
      }
      if (dirty &&
          !(created && !tombstone && batch.groups[fingerprint]!.length == 1)) {
        plan._updates.add({
          'id': row!['id'],
          'silent_tombstone': tombstone,
          'team_id': team,
          ..._fields(state!, updated ? now! : row['updatedAt'] as DateTime),
        });
      }
    }
    return plan;
  }

  Future<void> write(
    Transaction tx,
    AlertPlan plan,
    String raw,
    DateTime now,
  ) async {
    for (final page in writePages(plan._updates)) {
      await _query(
        tx,
        '''UPDATE alerts a SET status=x.status,severity=x.severity,summary=x.summary,
        "sourceInstance"=x."sourceInstance","firingSince"=x."firingSince","generatorUrl"=x."generatorUrl",
        "fenceEffectiveSeconds"=x."fenceEffectiveSeconds","fenceEffectiveNanos"=x."fenceEffectiveNanos",
        "fenceObservedSeconds"=x."fenceObservedSeconds","fenceObservedNanos"=x."fenceObservedNanos",
        "fenceEventId"=x."fenceEventId","lastObservedAt"=greatest(a."lastObservedAt",x."lastObservedAt"),
        version=x.version,"updatedAt"=x."updatedAt",silent_tombstone=x.silent_tombstone,
        team_id=x.team_id
        FROM json_populate_recordset(NULL::alerts,@data::json) x WHERE a.id=x.id''',
        {'data': page.data},
      );
    }
    for (final page in writePages(plan._entries)) {
      await _query(
        tx,
        '''INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind,cause_event_id,cause_raw_id)
        SELECT @now,'alert',i,v,k,'pipeline',e,@raw::uuid FROM json_to_recordset(@entries::json)
        AS changes(i bigint,v bigint,k text,e uuid)''',
        {'entries': page.data, 'now': now, 'raw': raw},
      );
    }
  }
}

_Row _fields(AlertState s, DateTime now) => {
  'status': s.status.name,
  'severity': s.severity.name,
  'summary': s.summary,
  'sourceInstance': s.sourceInstance,
  'firingSince': s.firingSince?.toIso8601String(),
  'generatorUrl': s.generatorUrl,
  'fenceEffectiveSeconds': s.fence.effectiveAt.seconds,
  'fenceEffectiveNanos': s.fence.effectiveAt.nanos,
  'fenceObservedSeconds': s.fence.observedAt.seconds,
  'fenceObservedNanos': s.fence.observedAt.nanos,
  'fenceEventId': s.fence.eventId,
  'lastObservedAt': _date(s.lastObservedAt).toIso8601String(),
  'version': s.version,
  'updatedAt': now.toIso8601String(),
};

AlertState _fromRow(_Row row) => AlertState(
  status: EventStatus.values.byName(row['status'] as String),
  severity: EventSeverity.values.byName(row['severity'] as String),
  summary: row['summary'] as String,
  sourceInstance: row['sourceInstance'] as String,
  firingSince: row['firingSince'] as DateTime?,
  generatorUrl: row['generatorUrl'] as String?,
  fence: OrderingKey(
    effectiveAt: EventTimestamp.fromParts(
      row['fenceEffectiveSeconds'] as int,
      row['fenceEffectiveNanos'] as int,
    ),
    observedAt: EventTimestamp.fromParts(
      row['fenceObservedSeconds'] as int,
      row['fenceObservedNanos'] as int,
    ),
    eventId: row['fenceEventId'] as String,
  ),
  version: row['version'] as int,
  lastObservedAt: _timestamp(row['lastObservedAt'] as DateTime),
);
