part of 'incident_writer.dart';

/// The version check for one existing incident in an operator lock plan.
typedef OperatorIncident = ({int id, int version});

/// A boundary observed by deterministic PostgreSQL contention tests.
enum IncidentOperatorPhase { discovered, groupLocked, outputLocked }

/// A lock-plan probe used only by the test runtime.
typedef IncidentOperatorProbe =
    Future<void> Function(IncidentOperatorPhase, Transaction);

/// One action, with every existing incident declared before acquiring locks.
sealed class MembershipAction {
  const MembershipAction(this.source);
  final OperatorIncident source;
  OperatorIncident? get target;
}

/// Moves all active members of the source to the destination.
final class MergeIncidents extends MembershipAction {
  const MergeIncidents(super.source, this.target);
  @override
  final OperatorIncident target;
}

/// Moves one active alert into a new non-admitting incident.
final class SplitIncident extends MembershipAction {
  const SplitIncident(super.source, this.alertId);
  final int alertId;
  @override
  OperatorIncident? get target => null;
}

/// Records an unordered pair without moving any members.
final class LinkIncidents extends MembershipAction {
  const LinkIncidents(super.source, this.target);
  @override
  final OperatorIncident target;
}

/// The committed versions and any publishable effects of a membership action.
typedef MembershipActionResult = ({
  OperatorIncident source,
  OperatorIncident target,
  List<OperatorIncidentEffect> effects,
});

const _selectedMemberships = '''s.incident_id=@source AND s.active
  AND (@alert::bigint IS NULL OR s.alert_id=@alert::bigint)''';

/// Operator methods use the pipeline's group, alert and incident lock order.
extension IncidentOperatorWriter on IncidentWriter {
  /// Locks one scalar action's group without taking any alert locks.
  Future<void> lockOperatorIncident(
    Transaction tx,
    int id, {
    IncidentOperatorProbe? probe,
  }) async {
    final group = await groupOf(tx, id);
    await probe?.call(IncidentOperatorPhase.discovered, tx);
    await lockGroups(tx, {group});
    await probe?.call(IncidentOperatorPhase.groupLocked, tx);
  }

