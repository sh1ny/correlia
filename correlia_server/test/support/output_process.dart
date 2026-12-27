import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'child_server.dart';
import 'shared_cluster.dart';

const outputSource = '11111111-1111-4111-8111-111111111111';
const outputId = '22222222-2222-4222-8222-222222222222';
const secondOutputId = '33333333-3333-4333-8333-333333333333';
final outputToken = base64Url
    .encode(List<int>.filled(32, 1))
    .replaceAll('=', '');
final outputKey = base64Url.encode(List<int>.filled(32, 2)).replaceAll('=', '');

Future<Connection> outputConnection(SharedClusterDatabase database) =>
    Connection.open(
      Endpoint(
        host: socketHostFor(
          database.socketPath,
          workingDirectory: Directory.current.path,
        ),
        port: database.port,
        database: database.name,
        username: 'postgres',
        isUnixSocket: true,
      ),
      settings: const ConnectionSettings(sslMode: SslMode.disable),
    );

/// Seeds payload fixtures without bypassing the transaction's storage account.
extension OutputFixtureStorage on Connection {
  Future<void> seedPayload(
    Object sql, {
    Object? parameters,
  }) => runTx((tx) async {
    final ticket = (await tx.execute(
      'SELECT correlia_storage_measure()',
    )).single[0];
    await tx.execute(sql, parameters: parameters);
    final settled = await tx.execute(
      Sql.named("SELECT correlia_storage_settle('accept',@ticket::jsonb)"),
      parameters: {'ticket': TypedValue(Type.text, ticket)},
    );
    expect(settled.single[0], isTrue, reason: 'fixture exceeds storage budget');
  });
}

/// Posts firing alerts with the labels in [alerts], by default one alert.
///
/// Uses [token], by default the source's own, and expects [status].
Future<void> postOutputAlert(
  ChildServer child, {
  String? token,
  int status = 202,
  List<Map<String, String>> alerts = const [
    {'alertname': 'Recovery'},
  ],
}) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(
      Uri.parse(
        'http://127.0.0.1:${child.webPort}/hooks/alertmanager/$outputSource',
      ),
    );
    request.headers.contentType = ContentType.json;
    request.headers.set('Authorization', 'Bearer ${token ?? outputToken}');
    request.write(
      jsonEncode({
        'version': '4',
        'status': 'firing',
        'alerts': [
          for (final labels in alerts)
            {
              'status': 'firing',
              'labels': labels,
              'annotations': <String, String>{},
              'startsAt': DateTime.now().toUtc().toIso8601String(),
            },
        ],
      }),
    );
    final response = await request.close();
    await response.drain<void>();
    expect(response.statusCode, status);
  } finally {
    client.close(force: true);
  }
}

/// Returns [cleanUp] as a function that runs it once, and registers it as a
/// tear-down.
///
/// Call it in the test's own `finally` block. A test that ends at its timeout
/// never reaches that block, so the tear-down then does the cleanup.
Future<void> Function() cleanUpOnce(Future<void> Function() cleanUp) {
  Future<void>? started;
  Future<void> run() => started ??= cleanUp();
  addTearDown(run);
  return run;
}

/// Runs [action] with a database, a webhook receiver and an output config.
///
/// Stops every child in the list afterwards, allowing [stopDeadline] for each.
Future<void> withOutputProcess(
  Future<void> Function(
    SharedClusterDatabase,
    Map<String, String>,
    HttpServer,
    List<ChildServer>,
  )
  action, {
  bool twoOutputs = false,
  Duration stopDeadline = const Duration(seconds: 30),
}) async {
  final database = await SharedClusterDatabase.create(Directory.current);
  final files = Directory.systemTemp.createTempSync(
    'correlia-output-recovery-',
  );
  final receiver = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final children = <ChildServer>[];
  final cleanUp = cleanUpOnce(() async {
    await tearDownChildren(children, deadline: stopDeadline);
    await receiver.close(force: true);
    await database.drop();
    files.deleteSync(recursive: true);
  });
  try {
    final config = File('${files.path}/config.json')
      ..writeAsStringSync(
        jsonEncode({
          'format_version': 1,
          'revision': 1,
          'sources': [
            {
              'id': outputSource,
              'enabled': true,
              'token_ref': 'token',
              'output_ids': [outputId, if (twoOutputs) secondOutputId],
            },
          ],
          'outputs': [
            {
              'id': outputId,
              'kind': 'webhook',
              'url': 'http://127.0.0.1:${receiver.port}/healthy',
              'signing_key_ref': 'key',
            },
            if (twoOutputs)
              {
                'id': secondOutputId,
                'kind': 'webhook',
                'url': 'http://127.0.0.1:${receiver.port}/fail',
                'signing_key_ref': 'key',
              },
          ],
        }),
      );
    final secrets = File('${files.path}/secrets.json')
      ..writeAsStringSync(jsonEncode({'token': outputToken, 'key': outputKey}));
    final chmod = await Process.run('chmod', ['600', secrets.path]);
    if (chmod.exitCode != 0) throw StateError('chmod failed');
    await action(
      database,
      {
        'CORRELIA_INGEST_CONFIG': config.path,
        'CORRELIA_INGEST_SECRETS': secrets.path,
        'TEST_GATE_PATH': '${files.path}/gate',
      },
      receiver,
      children,
    );
  } finally {
    await cleanUp();
  }
}

/// Starts a server on [db], adds it to [children] and waits until it is ready.
///
/// [readyTimeout] bounds the start.
Future<ChildServer> startOutputChild(
  SharedClusterDatabase db,
  Map<String, String> env,
  List<ChildServer> children, {
  bool gated = false,
  Duration readyTimeout = const Duration(seconds: 60),
}) async {
  final child = await ChildServer.startOnSharedCluster(
    serverDir: Directory.current,
    database: db,
    environment: {
      'CORRELIA_INGEST_CONFIG': env['CORRELIA_INGEST_CONFIG']!,
      'CORRELIA_INGEST_SECRETS': env['CORRELIA_INGEST_SECRETS']!,
      if (gated) 'CORRELIA_TEST_RELAY_ACQUIRE_GATE': env['TEST_GATE_PATH']!,
      for (final MapEntry(:key, :value) in env.entries)
        if (key.startsWith('CORRELIA_SMTP_')) key: value,
    },
    readyTimeout: readyTimeout,
  );
  children.add(child);
  await child.waitUntilReady();
  return child;
}
