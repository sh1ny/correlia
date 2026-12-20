import 'package:serverpod_flutter/serverpod_flutter.dart';

import 'src/console_client.dart';

/// The console's client, built from `assets/config.json` (or the
/// `SERVER_URL` define) and rebuilt when the config names another address.
late final ConsoleClient connection;

/// Reads the API address and builds [connection].
Future<void> initializeClient() async {
  connection = ConsoleClient(await getServerUrl());
}
