@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'package:correlia_client/correlia_client.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/icinga2_pipeline.dart';
import '../support/icinga2_stream_child.dart';
import '../support/incident_operator_process.dart';
import '../support/output_process.dart';
import '../support/person_access.dart';

const _timeout = Timeout(Duration(minutes: 3));

/// The subsystems that run only in the worker and all roles.
const _background = [
  'ingest-workers',
  'pipeline',
  'pipeline-maintenance',
  'output-relay',
];

/// The subsystem list a child logged at start.
String _subsystems(String output) =>
    RegExp(
      r'Process role: \w+; subsystems: (.*)',
    ).firstMatch(output)?.group(1) ??
    '';

void main() {
  final serverDir = Directory.current;
  late Directory consoleDir;
  final children = <ChildServer>[];
  E2eRoot? root;

  setUpAll(() {
    consoleDir = Directory.systemTemp.createTempSync('correlia_console_');
    File(
      p.join(consoleDir.path, 'index.html'),
    ).writeAsStringSync('<!DOCTYPE html><title>fixture console</title>');
  });

  tearDownAll(() => consoleDir.deleteSync(recursive: true));

  tearDown(() async {
    final owned = root;
    root = null;
    await tearDownChildren(children, root: owned);
    children.clear();
  });

  /// Starts a child with the role arguments in the stable root of [testId].
  Future<ChildServer> start(String testId, List<String> roleArgs) async {
    final e2eRoot = root = E2eRoot(serverDir, testId);
    final child = await ChildServer.start(
      serverDir: serverDir,
      root: e2eRoot.dir,
      args: ['--mode', 'test', '--apply-migrations', ...roleArgs],
      environment: {'CORRELIA_TEST_CONSOLE_DIR': consoleDir.path},
    );
    children.add(child);
    return child;
  }

  test('worker role is logged as worker', () async {
    final child = await start('roles-worker', ['--process-role', 'worker']);
    await child.waitUntilReady();

    expect(child.output, contains('process role: worker'));
    expect(child.output, isNot(contains('process role: all')));
  }, timeout: _timeout);

  test('no role runs as all and logs all', () async {
    final child = await start('roles-default', []);
    await child.waitUntilReady();

    expect(child.output, contains('process role: all'));
  }, timeout: _timeout);

  test(
    'unknown role exits non-zero before any listener or cluster',
    () async {
      final child = await start('roles-unknown', [
        '--process-role',
        'frontend',
      ]);

      expect(await child.exitCode, isNonZero, reason: child.output);
      expect(child.output, contains('frontend'));
      for (final role in ['api', 'worker', 'all']) {
        expect(child.output, contains(role));
      }
      expect(
        child.output,
        isNot(contains('SERVERPOD version')),
        reason: 'Serverpod was never constructed',
      );
      expect(await child.statusOf('/livez'), isNull, reason: 'no listener');
      expect(
        Directory(root!.pgdata).existsSync(),
        isFalse,
        reason: 'no cluster was created',
      );
    },
    timeout: _timeout,
  );

  test('unrecognised option exits non-zero naming it', () async {
    final child = await start('roles-bad-option', [
      '--mode',
      'production',
      '--frobnicate',
    ]);

    expect(await child.exitCode, isNonZero, reason: child.output);
    expect(child.output, contains('frobnicate'));
    expect(
      child.output,
      isNot(contains('Run mode:')),
      reason: 'it did not start in some default run mode',
    );
    expect(Directory(root!.pgdata).existsSync(), isFalse);
  }, timeout: _timeout);

  test('api role', () async {
    await withOperatorProcess((p) async {
      final api = await p.startAccess(
        overrides: {'CORRELIA_TEST_CONSOLE_DIR': consoleDir.path},
      );

      final page = await api.fetch('/', web: true);
      expect(page?.status, 200, reason: api.output);
      expect(page?.body, contains('fixture console'));
      await postAlert(api, 'api-role');
      expect(_subsystems(api.output), isNot(contains(anyOf(_background))));
    });
  }, timeout: _timeout);

  test('an api process without the web server', () async {
    await withOperatorProcess((p) async {
      final first = await p.startAccess(
        overrides: {'CORRELIA_TEST_CONSOLE_DIR': consoleDir.path},
      );
      final origin = consoleOrigin(first);
      final second = await p.startAccess(
        overrides: {
          'SERVERPOD_ALLOWED_ORIGINS': origin,
          'CORRELIA_TEST_WEB_SERVER': 'off',
          'CORRELIA_TEST_CONSOLE_DIR': consoleDir.path,
        },
      );
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');

      expect(await listeningAddresses(second.webPort), isEmpty);
      expect(second.output, isNot(contains('console_origin_port')));
      final read = await accessRpc(
        second,
        'alertConsole',
        'snapshot',
        const {},
        origin: origin,
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      expect(read.status, 200, reason: second.output);
      final open = await openAccessStream(
        second,
        'alertConsole',
        'wakeUps',
        {'expectedSession': viewer.handle},
        origin: origin,
        cookie: sessionCookie(viewer),
      );
      try {
        expect(open.response, OpenMethodStreamResponseType.success);
      } finally {
        await open.close();
      }
      // `/` on the API port is Serverpod's own health answer.
      for (final path in [
        '/index.html',
        '/incidents',
        '/sign-in',
        '/assets/assets/config.json',
        '/hooks/alertmanager/$outputSource',
      ]) {
        expect(await second.statusOf(path), 404, reason: path);
      }
      await postAlert(first, 'beside-a-second-api');
      for (final child in [first, second]) {
        expect(
          _subsystems(child.output),
          isNot(contains(anyOf(_background))),
        );
      }
    });
  }, timeout: _timeout);

  test('api_role_does_not_start_a_configured_stream', () async {
    final scenario = await Icinga2StreamChild.create();
    final child = await scenario.start(role: 'api', revision: 1);
    final http = HttpClient();
    addTearDown(() => http.close(force: true));
    final request = await http.post(
      '127.0.0.1',
      child.apiPort,
      '/icinga2Stream/status',
    );
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'sourceId': icinga2DbSourceId}));
    final response = await request.close();
    expect(response.statusCode, HttpStatus.ok);
    expect(await utf8.decoder.bind(response).join(), 'null');
    expect(await scenario.count('icinga2_stream_lease'), 0);
    expect(scenario.upstream.eventRequests, isEmpty);
    expect(child.output, isNot(contains('icinga2-stream source=')));
  }, timeout: _timeout);

  test('worker role answers 404 for the console', () async {
    final child = await start('roles-worker-console', [
      '--process-role',
      'worker',
    ]);
    await child.waitUntilReady();

    expect(await child.statusOf('/', web: true), 404, reason: child.output);
    expect(await child.statusOf('/index.html', web: true), 404);
    expect(child.output, contains('Process role: worker; subsystems: '));
    expect(child.output, isNot(contains('Started console')));
  }, timeout: _timeout);
}
