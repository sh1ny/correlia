import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'child_server.dart';
import 'incident_operator_process.dart';
import 'output_process.dart';
import 'person_access.dart';

/// Access settings every api or all process of the access tests starts with.
const accessEnvironment = {
  'SERVERPOD_SERVICE_SECRET': testServiceSecret,
  'SERVERPOD_ALLOWED_ORIGINS': 'http://localhost:{webPort}',
};

/// An operator process whose children run with [accessEnvironment].
extension AccessProcess on OperatorProcess {
  /// Starts a child with the access settings and any [overrides].
  Future<ChildServer> startAccess({
    String role = 'api',
    String mode = 'test',
    bool wait = true,
    bool webServer = true,
    Map<String, String> overrides = const {},
  }) => start(
    role: role,
    mode: mode,
    wait: wait,
    webServer: webServer,
    overrides: {...accessEnvironment, ...overrides},
  );
}

/// Counts rows of [table], for "nothing changed" assertions.
Future<int> countRows(Connection pg, String table) async =>
    (await pg.execute('SELECT count(*) FROM $table')).single[0]! as int;

/// The last recorded use of [sessionId].
Future<DateTime> lastUse(Connection pg, int sessionId) async =>
    (await pg.execute(
          Sql.named('SELECT "lastUsedAt" FROM person_session WHERE id=@id'),
          parameters: {'id': sessionId},
        )).single[0]!
        as DateTime;

/// Posts one firing Alertmanager alert named [name] to [child]'s webhook
/// at [host], which makes every open wake-up stream send one wake-up.
Future<void> postAlert(
  ChildServer child,
  String name, {
  String host = '127.0.0.1',
}) async {
  final http = HttpClient();
  try {
    final request = await http.postUrl(
      Uri.parse(
        'http://$host:${child.webPort}/hooks/alertmanager/$outputSource',
      ),
    );
    request.headers.contentType = ContentType.json;
    request.headers.set('Authorization', 'Bearer $outputToken');
    request.write(
      jsonEncode({
        'version': '4',
        'status': 'firing',
        'alerts': [
          {
            'status': 'firing',
            'labels': {'alertname': name},
            'annotations': <String, String>{},
            'startsAt': DateTime.now().toUtc().toIso8601String(),
          },
        ],
      }),
    );
    final response = await request.close();
    await response.drain<void>();
    expect(response.statusCode, 202);
  } finally {
    http.close(force: true);
  }
}

/// The local addresses, as `/proc/net` hex, that listen on [port].
Future<Set<String>> listeningAddresses(int port) async {
  final addresses = <String>{};
  for (final table in ['/proc/net/tcp', '/proc/net/tcp6']) {
    for (final line in const LineSplitter().convert(
      await File(table).readAsString(),
    )) {
      final fields = line.trim().split(RegExp(r'\s+'));
      if (fields.length < 4 || fields[3] != '0A') continue;
      if (fields[1].split(':') case [
        final address,
        final hexPort,
      ] when int.tryParse(hexPort, radix: 16) == port) {
        addresses.add(address);
      }
    }
  }
  return addresses;
}

/// The loopback addresses in `/proc/net` hex: `127.0.0.1` and `::1`.
const loopbackHex = {'0100007F', '00000000000000000000000001000000'};

/// Runs `access <args> --mode test` as its own process on [p]'s database,
/// with [secret] and the console [origin], then [environment].
Future<ProcessResult> runAccessCommand(
  OperatorProcess p,
  List<String> args, {
  required String origin,
  String secret = testServiceSecret,
  Map<String, String> environment = const {},
}) => Process.run(
  Platform.resolvedExecutable,
  ['bin/main.dart', 'access', ...args, '--mode', 'test'],
  workingDirectory: Directory.current.path,
  environment: {
    ...p.database.environment,
    'SERVERPOD_SERVICE_SECRET': secret,
    'SERVERPOD_ALLOWED_ORIGINS': origin,
    ...environment,
  },
);

/// The console origin [child] was started with.
String originOf(ChildServer child) => child.allowedOrigin;

/// Steps [child]'s key-check clock one interval and starts one read; the
/// child runs with `CORRELIA_TEST_KEY_CHECK_STEPS=1`.
void stepKeyCheck(ChildServer child) =>
    Process.killPid(child.pid, ProcessSignal.sigusr1);

/// Environment for a child whose key-check clock the test steps.
const steppedKeyCheck = {
  'CORRELIA_TEST_KEY_CHECK_STEPS': '1',
  'CORRELIA_TEST_KEY_CHECK_TRACE': '1',
};

/// The installation id the key-check row records.
Future<String> installationIdOf(Connection pg) async =>
    (await pg.execute(
          'SELECT "installationId" FROM access_key_check WHERE slot = 1',
        )).single[0]!
        as String;

/// Whether [sessionId] has ended, and why.
Future<String> sessionStateOf(Connection pg, int sessionId) async {
  final row = (await pg.execute(
    Sql.named(
      'SELECT "endedAt", "endReason" FROM person_session WHERE id = @id',
    ),
    parameters: {'id': sessionId},
  )).single;
  return row[0] == null ? 'live' : 'ended:${row[1]}';
}
