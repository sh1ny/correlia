/// Simulates the matcher rules against one event through a running server.
///
/// Run from `correlia_server`:
///
/// ```sh
/// mise exec -- dart run tool/simulate.dart --event-id <id> --observed-at <time>
/// mise exec -- dart run tool/simulate.dart --event event.json --draft draft.json
/// ```
///
/// It asks for the email address and the emailed code of an operator or admin.
/// Options and output are in `simulate_cli.dart` and `docs/ingest-pipeline.md`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';

import 'simulate_cli.dart';

Future<void> main(List<String> args) => runSimulator(args);

/// Runs the public simulator command.
///
/// The command signs in and out by itself. A client from [connect] brings its
/// own session, which stays open.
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
      }) {
        final caller = client = (connect ?? Client.new)(serverOption(args));
        Future<RuleSimulationResult> simulate() =>
            caller.ruleSimulator.simulate(
              eventJson: eventJson,
              eventId: eventId,
              observedAt: observedAt,
              disposition: disposition,
              draftMatcher: draftMatcher,
              includeCorrelation: includeCorrelation,
              draftCorrelation: draftCorrelation,
            );
        return connect == null ? _signedIn(caller, simulate) : simulate();
      },
      stdout,
      stderr,
    );
  } finally {
    client?.close();
  }
}

/// Runs [body] in a session of [client] that ends with it.
Future<T> _signedIn<T>(Client client, Future<T> Function() body) async {
  client.authKeyProvider = _Bearer(await _signIn(client));
  try {
    return await body();
  } finally {
    try {
      await client.modules.serverpod_auth_core.status.signOutDevice();
    } on ServerpodClientUnauthorized {
      // The session had already ended.
    } on Exception {
      stderr.writeln(
        'Could not sign out. The session stays valid until it expires.',
      );
    }
  }
}

/// Asks for an address and the code mailed to it, and returns the session.
Future<String> _signIn(Client client) async {
  // Read without blocking, so the client notices meanwhile when the server
  // closes an idle connection.
  final typed = StreamIterator(
    stdin.transform(utf8.decoder).transform(const LineSplitter()),
  );
  Future<String> ask(String prompt) async {
    stderr.write(prompt);
    return await typed.moveNext()
        ? typed.current.trim()
        : throw const SignInFailure();
  }

  try {
    final email = await ask('Email address: ');
    await client.codeSignIn.requestCode(email);
    final code = await _withoutEcho(() => ask('Six-digit code: '));
    return (await client.codeSignIn.signIn(email, code)).token;
  } on SerializableException {
    // Correlia answered and refused.
    throw const SignInFailure();
  } on FormatException {
    throw const SignInFailure();
  } finally {
    await typed.cancel();
  }
}

/// Runs [read] while the terminal, if there is one, hides what is typed.
Future<String> _withoutEcho(Future<String> Function() read) async {
  if (!stdin.hasTerminal) return read();
  final echo = stdin.echoMode;
  stdin.echoMode = false;
  try {
    return await read();
  } finally {
    stdin.echoMode = echo;
    stderr.writeln();
  }
}

/// Sends the session with every call. It exists only in memory.
final class _Bearer implements ClientAuthKeyProvider {
  const _Bearer(this._token);

  final String _token;

  @override
  Future<String?> get authHeaderValue async => 'Bearer $_token';
}
