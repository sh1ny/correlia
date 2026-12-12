part of 'pipeline.dart';

final class _PlanChanged implements Exception {
  const _PlanChanged();
}

typedef _EventWrite = ({_Retained effect, Uint8List payload});

bool _incidentPossible(AlertPlan plan, CorrelationDocument document) {
  for (final MapEntry(key: event, value: decision) in plan.outcomes.entries) {
    if (!reachesIncidentWriter(decision.outcome)) continue;
    if ((event.status == EventStatus.firing && !document.isEmpty) ||
        plan.active.contains(event.fingerprint)) {
      return true;
    }
  }
  return false;
}

/// Selection and route choices depend on eligibility, not freshness or row ID.
void _validatePlan(
  AlertPlan forecast,
  AlertPlan locked,
  CorrelationDocument document,
  bool stream,
) {
  if (_incidentPossible(forecast, document) !=
      _incidentPossible(locked, document)) {
    throw const _PlanChanged();
  }
  for (final MapEntry(key: event, value: d) in locked.outcomes.entries) {
    final before = forecast.outcomes[event]!;
    if (before.keepsEvent != d.keepsEvent ||
        reachesIncidentWriter(before.outcome) !=
            reachesIncidentWriter(d.outcome) ||
        (stream &&
            (before.outcome == StreamOutcome.stale) !=
                (d.outcome == StreamOutcome.stale))) {
      throw const _PlanChanged();
    }
  }
}

final class _Selection {
  final events = <CanonicalEvent, CanonicalEvent>{};
  final candidates = <CanonicalEvent, List<CandidateGroup>>{};
  MatcherRegexRow? regex;
  String? failure;

  Future<void> select(
    _Deadline deadline,
    String pin,
    CorrelationDocument document,
    CanonicalEvent original,
    CanonicalEvent event,
    MatcherRegexWorker Function() worker,
  ) async {
    events[original] = event;
    if (failure != null ||
        document.isEmpty ||
        event.status != EventStatus.firing) {
      return;
    }
    final row = regex ??= worker().correlationRow(() => deadline.remaining);
    final matches = <CandidateGroup>[];
    for (final decision in await evaluateCorrelationRules(
      document,
      event,
      regexTest: row.matches,
      expired: () => deadline.remaining <= Duration.zero,
    )) {
      switch (decision) {
        case CorrelationMatch(:final rule, :final key):
          matches.add(CandidateGroup(rule, key, snapshotId: pin));
        case CorrelationFailed(:final code):
          failure = code;
          return;
        case CorrelationNotAttempted():
          failure = 'correlation_cutoff';
          return;
        case CorrelationNotMatched() || CorrelationMissingGroup():
          break;
      }
    }
    candidates[original] = matches;
  }

  List<GroupDiscovery> discovery(AlertPlan forecast) => [
    for (final event in events.keys)
      GroupDiscovery(
        tenant: event.tenant,
        alertId: forecast.ids[event.fingerprint],
        candidates: candidates[event] ?? const [],
      ),
  ];

  List<AlertChange> changes(AlertPlan locked, String raw) => [
    for (final event in locked.outcomes.keys)
      if (events[event] case final finalEvent?)
        if (event.status == EventStatus.firing)
          AlertFired(
            locked.ids[event.fingerprint]!,
            finalEvent,
            raw,
            candidates: candidates[event] ?? const [],
          )
        else
          AlertCleared(locked.ids[event.fingerprint]!, finalEvent, raw),
  ];
}