  /// Plans, locks and applies [action] in the caller's single transaction.
  Future<MembershipActionResult> changeMembership(
    Transaction tx,
    MembershipAction action, {
    required OperatorActor actor,
    required DateTime now,
    IncidentOperatorProbe? probe,
  }) async {
    final source = action.source;
    final target = action.target;
    if (actor.reference.isEmpty) {
      throw const IncidentWriteError('actor_required');
    }
    if (_lockAttempted) throw IncidentWriteError('operator_scope', source.id);
    _beginOperatorAction(source.id);
    final ids = [source.id, ?target?.id];
    final named = {
      for (final row in await _query(
        tx,
        '''
      SELECT id,tenant,rule_id,group_digest,threshold_unit,host_selector
      FROM incidents WHERE id=ANY(@ids::bigint[])
    ''',
        {'ids': ids},
      ))
        row['id'] as int: row,
    };
    for (final id in ids) {
      if (!named.containsKey(id)) throw IncidentWriteError('not_found', id);
    }
    final first = named[source.id]!;
    final last = target == null ? null : named[target.id]!;
    final evidence =
        action is MergeIncidents &&
        last!['threshold_unit'] == 'distinct_hosts' &&
        (first['threshold_unit'] != 'distinct_hosts' ||
            first['host_selector'] != last['host_selector']);
    final moves = action is! LinkIncidents;
    final selection = <String, Object?>{
      'source': source.id,
      'alert': action is SplitIncident ? action.alertId : null,
    };
    final groups = named.values.map(_addressOf).toSet();
    if (moves) groups.addAll(await _operatorMemberGroups(tx, selection));
    await probe?.call(IncidentOperatorPhase.discovered, tx);
    if (evidence) {
      await beforeQuery();
      await session.db.unsafeExecute(
        'LOCK TABLE ONLY events IN ROW EXCLUSIVE MODE',
        transaction: tx,
        timeoutInSeconds: 5,
      );
    }
    await lockGroups(tx, groups);
    await probe?.call(IncidentOperatorPhase.groupLocked, tx);
    if (moves) {
      // Freeze the selection under the source bucket. The sort precedes the
      // row locks, matching correlia_lock_alerts even across other rules.
      await _query(tx, '''WITH held AS MATERIALIZED (
        SELECT a.id FROM incident_alerts s JOIN alerts a ON a.id=s.alert_id
        WHERE $_selectedMemberships ORDER BY a.fingerprint COLLATE "C" FOR UPDATE OF a
      ) SELECT count(*) FROM held''', selection);
      if (!(await _operatorMemberGroups(
        tx,
        selection,
      )).every(groups.contains)) {
        throw IncidentWriteError('lock_set_stale', source.id);
      }
    }
    final locked = {
      for (final row in await _query(
        tx,
        '''
      SELECT * FROM incidents WHERE id=ANY(@ids::bigint[]) ORDER BY id FOR NO KEY UPDATE
    ''',
        {'ids': ids},
      ))
        row['id'] as int: row,
    };
    for (final id in ids) {
      if (!locked.containsKey(id)) throw IncidentWriteError('not_found', id);
    }
    final from = _loadIncident(locked[source.id]!);
    final to = target == null ? null : _loadIncident(locked[target.id]!);
    if (to != null && from.group.tenant != to.group.tenant) {
      throw IncidentWriteError('incompatible_tenant', to.id);
    }
    if (action is MergeIncidents && from.group.ruleId != to!.group.ruleId) {
      throw IncidentWriteError('incompatible_rule', to.id);
    }
    if (moves) {
      if (from.status != IncidentStatus.open) {
        throw IncidentWriteError('incident_not_open', from.id);
      }
      if (to != null && to.status != IncidentStatus.open) {
        throw IncidentWriteError('incident_not_open', to.id);
      }
    }
    if (from.version != source.version) {
      throw IncidentWriteError('stale_version', from.id);
    }
    if (target != null && to!.version != target.version) {
      throw IncidentWriteError('stale_version', to.id);
    }
    if (action is LinkIncidents) {
      return _operatorLink(tx, from, to!, now, actor);
    }
    final instant = EventTimestamp.parse(now.toUtc().toIso8601String());
    Future<List<_Row>> readPage(int cursor) => _query(
      tx,
      '''SELECT s.*,nextval('incident_join_seq') AS next_join
      FROM incident_alerts s WHERE $_selectedMemberships AND s.alert_id>@cursor
      ORDER BY s.alert_id LIMIT $statePageSize''',
      {...selection, 'cursor': cursor},
    );
    var affected = await readPage(0);
    if (action is SplitIncident) {
      if (affected.isEmpty) {
        throw IncidentWriteError('member_not_active', from.id);
      }
      if (from.activeMembers == 1) {
        throw IncidentWriteError('last_active_member', from.id);
      }
    }
    final destination = to ?? await _splitOpening(tx, from, now, instant);
    final departure = action is MergeIncidents
        ? _Departure.merge
        : _Departure.split;
    final movedCount = from.activeMembers;
    from.version++;
    if (departure == _Departure.merge) destination.version++;
    // Keep counters in memory, but transfer memberships and host deltas in
    // bounded pages inside the same transaction. Earlier pages remain private.
    final changes = _IncidentBatch();
    while (affected.isNotEmpty) {
      await _moveOperatorMembers(
        tx,
        affected,
        from,
        destination,
        changes,
        instant,
        evidence,
        departure,
      );
      await _flushMemberships(tx, changes, moveDestination: destination);
      changes.touched.clear();
      changes.moved.clear();
      changes.hosts.clear();
      if (affected.length < statePageSize) break;
      affected = await readPage(affected.last['alert_id'] as int);
    }
    from.updatedAt = now;
    final merge = departure == _Departure.merge;
    if (merge) {
      from.status = IncidentStatus.closed;
      from.admissionEnd ??= AdmissionEnd.close;
    }
    destination.updatedAt = now;
    final beforeCross = [
      IncidentProjection._(
        from,
        merge ? 'merged_out' : 'split_out',
        now,
        relatedId: destination.id,
      ),
      IncidentProjection._(
        destination,
        merge ? 'merged_in' : 'split_opened',
        now,
        relatedId: from.id,
      ),
    ];
    final threshold = destination.policy.threshold;
    final count = switch (threshold.unit) {
      ThresholdUnit.distinctActiveAlerts => destination.activeMembers,
      ThresholdUnit.distinctHosts => destination.distinctHosts,
      ThresholdUnit.observations => destination.observations,
    };
    final crossing = crossesNow(
      status: destination.status,
      crossed: destination.crossedAt != null,
      count: count,
      threshold: threshold.count,
    );
    if (crossing) {
      destination.crossedAt = instant;
      destination.crossedVersion = ++destination.version;
    }
    await _writePages(tx, _updateIncidents, [
      _incidentRow(from),
      _incidentRow(destination),
    ]);
    if (merge) {
      await _query(
        tx,
        '''UPDATE incidents SET merged_into_id=@target,closed_at=@now,closed_by=@actor,
          merged_member_count=@count
        WHERE id=@source''',
        {
          'target': destination.id,
          'now': now,
          'actor': actor.reference,
          'source': from.id,
          'count': movedCount,
        },
      );
    }
    await _insertOperatorLink(
      tx,
      from.id,
      destination.id,
      merge ? 'merge' : 'split',
      now,
    );
    final effects = <OperatorIncidentEffect>[
      for (final state in beforeCross)
        OperatorIncidentEffect(
          await _operatorEntry(
            tx,
            state.id,
            state.version,
            state.kind,
            now,
            actor,
            related: state.relatedId,
          ),
          state,
        ),
    ];
    if (crossing) {
      const kind = 'threshold_crossed';
      final entry = await _operatorEntry(
        tx,
        destination.id,
        destination.version,
        kind,
        now,
        actor,
      );
      await _query(
        tx,
        '''INSERT INTO incident_notification_intents(incident_id,kind,version,operator_activity_id,created_at)
        VALUES (@id,'threshold_crossed',@version,@entry,@now)''',
        {
          'id': destination.id,
          'version': destination.version,
          'entry': entry,
          'now': now,
        },
      );
      effects.add(
        OperatorIncidentEffect(
          entry,
          IncidentProjection._(destination, kind, now),
        ),
      );
    }
    return (
      source: (id: from.id, version: from.version),
      target: (id: destination.id, version: destination.version),
      effects: effects,
    );
  }

