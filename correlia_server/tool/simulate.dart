/// Simulates the matcher rules against one event through a running server.
///
/// Run from `correlia_server`:
///
/// ```sh
/// mise exec -- dart run tool/simulate.dart --event-id <id> --observed-at <time>
/// mise exec -- dart run tool/simulate.dart --event event.json --draft draft.json
/// ```
///
/// Options and output are in `simulate_cli.dart` and `docs/ingest-pipeline.md`.
library;

import 'dart:io';

import 'package:correlia_client/correlia_client.dart';

import 'simulate_cli.dart';

Future<void> main(List<String> args) => runSimulator(args);

/// Runs the public simulator command, optionally over a run-owned transport.
Future<void> runSimulator(
  List<String> args, {
  Client Function(String server)? connect,
}) async {
  // The client is built only when the call is made, after runSimulate has
  // checked the arguments, since its constructor asserts on a bad URL.
  Client? client;
  try {
    exitCode = await runSimulate(
      args,
      ({
        eventJson,
        eventId,
        observedAt,
        disposition,
        draftMatcher,
        includeCorrelation,
        draftCorrelation,
      }) =>
          (client ??= (connect ?? Client.new)(
            serverOption(args),
          )).ruleSimulator.simulate(
            eventJson: eventJson,
            eventId: eventId,
            observedAt: observedAt,
            disposition: disposition,
            draftMatcher: draftMatcher,
            includeCorrelation: includeCorrelation,
            draftCorrelation: draftCorrelation,
          ),
      stdout,
      stderr,
    );
  } finally {
    client?.close();
  }
}
