import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/incident/lock_key.dart';
import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'child_server.dart';
import 'output_process.dart';
import 'queue_operator.dart';
import 'shared_cluster.dart';

/// The action time used by the API, incident fixtures and PostgreSQL workers.
final operatorNow = DateTime.utc(2026, 11, 10, 12);

final _alphaBytes = List<int>.filled(32, 71);
final _bravoBytes = List<int>.filled(32, 113);
String _token(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// Test-only incident credentials, separate from the queue credential.
final alphaToken = _token(_alphaBytes);
final bravoToken = _token(_bravoBytes);

/// Formats a distinct request key deterministically.
String actionKey(int serial) =>
    'df96d72d-0825-4141-9c44-${serial.toString().padLeft(12, '0')}';

/// Result of an RPC, including the original body for non-disclosure assertions.
typedef OperatorWireReply = ({int status, String body});

/// Waits for the child to park after writing the action and receipt.
Future<void> waitForOperatorWrite(
  String path,
  Future<OperatorWireReply> request,
) async {
  final events = StreamIterator(File(path).parent.watch());
  final marker = File('$path.entered');
  final ended = request.then<bool>(
    (r) =>
        fail('Action exited before its write barrier: ${r.status} ${r.body}'),
  );
  ended.ignore();
  try {
    var next = events.moveNext();
    final waited = Stopwatch()..start();
    while (!marker.existsSync()) {
      if (!await Future.any([next, ended]).timeout(
        const Duration(minutes: 2) - waited.elapsed,
      )) {
        fail('Watch ended before the action write barrier');
      }
      next = events.moveNext();
    }
  } finally {
    await events.cancel();
  }
}

/// Publishes a complete control message before the child can observe the gate.
Future<void> signalOperatorGate(String path, String signal) async {
  final staged = await File('$path.tmp').writeAsString(signal);
  await staged.rename(path);
}

/// Parses the Serverpod exception envelope without assuming it is the DTO.
String? operatorError(OperatorWireReply reply) =>
    switch (jsonDecode(reply.body)) {
      {'data': {'code': final String code}} => code,
      _ => null,
    };

/// Exercises Serverpod's HTTP boundary without relying on generated test stubs.
Future<OperatorWireReply> operatorRpc(
  ChildServer child,
  String method,
  Map<String, Object?> arguments, {
  String? token,
  String? secondToken,
  String endpoint = 'incidentOperator',
  Map<String, String>? query,
  String? requestBody,
}) async {
  final http = HttpClient();
  try {
    final request = await http.postUrl(
      Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: child.apiPort,
        path: '/$endpoint/$method',
        queryParameters: query,
      ),
    );
    request.headers.contentType = ContentType.json;
    if (token != null) request.headers.add('Authorization', 'Bearer $token');
    if (secondToken != null) {
      request.headers.add('Authorization', 'Bearer $secondToken');
    }
    request.write(requestBody ?? jsonEncode(arguments));
    final response = await request.close();
    return (
      status: response.statusCode,
      body: await response.transform(utf8.decoder).join(),
    );
  } finally {
    http.close(force: true);
  }
}

/// One isolated PostgreSQL cluster database and the API replicas using it.
final class OperatorProcess {
  OperatorProcess(
    this.database,
    this.environment,
    this.children,
    this.receiver,
  );

  final SharedClusterDatabase database;
  final Map<String, String> environment;
  final List<ChildServer> children;
  final HttpServer receiver;
  final _connections = <Connection>[];

