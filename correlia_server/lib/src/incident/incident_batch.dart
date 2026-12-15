part of 'incident_writer.dart';

/// The bounded scalar state immediately after one incident ledger entry.
base class IncidentProjection {
  IncidentProjection._(_Incident i, this.kind, this.time, {this.relatedId})
    : id = i.id,
      version = i.version,
      group = i.group,
      snapshotId = i.snapshotId,
      status = i.status,
      admissionOpen = i.admissionOpen,
      crossed = i.crossedAt != null,
      activeMembers = i.activeMembers,
      distinctHosts = i.distinctHosts,
      observations = i.observations,
      current = currentSeverity(i.counts),
      peak = i.peak;

  final int id;
  final int version;
  final String kind;
  final DateTime time;
  final int? relatedId;
  final GroupAddress group;
  final String snapshotId;
  final IncidentStatus status;
  final bool admissionOpen;
  final bool crossed;
  final int activeMembers;
  final int distinctHosts;
  final int observations;
  final EventSeverity? current;
  final EventSeverity? peak;
}

/// The incident state and canonical cause for a pipeline effect.
final class IncidentEffect extends IncidentProjection {
  IncidentEffect._(_Incident i, String kind, this.change, DateTime time)
    : super._(i, kind, time);

  final AlertChange change;
}

/// An incident snapshot whose origin is an operator ledger entry.
final class OperatorIncidentEffect {
  const OperatorIncidentEffect(this.activityId, this.state);

  final int activityId;
  final IncidentProjection state;
}

final class _Incident {
  _Incident(
    this.id,
    this.group,
    this.snapshotId,
    this.policy,
    this.openedAt,
    this.updatedAt, {
    this.opening,
  });

  final int id;
  final GroupAddress group;
  final String snapshotId;
  final IncidentPolicy policy;
  final EventTimestamp openedAt;
  CandidateGroup? opening;
  DateTime updatedAt;
  IncidentStatus status = IncidentStatus.open;
  AdmissionEnd? admissionEnd;
  bool get admissionOpen => admissionEnd == null;
  int version = 0;
  int observations = 0;
  int activeMembers = 0;
  int distinctHosts = 0;
  EventSeverity? peak;
  EventTimestamp? crossedAt;
  int? crossedVersion;
  EventTimestamp? resolvedAt;
  EventTimestamp? reopenedAt;
  EventTimestamp? priorResolvedAt;
  int? memberReorderVersion;
  final counts = <EventSeverity, int>{};

  IncidentFacts get facts => IncidentFacts(
    id: id,
    status: status,
    admissionOpen: admissionOpen,
    admissionEnd: admissionEnd,
    openedAt: openedAt,
    resolvedAt: resolvedAt,
    policy: policy,
  );

  String? contribution(CanonicalEvent event) =>
      policy.threshold.unit == ThresholdUnit.distinctHosts
      ? policy.threshold
            .contribution(event, activeMember: true, applied: true)
            ?.key
      : null;

  void severity(EventSeverity? old, EventSeverity? next) {
    if (old != null) counts[old] = counts[old]! - 1;
    if (next != null) counts[next] = (counts[next] ?? 0) + 1;
    peak = higherSeverity(peak, next);
  }
}

enum _Departure { cleared, merge, split }

final class _Member {
  _Member(
    this.alert,
    this.incident,
    this.rule,
    this.first,
    this.last,
    this.sequence,
    this.severity,
    this.host, {
    this.left,
    this.afterClose = false,
    this.firstPlacementVersion,
    this.lastReorderVersion,
    this.rejoined,
    this.departure,
    this.departureIncident,
  });
  final int alert;
  final int incident;
  final String rule;
  final EventTimestamp first;
  EventTimestamp last;
  int sequence;
  EventSeverity severity;
  String? host;
  EventTimestamp? left;
  bool afterClose;
  final int? firstPlacementVersion;
  int? lastReorderVersion;
  final bool? rejoined;
  _Departure? departure;
  int? departureIncident;