  Future<Iterable<GroupAddress>> _operatorMemberGroups(
    Transaction tx,
    Map<String, Object?> selection,
  ) async => (await _query(
    tx,
    '''SELECT DISTINCT i.tenant,i.rule_id,i.group_digest FROM incident_alerts s
      JOIN incident_alerts m ON m.alert_id=s.alert_id AND m.active JOIN incidents i ON i.id=m.incident_id
      WHERE $_selectedMemberships''',
    selection,
  )).map(_addressOf);

  Future<bool> _insertOperatorLink(
    Transaction tx,
    int from,
    int to,
    String reason,
    DateTime now,
  ) async => (await _query(
    tx,
    '''INSERT INTO incident_links(predecessor_id,successor_id,reason,created_at)
      VALUES (@from,@to,@reason,@now) ON CONFLICT DO NOTHING RETURNING predecessor_id''',
    {'from': from, 'to': to, 'reason': reason, 'now': now},
  )).isNotEmpty;

  Future<MembershipActionResult> _operatorLink(
    Transaction tx,
    _Incident from,
    _Incident to,
    DateTime now,
    OperatorActor actor,
  ) async {
    if (await _insertOperatorLink(tx, from.id, to.id, 'manual', now)) {
      await _query(
        tx,
        'UPDATE incidents SET version=version+1,updated_at=@now WHERE id=ANY(@ids::bigint[])',
        {
          'ids': [from.id, to.id],
          'now': now,
        },
      );
      from.version++;
      to.version++;
      final lower = from.id < to.id ? from : to;
      final higher = identical(lower, from) ? to : from;
      await _operatorEntry(
        tx,
        lower.id,
        lower.version,
        'linked',
        now,
        actor,
        related: higher.id,
      );
      await _operatorEntry(
        tx,
        higher.id,
        higher.version,
        'linked',
        now,
        actor,
        related: lower.id,
      );
    }
    return (
      source: (id: from.id, version: from.version),
      target: (id: to.id, version: to.version),
      effects: const <OperatorIncidentEffect>[],
    );
  }

