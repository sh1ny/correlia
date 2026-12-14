import '../correlation/correlation_policy.dart';
import '../event/canonical_event.dart';
import '../event/event_timestamp.dart';

/// An incident's lifecycle status.
enum IncidentStatus {
  open('open'),
  resolved('resolved'),
  closed('closed');

  const IncidentStatus(this.wire);

  /// The stored spelling.
  final String wire;

  /// Reads the stored spelling.
  static IncidentStatus parse(String wire) =>
      values.firstWhere((status) => status.wire == wire);
}

/// Why an incident stopped admitting new members.
enum AdmissionEnd {
  /// The opening rule version's cap refused a new member.
  cap('cap'),

  /// An operator closed the incident.
  close('close'),

  /// An operator split created this incident without ordinary admission.
  split('split');

  const AdmissionEnd(this.wire);

  /// The stored spelling.
  final String wire;

  /// Reads the stored spelling, or null.
  static AdmissionEnd? parse(String? wire) => switch (wire) {
    null => null,
    _ => values.firstWhere((end) => end.wire == wire),
  };
}

/// The reason of an automatic predecessor link.
enum LinkReason {
  cap('cap'),
  closed('closed'),
  resolved('resolved');

  const LinkReason(this.wire);

  /// The stored spelling.
  final String wire;
}

/// The severity order an incident uses: critical is highest.
const severityOrder = [
  EventSeverity.critical,
  EventSeverity.error,
  EventSeverity.warning,
  EventSeverity.info,
  EventSeverity.unknown,
];

/// The higher of two severities, either of which may be absent.
EventSeverity? higherSeverity(EventSeverity? a, EventSeverity? b) {
  if (a == null) return b;
  if (b == null) return a;
  return severityOrder.indexOf(a) <= severityOrder.indexOf(b) ? a : b;
}

/// The highest severity with a nonzero active count, or null when none.
EventSeverity? currentSeverity(Map<EventSeverity, int> activeCounts) {
  for (final severity in severityOrder) {
    if ((activeCounts[severity] ?? 0) > 0) return severity;
  }
  return null;
}

/// The policy an incident keeps from its opening rule version.
final class IncidentPolicy {
  /// Creates a policy snapshot.
  const IncidentPolicy({
    required this.threshold,
    required this.maxOpenSeconds,
    required this.reopenSeconds,
  });

  /// The threshold unit, count and host selector.
  final CorrelationThreshold threshold;

  /// The admission cap in observed seconds, or null when uncapped.
  final int? maxOpenSeconds;

  /// The reopen window in observed seconds; 0 turns reopening off.
  final int reopenSeconds;
}

/// What the decider needs to know about one stored incident.
final class IncidentFacts {
  /// Creates the facts of one incident.
  const IncidentFacts({
    required this.id,
    required this.status,
    required this.admissionOpen,
    required this.admissionEnd,
    required this.openedAt,
    required this.resolvedAt,
    required this.policy,
  });

  /// The incident ID.
  final int id;

  /// The current status.
  final IncidentStatus status;

  /// Whether the admission marker is set.
  final bool admissionOpen;

  /// Why admission ended, when it did.
  final AdmissionEnd? admissionEnd;

  /// The observed time of the first member.
  final EventTimestamp openedAt;

  /// The observed time of the last automatic resolve, while resolved.
  final EventTimestamp? resolvedAt;

  /// The opening rule version's policy.
  final IncidentPolicy policy;

  /// The reason a new incident of the same group links to this one.
  LinkReason get successorReason => switch ((admissionEnd, status)) {
    (AdmissionEnd.cap, _) => LinkReason.cap,
    (_, IncidentStatus.closed) => LinkReason.closed,
    _ => LinkReason.resolved,
  };
}

/// The alert's latest membership under a rule and the state of its incident.
final class LatestMembership {
  /// Creates the latest membership facts.
  const LatestMembership({
    required this.incident,
    required this.leftAfterClose,
  });

  /// The incident of the membership.
  final IncidentFacts incident;

  /// Whether the alert left the incident after it was closed.
  final bool leftAfterClose;
}

/// The view of one candidate rule for a firing alert with no active
/// membership under that rule, read under the transaction's locks.
final class CandidateView {
  /// Creates a view.
  const CandidateView({
    required this.latestMembership,
    required this.admitting,
    required this.latest,
    required this.formerInAdmitting,
    required this.formerInLatest,
  });

  /// The alert's latest membership under the rule, whatever its group.
  final LatestMembership? latestMembership;

  /// The group's open, admitting incident.
  final IncidentFacts? admitting;

  /// The group's latest incident when no incident admits.
  final IncidentFacts? latest;

  /// Whether the alert has a membership row in [admitting].
  final bool formerInAdmitting;

  /// Whether the alert has a membership row in [latest].
  final bool formerInLatest;
}