  void reorder(_Incident i, int version) {
    lastReorderVersion = version;
    i.memberReorderVersion = version;
  }
}

typedef _Entry = ({int id, int version, String kind, AlertChange change});
typedef _Link = ({int from, int to, LinkReason reason});

/// One ordered fold, private to the transaction holding the exact lock plan.
final class _IncidentBatch {
  final incidents = <int, _Incident>{};
  final admitting = <GroupAddress, _Incident>{};
  final latest = <GroupAddress, _Incident>{};
  final members = <(int, int), _Member>{};
  final recent = <(int, String), _Member>{};
  final active = <int, Map<String, _Member>>{};
  final hosts = <(int, String), int>{};
  final newIds = <int>[];
  final joins = <int>[];
  var _opened = 0;
  var _entered = 0;

  final changed = <_Incident>{};
  final touched = <_Member>{};
  final moved = <(int, String)>{};
  final links = <_Link>[];
  final entries = <_Entry>[];
  late DateTime time;

  void index(_Incident i, {required bool ordinary}) {
    incidents[i.id] = i;
    if (ordinary && (latest[i.group]?.id ?? -1) < i.id) latest[i.group] = i;
    if (i.status == IncidentStatus.open && i.admissionOpen) {
      admitting[i.group] = i;
    }
  }

  void remember(_Member m) {
    members[(m.incident, m.alert)] = m;
    final key = (m.alert, m.rule);
    if ((recent[key]?.sequence ?? -1) < m.sequence) recent[key] = m;
    if (m.left == null) (active[m.alert] ??= {})[m.rule] = m;
  }

  void _host(_Incident i, String? host, int delta) {
    if (host == null) return;
    final key = (i.id, host);
    final old = hosts[key] ?? 0;
    final count = old + delta;
    if (old == 0) i.distinctHosts++;
    if (count == 0) i.distinctHosts--;
    hosts[key] = count;
    moved.add(key);
  }