  Future<_Incident> _splitOpening(
    Transaction tx,
    _Incident from,
    DateTime now,
    EventTimestamp instant,
  ) async => _loadIncident(
    (await _query(
      tx,
      '''INSERT INTO incidents(tenant,rule_id,group_digest,lock_key,group_namespace,display_parts,
      status,admission_open,admission_end,opened_seconds,opened_nanos,snapshot_id,threshold_unit,threshold_count,
      host_selector,max_open_seconds,reopen_seconds,version,created_at,updated_at,split_from_id,team_id)
      SELECT tenant,rule_id,group_digest,lock_key,group_namespace,display_parts,'open',false,'split',@sec,@ns,
        snapshot_id,threshold_unit,threshold_count,host_selector,max_open_seconds,reopen_seconds,1,@now,@now,id,team_id
      FROM incidents WHERE id=@from RETURNING *''',
      {
        'from': from.id,
        'sec': instant.seconds,
        'ns': instant.nanos,
        'now': now,
      },
    )).single,
  );

  Future<void> _moveOperatorMembers(
    Transaction tx,
    List<_Row> page,
    _Incident from,
    _Incident to,
    _IncidentBatch changes,
    EventTimestamp instant,
    bool evidence,
    _Departure departure,
  ) async {
    final hostCounting =
        to.policy.threshold.unit == ThresholdUnit.distinctHosts;
    final rehosted = evidence ? await _retainedHosts(tx, page, to) : null;
    final replacements = <(_Member, _Member)>[];
    final keys = <(int, String)>{};
    for (final row in page) {
      final old = _member(row);
      final host = hostCounting
          ? (rehosted == null ? old.host : rehosted[old.alert])
          : null;
      if (old.host case final key?) keys.add((from.id, key));
      if (host != null) keys.add((to.id, host));
      replacements.add((
        old,
        _Member(
          old.alert,
          to.id,
          old.rule,
          instant,
          instant,
          row['next_join'] as int,
          old.severity,
          host,
          firstPlacementVersion: to.version,
        ),
      ));
    }
    // Read persisted counts, including the deltas from preceding pages.
    for (final page in statePages(keys)) {
      for (final row in await _query(
        tx,
        '''SELECT h.* FROM incident_hosts h JOIN
          unnest(@ids::bigint[],@keys::text[]) w(incident_id,host_key) USING(incident_id,host_key)''',
        {
          'ids': [for (final k in page) k.$1],
          'keys': [for (final k in page) k.$2],
        },
      )) {
        changes.hosts[(
              row['incident_id'] as int,
              row['host_key'] as String,
            )] =
            row['members'] as int;
      }
    }
    for (final (old, replacement) in replacements) {
      old.left = instant;
      old.afterClose = false;
      old.departure = departure;
      old.departureIncident = to.id;
      old.reorder(from, from.version);
      changes._host(from, old.host, -1);
      changes._host(to, replacement.host, 1);
      from.severity(old.severity, null);
      to.severity(null, replacement.severity);
      from.activeMembers--;
      to.activeMembers++;
      changes.touched.addAll([old, replacement]);
    }
  }

  Future<Map<int, String?>> _retainedHosts(
    Transaction tx,
    List<_Row> members,
    _Incident target,
  ) async {
    final rows = await _query(
      tx,
      '''SELECT a.id,a.fingerprint,e.payload
      FROM alerts a LEFT JOIN observation_keys k ON k."eventId"=a."fenceEventId"::uuid AND k.disposition='ready'
      LEFT JOIN events e ON (e.observed_at,e.event_id,e.disposition)=(k."firstSeenAt" AT TIME ZONE 'UTC',k."eventId",k.disposition)
        AND e.state_outcome='applied' WHERE a.id=ANY(@ids::bigint[])''',
      {
        'ids': [for (final row in members) row['alert_id']],
      },
    );
    final hosts = <int, String?>{};
    final missing = <int, _RetainedHostSearch>{};
    for (final row in rows) {
      final id = row['id'] as int;
      final fingerprint = row['fingerprint'] as String;
      final event = _retainedFiring(row['payload'], fingerprint);
      if (event == null) {
        missing[id] = _RetainedHostSearch(fingerprint);
      } else {
        hosts[id] = target.contribution(event);
      }
    }
    await _readRetainedHosts(tx, target, missing, hosts);
    return hosts;
  }