// Every incident entry goes to the same pinned set. The busiest subscriber
// after alert routing therefore determines how many more entries fit.
void Function(IncidentEffect) _incidentEmitter(
  _Deadline deadline,
  List<QueueDestination> subscribers,
  List<_EventWrite> writes,
  List<QueueIntent> intents,
  int remainingBytes,
) {
  final causes = {
    for (final write in writes) write.effect.item.event.eventId: write.effect,
  };
  final counts = {for (final output in subscribers) output: 0};
  var slots = maxDeliveriesPerOutput;
  for (final intent in intents) {
    if (counts[intent.destination] case final count?) {
      counts[intent.destination] = count + 1;
      final available = maxDeliveriesPerOutput - count - 1;
      if (available < slots) {
        slots = available;
      }
    }
  }
  return (effect) {
    deadline.check();
    if (slots-- == 0) {
      throw const EventFieldError('alerts', 'batch_bound');
    }
    final event = effect.change.event.eventId;
    final cause = causes[event]!;
    final id = const Uuid().v4();
    final bytes = utf8.encode(
      jsonEncode({
        'specversion': '1.0',
        'type': 'io.correlia.incident.v1',
        'source': 'urn:correlia:incidents',
        'id': id,
        'subject': effect.id.toString(),
        'time': effect.time.toIso8601String(),
        'datacontenttype': 'application/json',
        'data': {
          'tenant': effect.group.tenant,
          'incident_id': effect.id.toString(),
          'version': effect.version.toString(),
          'change_kind': effect.kind,
          'cause_event_id': event,
          'rule_id': effect.group.ruleId,
          'snapshot_id': effect.snapshotId,
          'group_digest': effect.group.groupDigest,
          'status': effect.status.wire,
          'admission_open': effect.admissionOpen,
          'crossed': effect.crossed,
          'active_members': effect.activeMembers,
          'distinct_hosts': effect.distinctHosts,
          'observation_count': effect.observations.toString(),
          'current_severity': effect.current?.name,
          'peak_severity': effect.peak?.name,
        },
      }),
    );
    remainingBytes -= bytes.length * subscribers.length;
    if (bytes.length > 2048 || remainingBytes < 0) {
      throw const EventFieldError('alerts', 'batch_bound');
    }
    for (final destination in subscribers) {
      intents.add((
        observed: cause.observed,
        event: event,
        disposition: cause.disposition,
        messageId: id,
        destination: destination,
        payload: bytes,
      ));
    }
  };
}

extension _ProcessingPages on PipelineRepository {
  // Reserve only first occurrences. A second statement observes any winning
  // inserter whose commit was invisible to INSERT ... ON CONFLICT.
  Future<({Set<String> won, Set<String> ready})> _reserveKeys(
    Transaction tx,
    _Deadline deadline,
    _Raw raw,
    List<_Prepared> prepared,
    bool stream,
  ) async {
    final won = <String>{};
    final ready = <String>{};
    final keys = <String, _Prepared>{};
    for (final item in prepared) {
      if (item.disposition == EvidenceDisposition.futureDated ||
          (stream && item.disposition != EvidenceDisposition.ready)) {
        continue;
      }
      keys.putIfAbsent(item.event.eventId, () => item);
    }
    for (final page in statePages(keys.values)) {
      final data = jsonEncode([
        for (final i in page)
          {
            'e': i.event.eventId,
            'f': i.event.fingerprint,
            's': _date(i.event.sourceTime!).toIso8601String(),
            'o': (stream ? _date(i.event.observedAt) : raw.observed)
                .toIso8601String(),
            'd': i.disposition == EvidenceDisposition.ready ? 'ready' : 'late',
          },
      ]);
      final result = await _probe(
        tx,
        deadline,
        (probe) async {
          return session.db.unsafeQuery(
            '''INSERT INTO observation_keys("eventId",fingerprint,"sourceTime","firstSeenAt",disposition)
          SELECT e,f,s,o,d FROM json_to_recordset(@keys::json) k(e uuid,f text,s timestamptz,o timestamptz,d text)
          ORDER BY e ON CONFLICT ("eventId") DO NOTHING RETURNING "eventId"''',
            parameters: QueryParameters.named({'keys': data}),
            transaction: tx,
            timeoutInSeconds: 5,
          );
        },
        short: true,
        key: true,
      );
      for (final r in result) {
        won.add(r[0] as String);
      }
      if (result.isNotEmpty) await afterKeyReservationForTest?.call();
      if (result.length == page.length) continue;
      final conflicts = [
        for (final i in page)
          if (i.disposition == EvidenceDisposition.ready &&
              !won.contains(i.event.eventId))
            i.event.eventId,
      ];
      if (conflicts.isEmpty) continue;
      await _limits(tx, deadline);
      final existing = await session.db.unsafeQuery(
        '''SELECT "eventId" FROM observation_keys WHERE "eventId"=ANY(@ids::uuid[]) AND disposition='ready' ''',
        parameters: QueryParameters.named({'ids': conflicts}),
        transaction: tx,
        timeoutInSeconds: 5,
      );
      for (final r in existing) {
        ready.add(r[0] as String);
      }
    }
    return (won: won, ready: ready);
  }