  IncidentChangeResult fold(
    AlertChange change,
    DateTime now,
    void Function(IncidentEffect)? emit,
  ) {
    time = now;
    final event = change.event;
    final observed = event.observedAt;
    final alert = change.alertId;
    final result = IncidentChangeResult();
    void visible(_Incident i, String kind) {
      i.version++;
      i.updatedAt = now;
      entries.add((id: i.id, version: i.version, kind: kind, change: change));
      emit?.call(IncidentEffect._(i, kind, change, now));
    }

    void cross(_Incident i) {
      final threshold = i.policy.threshold;
      final count = switch (threshold.unit) {
        ThresholdUnit.distinctActiveAlerts => i.activeMembers,
        ThresholdUnit.distinctHosts => i.distinctHosts,
        ThresholdUnit.observations => i.observations,
      };
      if (!crossesNow(
        status: i.status,
        crossed: i.crossedAt != null,
        count: count,
        threshold: threshold.count,
      )) {
        return;
      }
      i.crossedAt = observed;
      i.crossedVersion = i.version + 1;
      visible(i, 'threshold_crossed');
      result.crossed++;
    }

    final prior = active[alert];
    if (prior != null) {
      final ordered = prior.values.toList()
        ..sort((a, b) => a.incident.compareTo(b.incident));
      for (final m in ordered) {
        final i = incidents[m.incident]!;
        changed.add(i);
        switch (change) {
          case AlertCleared():
            touched.add(m);
            prior.remove(m.rule);
            m.left = observed;
            m.afterClose = i.status == IncidentStatus.closed;
            m.departure = _Departure.cleared;
            m.reorder(i, i.version + 1);
            _host(i, m.host, -1);
            i.severity(m.severity, null);
            i.activeMembers--;
            result.shrunk++;
            if (!m.afterClose && i.activeMembers == 0) {
              i.status = IncidentStatus.resolved;
              i.resolvedAt = observed;
              if (admitting[i.group] == i) admitting.remove(i.group);
              visible(i, 'resolved');
              result.resolved++;
            } else {
              visible(i, 'member_left');
            }
          case AlertFired():
            final host = i.contribution(event);
            if (host != m.host) {
              _host(i, m.host, -1);
              _host(i, host, 1);
              m.host = host;
              touched.add(m);
            }
            if (i.status == IncidentStatus.open) i.observations++;
            if (event.severity != m.severity) {
              i.severity(m.severity, event.severity);
              m.severity = event.severity;
              touched.add(m);
              m.reorder(i, i.version + 1);
              visible(i, 'severity_changed');
            }
            cross(i);
        }
      }
    }
    if (change is AlertCleared) return result;
    for (final candidate in (change as AlertFired).candidates) {
      final rule = candidate.rule;
      if (active[alert]?.containsKey(rule.id) ?? false) continue;
      final group = IncidentWriter._address(event.tenant, candidate);
      final previous = recent[(alert, rule.id)];
      final open = admitting[group];
      final last = open == null ? latest[group] : null;
      final placement = decidePlacement(
        CandidateView(
          latestMembership: previous == null
              ? null
              : LatestMembership(
                  incident: incidents[previous.incident]!.facts,
                  leftAfterClose: previous.afterClose,
                ),
          admitting: open?.facts,
          latest: last?.facts,
          formerInAdmitting:
              open != null && members.containsKey((open.id, alert)),
          formerInLatest: last != null && members.containsKey((last.id, alert)),
        ),
        observed,
      );
      final _Incident i;
      final String kind;
      switch (placement) {
        case RejoinLatest(:final incidentId):
          i = incidents[incidentId]!;
          kind = 'member_rejoined';
          result.rejoined++;
        case JoinAdmitting(:final incidentId, :final former):
          i = incidents[incidentId]!;
          kind = former ? 'member_rejoined' : 'member_joined';
          former ? result.rejoined++ : result.joined++;
        case Reopen(:final incidentId):
          i = incidents[incidentId]!;
          i.status = IncidentStatus.open;
          i.priorResolvedAt = i.resolvedAt;
          i.reopenedAt = observed;
          i.resolvedAt = null;
          admitting[group] = i;
          kind = 'reopened';
          result.reopened++;
        case OpenNew(:final endAdmissionOf, :final link):
          if (endAdmissionOf != null) {
            final ended = incidents[endAdmissionOf]!;
            ended.admissionEnd = AdmissionEnd.cap;
            changed.add(ended);
            visible(ended, 'admission_ended');
          }
          i = _Incident(
            newIds[_opened++],
            group,
            candidate.snapshotId,
            IncidentPolicy(
              threshold: rule.threshold,
              maxOpenSeconds: rule.maxOpenSeconds,
              reopenSeconds: rule.reopenSeconds,
            ),
            observed,
            now,
            opening: candidate,
          );
          index(i, ordinary: true);
          if (link != null) {
            links.add((from: link.predecessor, to: i.id, reason: link.reason));
          }
          kind = 'opened';
          result.opened++;
      }
      if (placement.closedLink case final closed?) {
        links.add((from: closed, to: i.id, reason: LinkReason.closed));
      }
      final host = i.contribution(event);
      final old = members[(i.id, alert)];
      final m = _Member(
        alert,
        i.id,
        rule.id,
        old?.first ?? observed,
        observed,
        joins[_entered++],
        event.severity,
        host,
        firstPlacementVersion: old == null
            ? i.version + 1
            : old.firstPlacementVersion,
        rejoined: old == null ? null : true,
      );
      if (old != null) {
        touched.remove(old);
        m.reorder(i, i.version + 1);
      }
      remember(m);
      touched.add(m);
      changed.add(i);
      _host(i, host, 1);
      i.activeMembers++;
      i.observations++;
      i.severity(null, event.severity);
      visible(i, kind);
      cross(i);
    }
    return result;
  }
}
