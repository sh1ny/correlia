import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'install.dart';

const _hangGuard = Timeout(Duration(minutes: 8));

Future<void> _revise(
  EvaluationInstall install,
  void Function(Map<String, Object?>) edit,
) async {
  final path = install.file('ingest.yaml');
  final input = loadYaml(await path.readAsString());
  final config = jsonDecode(jsonEncode(input)) as Map<String, Object?>;
  config['expected_active_snapshot'] = await install.sql(
    'SELECT "snapshotId" FROM ingest_active_config',
  );
  config['revision'] = (config['revision']! as int) + 1;
  edit(config);
  await install.checked(['down']);
  await path.writeAsString(jsonEncode(config));
}

/// Requires that a start fails and that nothing answers on Correlia's ports.
Future<void> _expectAppStaysDown(EvaluationInstall install) async {
  final refused = await install.startDoomed();
  expect(refused.exitCode, isNot(0));
  for (final (port, path) in [(18080, '/startupz'), (18082, '/incidents')]) {
    await expectLater(
      install.http(port, path),
      throwsA(anyOf(isA<SocketException>(), isA<HttpException>())),
      reason: '$port',
    );
  }
}

void main() {
  test('fixed_project_selects_the_same_volumes_outside_the_checkout', () async {
    final install = await EvaluationInstall.create();
    final config = await Process.run(
      'docker',
      [
        'compose',
        '--env-file',
        '/dev/null',
        '-f',
        'compose.yaml',
        'config',
        '--format',
        'json',
      ],
      workingDirectory: install.directory.path,
      includeParentEnvironment: false,
      environment: {...Platform.environment}..remove('COMPOSE_PROJECT_NAME'),
    );
    expect(config.exitCode, 0, reason: '${config.stderr}');
    final layout = jsonDecode('${config.stdout}') as Map<String, Object?>;
    expect(layout['name'], 'correlia-production');
    final volumes = layout['volumes']! as Map<String, Object?>;
    expect(volumes.keys, unorderedEquals(['postgres-data', 'nats-data']));
    expect(
      volumes['postgres-data'],
      containsPair('name', 'correlia-production_postgres-data'),
    );
    expect(
      volumes['nats-data'],
      containsPair('name', 'correlia-production_nats-data'),
    );
  });

  test(
    'clean_folder_starts_loaded_image_and_reads_initialized_schema',
    () async {
      final install = await EvaluationInstall.create();
      final session = await install.startSignedIn();
      expect(
        await install.sql('SELECT max(version) FROM correlia_schema_versions'),
        '27',
      );
      final web = await install.http(18082, '/incidents');
      expect(web.status, 200);
      expect(web.body, contains('flutter_bootstrap.js'));
      final startup = await install.http(18080, '/startupz');
      expect(startup.status, 200);
      final snapshot = await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
        bearer: session,
      );
      expect(snapshot.status, 200);
      expect(jsonDecode(snapshot.body), containsPair('openTotal', 0));
    },
    timeout: _hangGuard,
  );

  test('dependency_and_schema_barriers_precede_readiness', () async {
    final install = await EvaluationInstall.create();
    await install.prepare();
    final fifo = install.file('stream-release').path;
    expect((await install.execute('mkfifo', [fifo])).exitCode, 0);
    await install.file('compose.fixture.yaml').writeAsString(r'''
services:
  postgres:
    volumes:
      - type: bind
        source: .
        target: /fixture
        read_only: true
    healthcheck:
      test: [CMD-SHELL, 'test -f /fixture/pg-release && pg_isready -h 127.0.0.1 -U postgres -d correlia']
  stream-init:
    user: '0:0'
    volumes:
      - type: bind
        source: .
        target: /fixture
        read_only: true
    entrypoint:
      - /bin/sh
      - -ec
      - 'read -r _ < /fixture/stream-release; exec /opt/correlia/evaluation stream-init'
''');
    final startup = install.checked([
      '-f',
      'compose.yaml',
      '-f',
      'compose.mail.yaml',
      '-f',
      'compose.fixture.yaml',
      'up',
      '--wait',
    ]);
    Future<Set<String>> running() async => (await install.checked([
      'ps',
      '--status',
      'running',
      '--services',
    ])).trim().split('\n').toSet();
    await install.observe(
      () async => (await running()).contains('postgres') ? true : null,
    );
    expect(
      (await running()).intersection({'correlia', 'stream-init'}),
      isEmpty,
    );
    await install.file('pg-release').writeAsString('continue\n');
    await install.observe(
      () async => (await running()).contains('stream-init') ? true : null,
    );
    expect(await running(), isNot(contains('correlia')));
    expect(
      (await install.execute('sh', [
        '-ec',
        'printf "ready\\n" > "\$1"',
        'release',
        fifo,
      ])).exitCode,
      0,
    );
    await startup;
    expect(
      await install.sql('SELECT max(version) FROM correlia_schema_versions'),
      '27',
    );
    expect(
      (await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
        bearer: await install.signInAdmin(),
      )).status,
      200,
    );
    final token = await install.bearer();
    final admitted = await install.http(
      18082,
      '/hooks/alertmanager/a63282a7-6aa6-4d61-97c3-66ff84362db1',
      payload: fixturePayload('AfterStartupGates'),
      bearer: token,
    );
    expect(admitted.status, 202, reason: admitted.body);
  }, timeout: _hangGuard);

  test('database_auth_failure_leaves_data_intact_and_app_closed', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    const snapshot = 'SELECT "snapshotId" FROM ingest_active_config';
    final active = await install.sql(snapshot);
    await install.checked(['down']);
    final saved = await install.readServerFile('passwords.yaml');
    final wrong = base64UrlEncode(
      List.generate(32, (i) => i + 1),
    ).replaceAll('=', '');
    await install.writeServerFile(
      'passwords.yaml',
      saved.replaceFirst(RegExp('  database: .*'), '  database: "$wrong"'),
    );
    await _expectAppStaysDown(install);
    await install.observe(() async {
      final log = await install.checked(['logs', 'postgres']);
      return log.contains('password authentication failed') ? true : null;
    });
    expect(
      await install.checked(['ps', 'postgres', '--format', '{{.Health}}']),
      startsWith('healthy'),
    );
    expect(await install.sql(snapshot), active);
    await install.writeServerFile('passwords.yaml', saved);
    await install.checked(['up', '--wait', '--force-recreate', 'correlia']);
    expect((await install.http(18080, '/startupz')).status, 200);
    expect(await install.sql(snapshot), active);
  }, timeout: _hangGuard);

  test('incompatible_stream_prevents_start_without_mutation', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final admitted = await install.http(
      18082,
      '/hooks/alertmanager/a63282a7-6aa6-4d61-97c3-66ff84362db1',
      payload: fixturePayload('RetainedInStream'),
      bearer: await install.bearer(),
    );
    expect(admitted.status, 202, reason: admitted.body);
    await install.observe(() async {
      const delivered = "SELECT count(*) FROM outbox WHERE status='delivered'";
      return await install.sql(delivered) == '3' ? true : null;
    });
    final retained = await install.broker(['--digests']);
    expect(jsonDecode(retained), hasLength(3));
    final active = await install.sql(
      'SELECT "snapshotId" FROM ingest_active_config',
    );
    final original =
        jsonDecode(await install.broker(['--inspect'])) as Map<String, Object?>;
    expect(original['max_bytes'], 943718400);
    expect(original['discard'], 'old');
    for (final change in <Map<String, Object?>>[
      {
        'subjects': ['unrelated.fixture.>'],
      },
      {'max_bytes': 943718399},
      {'discard': 'new'},
      // Each of these can drop messages long before the stream is full.
      {'max_msgs': 100},
      {'max_msgs_per_subject': 100},
      {'max_age': const Duration(days: 1).inMicroseconds * 1000},
    ]) {
      await install.broker(['--configure', jsonEncode(change)]);
      final changed = await install.broker(['--inspect']);
      await install.checked(['down']);
      await _expectAppStaysDown(install);
      final log = await install.checked(['logs', 'stream-init']);
      expect(log.contains('stream is incompatible'), isTrue, reason: '$change');
      expect(await install.broker(['--inspect']), changed);
      expect(await install.broker(['--digests']), retained);
      expect(
        await install.sql('SELECT "snapshotId" FROM ingest_active_config'),
        active,
      );
      await install.broker([
        '--configure',
        jsonEncode({for (final key in change.keys) key: original[key]}),
      ]);
    }
  }, timeout: _hangGuard);

  test('migration_failure_prevents_readiness', () async {
    final install = await EvaluationInstall.create();
    await install.prepare();
    await install.checked(['up', '--wait', 'postgres']);
    await install.sql('''
      CREATE TABLE correlia_schema_versions (
        version integer PRIMARY KEY CHECK (version <= 0)
      );
      INSERT INTO correlia_schema_versions VALUES (-7);
    ''');
    await _expectAppStaysDown(install);
    final log = await install.checked(['logs', 'correlia']);
    expect(log.contains(RegExp(r'Schema step \d+ failed')), isTrue);
    expect(
      await install.sql('SELECT version FROM correlia_schema_versions'),
      '-7',
    );
  }, timeout: _hangGuard);

  test('stale_config_guard_keeps_active_revision', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final current = await install.sql(
      'SELECT "snapshotId" FROM ingest_active_config',
    );
    await _revise(
      install,
      (config) => config['expected_active_snapshot'] = '0' * 64,
    );
    final refused = await install.compose(['up', '--wait']);
    expect(refused.exitCode, isNot(0));
    final log = await install.checked(['logs', 'correlia']);
    expect(log.contains('snapshot'), isTrue);
    expect(
      await install.sql('SELECT "snapshotId" FROM ingest_active_config'),
      current,
    );
  }, timeout: _hangGuard);

  test('under_pressure_console_reads_and_webhook_reports_retry', () async {
    final install = await EvaluationInstall.create();
    final session = await install.startSignedIn();
    const webhook = '/hooks/alertmanager/a63282a7-6aa6-4d61-97c3-66ff84362db1';
    const name = 'StoredBeforePressure';
    final bearer = await install.bearer();
    final accepted = await install.http(
      18082,
      webhook,
      payload: fixturePayload(name),
      bearer: bearer,
    );
    expect(accepted.status, 202, reason: accepted.body);
    final incident = await install.observe(() async {
      final id = await install.sql(
        "SELECT id FROM incidents WHERE display_parts::text LIKE '%$name%'",
      );
      return id.isEmpty ? null : id;
    });
    await _revise(
      install,
      (config) => config['pipeline_operations'] = {'disk_budget_bytes': 1},
    );
    await install.checked(['up', '--wait']);
    await install.observe(() async {
      final readiness = await install.http(18080, '/readyz');
      return readiness.status == 503 ? readiness.status : null;
    });
    final snapshot = await install.http(
      18080,
      '/incidentConsole/snapshot',
      payload: {},
      bearer: session,
    );
    expect(snapshot.status, 200);
    expect(snapshot.body, contains(name));
    final members = await install.http(
      18080,
      '/incidentConsole/members',
      payload: {'incidentId': incident},
      bearer: session,
    );
    expect(members.status, 200);
    expect(members.body, contains(name));
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final request = await client.postUrl(
        Uri.parse('http://127.0.0.1:18082$webhook'),
      );
      request.headers
        ..contentType = ContentType.json
        ..set('Authorization', 'Bearer $bearer');
      request.write(jsonEncode(fixturePayload('Pressure')));
      final response = await request.close();
      await response.drain<void>();
      expect(response.statusCode, 503);
      expect(response.headers.value('Retry-After'), isNotNull);
    } finally {
      client.close(force: true);
    }
  }, timeout: _hangGuard);

  test('stop_with_held_delivery_waits_preserves_work', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    await install.sql(r'''
      CREATE FUNCTION fixture_hold_ack() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        PERFORM pg_advisory_xact_lock(1129279931);
        RETURN NEW;
      END $$;
      CREATE TRIGGER fixture_hold_ack BEFORE UPDATE OF status ON outbox
      FOR EACH ROW WHEN (NEW.status='delivered') EXECUTE FUNCTION fixture_hold_ack();
    ''');
    final locked = await Process.start('docker', [
      'compose',
      '-p',
      install.project,
      'exec',
      '-T',
      '--user',
      'postgres',
      'postgres',
      'psql',
      '-X',
      '-qAt',
      '-v',
      'ON_ERROR_STOP=1',
      '-U',
      'postgres',
      '-d',
      'correlia',
    ], workingDirectory: install.directory.path);
    final confirmation = Completer<void>();
    final output = locked.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    final subscription = output.listen(
      (line) {
        if (line == 'held') confirmation.complete();
      },
      onDone: () {
        if (!confirmation.isCompleted) {
          confirmation.completeError(
            StateError('PostgreSQL closed before acquiring the fixture lock'),
          );
        }
      },
    );
    final diagnostics = locked.stderr.drain<void>();
    addTearDown(() async {
      await locked.stdin.close();
      await locked.exitCode;
      await subscription.cancel();
      await diagnostics;
    });
    locked.stdin.writeln("SELECT pg_advisory_lock(1129279931); SELECT 'held';");
    await locked.stdin.flush();
    await confirmation.future;
    final bearer = await install.bearer();
    final accepted = await install.http(
      18082,
      '/hooks/alertmanager/a63282a7-6aa6-4d61-97c3-66ff84362db1',
      payload: fixturePayload('HeldDuringStop'),
      bearer: bearer,
    );
    expect(accepted.status, 202, reason: accepted.body);
    await install.observe(() async {
      final result = await install.sql(
        'SELECT EXISTS (SELECT FROM pg_locks WHERE locktype=\'advisory\' AND objid=1129279931 AND NOT granted)',
      );
      return result == 't' ? true : null;
    });
    const outputIds = 'SELECT coalesce(message_id,event_id)::text FROM outbox';
    final expected = (await install.sql(outputIds)).split('\n');
    expect(expected, hasLength(3));
    final container = (await install.checked(['ps', '-q', 'correlia'])).trim();
    final started = await install.execute('docker', [
      'inspect',
      '--format',
      '{{.State.StartedAt}}',
      container,
    ]);
    expect(started.exitCode, 0, reason: '${started.stderr}');
    final events = await Process.start('docker', [
      'events',
      '--since',
      '${started.stdout}'.trim(),
      '--filter',
      'container=$container',
      '--filter',
      'event=kill',
      '--format',
      '{{json .}}',
    ]);
    final eventErrors = events.stderr.drain<void>();
    addTearDown(() async {
      events.kill();
      await events.exitCode;
      await eventErrors;
    });
    final firstSignal = events.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first;
    final stopping = install.checked(['stop']);
    final signal = jsonDecode(await firstSignal) as Map<String, Object?>;
    final actor = signal['Actor']! as Map<String, Object?>;
    expect(actor['Attributes'], containsPair('signal', '15'));
    // Keep the advisory lock until Docker has signalled Correlia itself.
    // EOF releases the lock even if shutdown already cancelled the delivery.
    await locked.stdin.close();
    await stopping;
    final rows = (await install.checked([
      'ps',
      '-a',
      '--format',
      'json',
    ])).trim().split('\n');
    final stopped = {
      for (final row in rows)
        (jsonDecode(row) as Map<String, Object?>)['Service']:
            jsonDecode(row) as Map<String, Object?>,
    };
    expect(stopped['correlia'], containsPair('ExitCode', 0));
    Future<DateTime> finished(String service) async {
      final result = await install.execute('docker', [
        'inspect',
        '--format',
        '{{.State.FinishedAt}}',
        stopped[service]!['ID']! as String,
      ]);
      expect(result.exitCode, 0);
      return DateTime.parse('${result.stdout}'.trim());
    }

    final exited = await finished('correlia');
    for (final dependency in ['nats', 'postgres']) {
      expect(
        exited.isAfter(await finished(dependency)),
        isFalse,
        reason: dependency,
      );
    }
    await install.checked(['down']);
    await install.checked(['up', '--wait']);
    final delivered = await install.observe(() async {
      final rows = await install.sql("$outputIds WHERE status='delivered'");
      final ids = rows.isEmpty ? <String>[] : rows.split('\n');
      return ids.length == expected.length ? ids : null;
    });
    expect(delivered, unorderedEquals(expected));
    final retained = jsonDecode(
      await install.broker(['--message-ids', ...expected]),
    );
    expect(retained, unorderedEquals(expected));
  }, timeout: _hangGuard);

  test('no_automatic_start_after_crash_or_daemon_restart', () async {
    expect(
      Platform.environment['RUNNER_ENVIRONMENT'],
      'github-hosted',
      reason:
          'Destructive Docker daemon testing may run only on a disposable runner',
    );
    final install = await EvaluationInstall.create();
    await install.start();
    await install.checked(['kill', 'correlia']);
    Future<void> checkStopped() async {
      final id = (await install.checked(['ps', '-a', '-q', 'correlia'])).trim();
      final inspected = await install.execute('docker', [
        'inspect',
        '--format',
        '{{.State.Running}} {{.RestartCount}} {{.HostConfig.RestartPolicy.Name}}',
        id,
      ]);
      expect(inspected.exitCode, 0, reason: '${inspected.stderr}');
      expect('${inspected.stdout}'.trim(), 'false 0 no');
    }

    await checkStopped();
    final daemon = await install.execute('sudo', [
      'systemctl',
      'restart',
      'docker.service',
    ]);
    expect(daemon.exitCode, 0, reason: '${daemon.stderr}');
    await checkStopped();
    await install.checked(['down']);
    await install.checked(['up', '--wait']);
    expect((await install.http(18080, '/startupz')).status, 200);
  }, timeout: _hangGuard);
}
