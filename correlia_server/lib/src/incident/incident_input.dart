import '../state/transition.dart';

/// Whether an alert change with [outcome] goes to the incident writer.
///
/// Only an applied or repaired observation does. A duplicate, stale, late or
/// future-dated observation, a silent confirm, a tombstoned item and an
/// informational event never reach it, so a counted observation is never
/// counted twice. Every caller of the incident writer filters its alert
/// writer decisions through this.
bool reachesIncidentWriter(StreamOutcome outcome) => switch (outcome) {
  StreamOutcome.applied || StreamOutcome.repaired => true,
  StreamOutcome.stale ||
  StreamOutcome.duplicateObservation ||
  StreamOutcome.late ||
  StreamOutcome.futureDated ||
  StreamOutcome.confirmed ||
  StreamOutcome.tombstoned ||
  StreamOutcome.softInfo ||
  StreamOutcome.informational => false,
};