  Future<void> _writeEvents(
    Transaction tx,
    _Deadline deadline,
    _Raw raw,
    List<_EventWrite> writes,
  ) async {
    final rows = writes.map((write) {
      final (:effect, :payload) = write;
      return {
        'o': effect.observed.toIso8601String(),
        'e': effect.item.event.eventId,
        'd': effect.disposition,
        's': _date(effect.item.event.sourceTime!).toIso8601String(),
        'b': base64Encode(payload),
        'a': effect.stateOutcome,
        't': effect.effective.toIso8601String(),
      };
    });
    for (final page in writePages(rows)) {
      await _limits(tx, deadline);
      final inserted = await session.db.unsafeExecute(
        '''INSERT INTO events
        (observed_at,event_id,disposition,raw_observed_at,raw_id,source_id,config_snapshot_id,source_time,payload,state_outcome,effective_source_time)
        SELECT o,e,d,@observed,@raw::uuid,@source::uuid,@pin,s,decode(b,'base64'),a,t
        FROM json_to_recordset(@entries::json) r(o timestamptz,e uuid,d text,s timestamptz,b text,a text,t timestamptz)
        ON CONFLICT(observed_at,event_id,disposition) DO NOTHING''',
        parameters: QueryParameters.named({
          'raw': raw.id,
          'source': raw.source,
          'observed': raw.observed,
          'pin': raw.pin,
          'entries': page.data,
        }),
        transaction: tx,
        timeoutInSeconds: 5,
      );
      if (inserted != page.count) {
        throw StateError('Eligible event key conflict');
      }
    }
  }

  // A failed probe rolls back only this ordered page. Provisional winners
  // cannot leak into the locked read or its retry.
  Future<T> _probe<T>(
    Transaction tx,
    _Deadline deadline,
    Future<T> Function(bool) action, {
    bool short = false,
    bool key = false,
    Future<void> Function(Transaction)? before,
  }) async {
    await _limits(tx, deadline);
    await before?.call(tx);
    final save = await tx.createSavepoint();
    if (short) {
      await session.db.unsafeSimpleExecute(
        "SET LOCAL lock_timeout='${(deadline.remainingMillis - 1).clamp(1, 20)}ms'",
        transaction: tx,
        timeoutInSeconds: 5,
      );
    }
    final start = deadline.elapsed();
    try {
      final result = await action(true);
      await save.release();
      if (short) await _limits(tx, deadline);
      return result;
    } on DatabaseQueryException catch (error) {
      if (error.code != '55P03') rethrow;
      await save.rollback();
      if (key && session.serverpod.runMode == 'test') {
        await afterKeyProbeForTest?.call();
      }
      if (before == null) await _limits(tx, deadline);
      final since = short ? start : deadline.elapsed();
      try {
        final result = await action(false);
        final waited = deadline.elapsed() - since;
        deadline.addWait(waited);
        if (key) deadline.keyWait += waited;
        return result;
      } catch (error, stack) {
        _PipelineLockWait.throwFor(error, stack);
      }
    }
  }
}