/// Where a firing alert goes under one candidate rule.
sealed class Placement {
  const Placement(this.closedLink);

  /// A closed incident that must link to the destination with reason
  /// `closed`, unless that pair is already linked (D9).
  final int? closedLink;
}

/// Reactivate the alert's row in the open incident of its latest membership.
final class RejoinLatest extends Placement {
  const RejoinLatest(this.incidentId) : super(null);

  /// The destination.
  final int incidentId;
}

/// Join the group's admitting incident.
final class JoinAdmitting extends Placement {
  const JoinAdmitting(this.incidentId, {required this.former, int? closedLink})
    : super(closedLink);

  /// The destination.
  final int incidentId;

  /// Whether the alert already has a row there to reactivate.
  final bool former;
}

/// Reopen the group's latest, automatically resolved incident.
final class Reopen extends Placement {
  const Reopen(this.incidentId, {required this.former, int? closedLink})
    : super(closedLink);

  /// The destination.
  final int incidentId;

  /// Whether the alert already has a row there to reactivate.
  final bool former;
}

/// Open a new admitting incident.
final class OpenNew extends Placement {
  const OpenNew({this.endAdmissionOf, this.link, int? closedLink})
    : super(closedLink);

  /// An incident whose admission the cap ends first.
  final int? endAdmissionOf;

  /// The automatic predecessor link of the new incident.
  final ({int predecessor, LinkReason reason})? link;
}

/// Whether [observedAt] is before [resolvedAt] plus [windowSeconds].
///
/// The window has no lower bound, and a window of 0 never admits.
bool withinReopenWindow({
  required EventTimestamp resolvedAt,
  required int windowSeconds,
  required EventTimestamp observedAt,
}) {
  if (windowSeconds == 0) return false;
  final limit = resolvedAt.seconds + windowSeconds;
  return observedAt.seconds < limit ||
      (observedAt.seconds == limit && observedAt.nanos < resolvedAt.nanos);
}

bool _capAdmits(IncidentFacts incident, EventTimestamp observedAt) =>
    CorrelationAdmission(incident.policy.maxOpenSeconds).decide(
      openedAt: incident.openedAt,
      candidateObservedAt: observedAt,
      alreadyActive: false,
    ) ==
    AdmissionDecision.admit;

/// Chooses where a firing alert with no active membership under a candidate
/// rule goes, from stored state and its observed time only.
///
/// The order is: rejoin the open incident of the alert's latest membership;
/// join the admitting incident if the cap admits it or the alert is a former
/// member; reopen the latest incident within its window; otherwise open a new
/// incident linked to the group's latest. A cap refusal ends that incident's
/// admission and opens a successor linked with reason `cap`.
Placement decidePlacement(CandidateView view, EventTimestamp observedAt) {
  final latestMembership = view.latestMembership;
  if (latestMembership != null &&
      latestMembership.incident.status == IncidentStatus.open) {
    return RejoinLatest(latestMembership.incident.id);
  }
  final closedLink =
      latestMembership != null &&
          latestMembership.leftAfterClose &&
          latestMembership.incident.status == IncidentStatus.closed
      ? latestMembership.incident.id
      : null;
  final admitting = view.admitting;
  if (admitting != null) {
    if (view.formerInAdmitting || _capAdmits(admitting, observedAt)) {
      return JoinAdmitting(
        admitting.id,
        former: view.formerInAdmitting,
        closedLink: closedLink,
      );
    }
    return OpenNew(
      endAdmissionOf: admitting.id,
      link: (predecessor: admitting.id, reason: LinkReason.cap),
      closedLink: closedLink,
    );
  }
  final latest = view.latest;
  if (latest == null) return OpenNew(closedLink: closedLink);
  final resolvedAt = latest.resolvedAt;
  if (latest.status == IncidentStatus.resolved &&
      latest.admissionOpen &&
      resolvedAt != null &&
      withinReopenWindow(
        resolvedAt: resolvedAt,
        windowSeconds: latest.policy.reopenSeconds,
        observedAt: observedAt,
      )) {
    if (view.formerInLatest || _capAdmits(latest, observedAt)) {
      return Reopen(
        latest.id,
        former: view.formerInLatest,
        closedLink: closedLink,
      );
    }
    return OpenNew(
      endAdmissionOf: latest.id,
      link: (predecessor: latest.id, reason: LinkReason.cap),
      closedLink: closedLink,
    );
  }
  return OpenNew(
    link: (predecessor: latest.id, reason: latest.successorReason),
    closedLink: closedLink,
  );
}

/// Whether an incident crosses now: it is open, not yet crossed, and its
/// count has reached the threshold.
bool crossesNow({
  required IncidentStatus status,
  required bool crossed,
  required int count,
  required int threshold,
}) => status == IncidentStatus.open && !crossed && count >= threshold;
