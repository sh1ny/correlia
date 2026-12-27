import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import '../ingest/ingest_startup.dart';
import '../people/people.dart';
import '../pipeline/operator_runtime.dart';

/// Read-only simulation of one event for signed-in operators and admins, with
/// an opt-in correlation preview.
class RuleSimulatorEndpoint extends Endpoint {
  @override
  bool get requireLogin => true;

  /// A simulation writes no session log, like the mapping preview.
  @override
  bool get logSessions => false;

  /// Shows every rule and condition decision for one event.
  ///
  /// The input is exactly one of [eventJson] (a CloudEvent JSON document) or
  /// [eventId] with [observedAt] and an optional [disposition] (a stored
  /// event). [draftMatcher] is an optional matcher section as JSON text; without
  /// it the active snapshot's rules run. A stored event that the person may not
  /// read is `event_not_found`, like a missing one. Input and lookup failures are a
  /// [SimulationError] in the result. A caller without access gets an
  /// exception, and an infrastructure failure, such as a database timeout,
  /// reaches the caller as an RPC error.
  ///
  /// [includeCorrelation] previews the published rules; [draftCorrelation]
  /// supplies a replacement JSON section and implies opt-in.
  Future<RuleSimulationResult> simulate(
    Session session, {
    String? eventJson,
    String? eventId,
    String? observedAt,
    String? disposition,
    String? draftMatcher,
    bool? includeCorrelation,
    String? draftCorrelation,
  }) async {
    await People.admitOperator(
      session,
      denied: ConsoleAccessDeniedException(message: 'Console access denied'),
    );
    return IngestStartup.simulatorFor(session.serverpod).simulate(
      session,
      reader: OperatorRuntime.readerOf(session),
      eventJson: eventJson,
      eventId: eventId,
      observedAt: observedAt,
      disposition: disposition,
      draftMatcher: draftMatcher,
      includeCorrelation: includeCorrelation,
      draftCorrelation: draftCorrelation,
    );
  }
}
