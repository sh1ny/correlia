import 'dart:async';
import 'dart:convert';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart';
import 'package:serverpod_flutter/serverpod_flutter.dart';

import 'browser_parts.dart';
import 'console_session.dart';

/// The console's generated client, rebuilt when the config file names
/// another API address (D21).
final class ConsoleClient {
  ConsoleClient(String url) {
    _client = _build(url, () => handle());
  }

  /// The handle the console's person-rule calls carry, when there is one.
  /// The console session sets it once it exists.
  String? Function() handle = _none;

  static String? _none() => null;

  late Client _client;

  /// The client for the current API address.
  Client get client => _client;

  static Client _build(String url, String? Function() handle) {
    final client = Client(url, httpClientOverride: sessionHttpClient(handle))
      ..connectivityMonitor = FlutterConnectivityMonitor();
    // Credentialed requests need the browser client (A16).
    if (kIsWeb) client.cookieAuth = true;
    return client;
  }

  /// Rebuilds the client when [url] differs from its address.
  void moveTo(String url) {
    if (url == _client.host) return;
    final old = _client;
    _client = _build(url, () => handle());
    old.close();
  }
}

/// The identity, sign-out and address calls over the generated client.
final class ServerSessionApi implements SessionApi {
  ServerSessionApi(this.connection);
  final ConsoleClient connection;
  int _fetches = 0;
  int _applied = 0;

  @override
  Future<SignedInPerson> whoAmI() => connection.client.me.whoAmI();

  @override
  Future<SignOutOutcome> signOut(
    String handle,
    String installation, {
    required Future<void> abort,
  }) => runZoned(
    () => connection.client.signIn.signOut(handle, installation),
    zoneValues: {requestAbortZoneKey: abort},
  );

  @override
  Future<void> closeStreams() =>
      connection.client.closeStreamingMethodConnections();

  @override
  Future<void> refreshAddress({required Future<void> abort}) async {
    final sequence = ++_fetches;
    var aborted = false;
    unawaited(abort.then((_) => aborted = true));
    final body = await fetchConsoleConfig(abort: abort);
    if (aborted) throw TimeoutException('config fetch aborted');
    final url = switch (jsonDecode(body)) {
      {'apiUrl': final String url} when Uri.tryParse(url)?.hasScheme ?? false =>
        url,
      _ => throw const FormatException('config without apiUrl'),
    };
    // Only the newest completed fetch may change the address.
    if (sequence < _applied) return;
    _applied = sequence;
    connection.moveTo(url);
  }
}
