import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/incident/lock_key.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'child_server.dart';
import 'output_process.dart';
import 'shared_cluster.dart';
import 'smtp_receiver.dart';
import 'test_people.dart';

/// The action time used by the API, incident fixtures and PostgreSQL workers.
final operatorNow = DateTime.utc(2026, 11, 10, 12);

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
  Map<String, String> headers = const {},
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
    headers.forEach(request.headers.set);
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

/// One isolated PostgreSQL cluster database, the servers using it and the
/// people who sign in to them.
final class OperatorProcess extends TestPeople {
  OperatorProcess(
    this.database,
    this.environment,
    this.children,
    this.receiver,
    super.mail,
  );

  final SharedClusterDatabase database;
  final Map<String, String> environment;
  final List<ChildServer> children;
  final HttpServer receiver;
  final _connections = <Connection>[];

  /// Starts an API, worker or all role that mails codes to [mail].
  Future<ChildServer> start({
    String role = 'api',
    String mode = 'test',
    bool wait = true,
    Map<String, String> overrides = const {},
  }) async {
    final child = await ChildServer.startOnSharedCluster(
      serverDir: Directory.current,
      database: database,
      args: ['--mode', mode, '--apply-migrations', '--process-role', role],
      vmArgs: const ['-Dcorrelia.testHooks=true'],
      environment: {...environment, ...smtp, ...overrides},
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

  @override
  Future<void> close() async {
    for (final connection in _connections) {
      await connection.close();
    }
    await super.close();
  }
}

/// Runs [action] with its own database, mailbox and servers.
Future<void> withOperatorProcess(
  Future<void> Function(OperatorProcess) action, {
  Duration stopDeadline = const Duration(seconds: 30),
}) => withOutputProcess((db, env, receiver, children) async {
  final process = OperatorProcess(
    db,
    env,
    children,
    receiver,
    await SmtpReceiver.start(),
  );
  try {
    await action(process);
  } finally {
    await process.close();
  }
}, stopDeadline: stopDeadline);

/// Installs a fixed UTC action time in the isolated database.
Future<void> fixOperatorClock(Connection pg) => pg.execute('''
  CREATE OR REPLACE FUNCTION correlia_now() RETURNS timestamptz LANGUAGE sql VOLATILE
  RETURN '${operatorNow.toIso8601String()}'::timestamptz
''');

/// Everything Serverpod recorded about calls, as text.
Future<String> recordedCalls(Connection pg) async => [
  for (final table in ['session_log', 'log', 'query_log', 'message_log'])
    '${await pg.execute('SELECT t::text FROM serverpod_$table t')}',
].join();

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

/// Gives [incident] a firing member and returns the alert's ID.
Future<int> operatorMember(Connection pg, int incident, String name) async {
  final rows = await pg.execute(
    Sql.named('''
    WITH alert AS (
      INSERT INTO alerts(tenant,fingerprint,status,severity,summary,"sourceInstance","firingSince",
        "fenceEffectiveSeconds","fenceEffectiveNanos","fenceObservedSeconds","fenceObservedNanos",
        "fenceEventId","lastObservedAt",version,"createdAt","updatedAt")
      VALUES ('default',@name,'firing','warning',@name,'test',correlia_now(),0,0,0,0,
        '00000000-0000-4000-8000-000000000001',correlia_now(),1,correlia_now(),correlia_now())
      RETURNING id
    ), member AS (
      INSERT INTO incident_alerts(incident_id,alert_id,rule_id,active,severity,
        first_joined_seconds,first_joined_nanos,last_joined_seconds,last_joined_nanos,join_seq)
      SELECT i.id,a.id,i.rule_id,true,'warning',i.opened_seconds,0,i.opened_seconds,0,
        nextval('incident_join_seq')
      FROM incidents i, alert a WHERE i.id=@incident
    ), counted AS (
      UPDATE incidents SET active_members=active_members+1,active_warning=active_warning+1,
        current_severity='warning',peak_severity='warning' WHERE id=@incident
    ) SELECT id FROM alert
  '''),
    parameters: {'incident': incident, 'name': name},
  );
  return rows.single[0] as int;
}

/// Produces the normal versioned request fields at the wire boundary.
Map<String, Object?> actionArgs(int incident, int version, int serial) => {
  'incidentId': '$incident',
  'expectedVersion': '$version',
  'requestId': actionKey(serial),
};

/// All eight calls on [id], each with an action key of its own.
List<(String, Map<String, Object?>)> operatorCalls(
  int id,
  int other,
  int alert, {
  int version = 1,
}) => [
  ('acknowledge', actionArgs(id, version, 11)),
  ('unacknowledge', actionArgs(id, version, 12)),
  ('close', actionArgs(id, version, 13)),
  ('addNote', {...actionArgs(id, version, 14), 'body': 'refused-note'}),
  (
    'merge',
    {
      ...actionArgs(id, version, 15),
      'targetIncidentId': '$other',
      'targetExpectedVersion': '1',
    },
  ),
  (
    'link',
    {
      ...actionArgs(id, version, 16),
      'relatedIncidentId': '$other',
      'relatedExpectedVersion': '1',
    },
  ),
  ('split', {...actionArgs(id, version, 17), 'alertId': '$alert'}),
  ('listNotes', {'incidentId': '$id'}),
];

/// Everything an operator call can write.
Future<List<String>> operatorState(Connection pg) async => [
  for (final table in [
    'incidents',
    'incident_alerts',
    'incident_notes',
    'incident_links',
    'incident_operator_requests',
    'activity',
    'outbox',
  ])
    '${await pg.execute('SELECT t::text FROM $table t ORDER BY 1')}',
];
