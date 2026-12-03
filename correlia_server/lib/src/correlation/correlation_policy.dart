import '../event/canonical_event.dart';
import '../event/event_timestamp.dart';
import 'group_key.dart';

/// How one rule measures a threshold.
enum ThresholdUnit {
  distinctActiveAlerts('distinct_active_alerts'),
  distinctHosts('distinct_hosts'),
  observations('observations');

  const ThresholdUnit(this.wire);

  /// The configuration and preview spelling.
  final String wire;
}

/// A typed contribution for the state writer to count once per incident.
typedef CorrelationContribution = ({ThresholdUnit unit, String key});

/// The positive count and contribution definition of a supplied rule.
final class CorrelationThreshold {
  const CorrelationThreshold(this.count, this.unit, {this.hostField});

  /// The count that starts a threshold crossing.
  final int count;

  /// The policy for choosing contribution identities.
  final ThresholdUnit unit;

  /// The distinct-host selector, when [unit] counts hosts.
  final GroupSelector? hostField;

  /// Computes a contribution without reading state or deduplicating events.
  ///
  /// [activeMember] is the current membership state. [applied] is the alert
  /// ordering decision for an observation; stale, late and duplicate events
  /// are not applied. The caller counts IDs within the incident's lifetime.
  CorrelationContribution? contribution(
    CanonicalEvent event, {
    required bool activeMember,
    required bool applied,
  }) {
    final key = switch (unit) {
      ThresholdUnit.distinctActiveAlerts =>
        activeMember ? event.fingerprint : null,
      ThresholdUnit.distinctHosts =>
        activeMember ? _hostContribution(event) : null,
      ThresholdUnit.observations =>
        applied && event.status == EventStatus.firing ? event.eventId : null,
    };
    return key == null ? null : (unit: unit, key: key);
  }

  String? _hostContribution(CanonicalEvent event) {
    final selector = hostField!;
    final value = selector.read(event);
    return value == null
        ? null
        : distinctHostKey(event.namespace, selector.path, value);
  }

  /// Whether a count moved from below the threshold to at least the threshold.
  bool crosses({required int previous, required int current}) =>
      previous < count && current >= count;
}

/// A rule's admission decision, not an incident status transition.
enum AdmissionDecision { admit, notAdmitting }

/// A rule's optional observed-time cap on new membership.
final class CorrelationAdmission {
  const CorrelationAdmission(this.maxOpenSeconds);

  /// The age limit for admitting new members, or null when uncapped.
  final int? maxOpenSeconds;

  /// Decides admission without expiring an incident or moving a member.
  AdmissionDecision decide({
    required EventTimestamp openedAt,
    required EventTimestamp candidateObservedAt,
    required bool alreadyActive,
  }) {
    final cap = maxOpenSeconds;
    if (cap == null || alreadyActive) return AdmissionDecision.admit;
    final seconds = candidateObservedAt.seconds - openedAt.seconds;
    final reached =
        seconds > cap ||
        (seconds == cap && candidateObservedAt.nanos >= openedAt.nanos);
    return reached ? AdmissionDecision.notAdmitting : AdmissionDecision.admit;
  }
}