  /// Starts an API, worker or all role with explicitly isolated credential files.
  Future<ChildServer> start({
    String role = 'api',
    String mode = 'test',
    bool enabled = true,
    bool wait = true,
    bool webServer = true,
    Map<String, String> overrides = const {},
  }) async {
    final child = await ChildServer.startOnSharedCluster(
      serverDir: Directory.current,
      database: database,
      args: ['--mode', mode, '--apply-migrations', '--process-role', role],
      vmArgs: const ['-Dcorrelia.testHooks=true'],
      environment: {
        ...environment,
        if (!enabled) 'CORRELIA_INCIDENT_OPERATOR_CREDENTIALS_FILE': '',
        // One process per installation serves the console (D29).
        if (!webServer) 'CORRELIA_TEST_WEB_SERVER': 'off',
        ...overrides,
      }..removeWhere((_, value) => value.isEmpty),
    );
    children.add(child);
    if (wait) await child.waitForReadyEvent();
    return child;
  }

  /// Opens a connection to the test's own database for independent assertions.
  Future<Connection> connect() async {
    final connection = await outputConnection(database);
    _connections.add(connection);
    return connection;
  }

  /// Writes the test-only credential file and restricts its permissions.
  Future<File> credentials(String content, {String mode = '600'}) async {
    final file = await File(
      '${environment['TEST_GATE_PATH']}-incident',
    ).writeAsString(content);
    expect((await Process.run('chmod', [mode, file.path])).exitCode, 0);
    return file;
  }
}

/// Supplies per-test credentials and a cleanup boundary for API processes.
Future<void> withOperatorProcess(
  Future<void> Function(OperatorProcess) action,
) => withOutputProcess((db, env, receiver, children) async {
  final queue = await operatorCredentials('${env['TEST_GATE_PATH']}-queue');
  final files = OperatorProcess(db, env, children, receiver);
  final incident = await files.credentials(
    jsonEncode({
      'alpha': sha256.convert(_alphaBytes).toString(),
      'bravo': sha256.convert(_bravoBytes).toString(),
    }),
  );
  final process = OperatorProcess(
    db,
    {
      ...env,
      'CORRELIA_DEAD_LETTER_CREDENTIALS_FILE': queue.path,
      'CORRELIA_INCIDENT_OPERATOR_CREDENTIALS_FILE': incident.path,
    },
    children,
    receiver,
  );
  try {
    await action(process);
  } finally {
    // Forced, so a transaction a failed test left open cannot hold it.
    for (final connection in process._connections) {
      await connection.close(force: true);
    }
  }
});

/// Installs a fixed UTC action time in the isolated database.
Future<void> fixOperatorClock(Connection pg) => pg.execute('''
  CREATE OR REPLACE FUNCTION correlia_now() RETURNS timestamptz LANGUAGE sql VOLATILE
  RETURN '${operatorNow.toIso8601String()}'::timestamptz
''');

/// Seeds a known incident without relying on a background poller.
Future<int> operatorIncident(
  Connection pg, {
  String group = 'a',
  String state = 'open',
  String rule = 'r',
  String tenant = 'default',
}) async {
  final rows = await pg.execute(
    Sql.named('''
    INSERT INTO incidents(tenant,rule_id,group_digest,lock_key,display_parts,status,
      admission_open,admission_end,opened_seconds,opened_nanos,snapshot_id,
      threshold_unit,threshold_count,reopen_seconds,version,created_at,updated_at,closed_at,closed_by)
    VALUES (@tenant,@rule,@group,@key,'[]',@state,@state<>'closed',
      CASE WHEN @state='closed' THEN 'close' END,extract(epoch FROM correlia_now())::bigint,0,
      'snapshot','distinct_active_alerts',2,0,1,correlia_now(),correlia_now(),
      CASE WHEN @state='closed' THEN correlia_now() END,
      CASE WHEN @state='closed' THEN 'fixture' END)
    RETURNING id
  '''),
    parameters: {
      'tenant': tenant,
      'rule': rule,
      'group': group,
      'state': state,
      'key': groupLockKey(tenant: tenant, ruleId: rule, groupDigest: group),
    },
  );
  return rows.single[0] as int;
}

/// Produces the normal versioned request fields at the wire boundary.
Map<String, Object?> actionArgs(int incident, int version, int serial) => {
  'incidentId': '$incident',
  'expectedVersion': '$version',
  'requestId': actionKey(serial),
};