  Future<void> _readRetainedHosts(
    Transaction tx,
    _Incident target,
    Map<int, _RetainedHostSearch> missing,
    Map<int, String?> hosts,
  ) async {
    // A second candidate tells us whether the first is alone in its
    // microsecond. Bound returned payloads and page only unfinished searches.
    const candidates = 2;
    while (missing.isNotEmpty) {
      final rows = await _query(
        tx,
        '''WITH missing AS (
          SELECT * FROM json_to_recordset(@missing::json)
            AS m(id bigint,fingerprint text,effective timestamptz,observed timestamptz,event_id uuid)
        )
        SELECT m.id,r.payload,r.event_id::text,r.observed_at,r.effective
        FROM missing m CROSS JOIN LATERAL (
          SELECT e.payload,e.event_id,e.observed_at,events_effective_source_time(e) AS effective
          FROM events e WHERE correlia_event_subject(e.payload)=m.fingerprint
            AND e.disposition='ready' AND e.state_outcome='applied'
            AND (m.effective IS NULL OR
              (events_effective_source_time(e),e.observed_at,e.event_id)<(m.effective,m.observed,m.event_id))
          ORDER BY effective DESC,e.observed_at DESC,e.event_id DESC LIMIT $candidates
        ) r ORDER BY m.id,r.effective DESC,r.observed_at DESC,r.event_id DESC''',
        {
          'missing': jsonEncode([
            for (final MapEntry(key: id, value: search) in missing.entries)
              search.input(id),
          ]),
        },
      );
      for (final row in rows) {
        missing[row['id'] as int]!.consider(row);
      }
      missing.removeWhere((id, search) {
        final complete = search.passedBest || search.scanned < candidates;
        if (complete) hosts[id] = target.contributionOrAbsent(search.best);
        search.scanned = 0;
        return complete;
      });
    }
  }
}

final class _RetainedHostSearch {
  _RetainedHostSearch(this.fingerprint);

  final String fingerprint;
  DateTime? _effective, _observed, _bestStored;
  String? _eventId;
  OrderingKey? _bestOrder;
  CanonicalEvent? best;
  int scanned = 0;
  bool passedBest = false;

  Map<String, Object?> input(int id) => {
    'id': id,
    'fingerprint': fingerprint,
    'effective': _effective?.toIso8601String(),
    'observed': _observed?.toIso8601String(),
    'event_id': _eventId,
  };

  void consider(_Row row) {
    scanned++;
    final effective = row['effective'] as DateTime;
    if (_bestStored case final stored? when effective.isBefore(stored)) {
      passedBest = true;
      return;
    }
    _effective = effective;
    _observed = row['observed_at'] as DateTime;
    _eventId = row['event_id'] as String;
    final event = _retainedFiring(row['payload'], fingerprint);
    if (event == null) return;
    // PostgreSQL folds distinct nanoseconds into the same microsecond.
    // Compare canonical keys before choosing a winner within that bucket.
    final order = OrderingKey.fromSource(
      sourceTime: event.sourceTime!,
      observedAt: event.observedAt,
      eventId: event.eventId,
      skewAllowance: skewAllowance,
    );
    final prior = _bestOrder;
    if (prior == null || order.compareTo(prior) > 0) {
      best = event;
      _bestOrder = order;
      _bestStored = effective;
    }
  }
}

CanonicalEvent? _retainedFiring(Object? payload, String fingerprint) {
  if (payload is! Uint8List) return null;
  final event = CloudEvent.decode(payload).event;
  return event.status == EventStatus.firing && event.fingerprint == fingerprint
      ? event
      : null;
}

extension on _Incident {
  String? contributionOrAbsent(CanonicalEvent? event) =>
      event == null ? null : contribution(event);
}
