import 'package:serverpod/serverpod.dart';

import '../console/console_access_policy.dart';
import '../feed/feed_runtime.dart';
import '../generated/protocol.dart';
import '../ingest/ingest_startup.dart';

/// Read-only simulation of one event, with an opt-in correlation preview.
class RuleSimulatorEndpoint extends Endpoint {
  /// A simulation writes no session log, like the mapping preview.
  @override
  bool get logSessions => false;

  /// Shows every rule and condition decision for one event.
  ///
  /// The input is exactly one of [eventJson] (a CloudEvent JSON document) or
  /// [eventId] with [observedAt] and an optional [disposition] (a stored
  /// event). [draftMatcher] is an optional matcher section as JSON text; without
  /// it the active snapshot's rules run. Input and lookup failures are a
  /// [SimulationError] in the result. The console access policy throws, and an
  /// infrastructure failure, such as a database timeout, reaches the caller as
  /// an RPC error.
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
  }) {
    ConsoleAccessPolicy.check(
      session.serverpod.runMode,
      FeedRuntime.role,
      session.request,
    );
    return IngestStartup.simulatorFor(session.serverpod).simulate(
      session,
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
