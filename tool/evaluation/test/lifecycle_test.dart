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

/// The project's data volumes with their creation times.
Future<String> _volumes(EvaluationInstall install) async {
  final result = await install.execute('bash', [
    '-ec',
    r'docker volume inspect --format "{{.Name}} {{.CreatedAt}}" '
        r'"${COMPOSE_PROJECT_NAME}_postgres-data" "${COMPOSE_PROJECT_NAME}_nats-data"',
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return '${result.stdout}';
}

void main() {
  test('fixed_project_selects_the_same_volumes_outside_the_checkout', () async {
    final install = await EvaluationInstall.create();
    await install.copyShippedLayout('compose.published.yaml');
    final config = await Process.run(
      'docker',
      [
        'compose',
        '--env-file',
        '/dev/null',
        '-f',
        'compose.published.yaml',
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
    expect(layout['name'], 'correlia-eval');
    final volumes = layout['volumes']! as Map<String, Object?>;
    expect(
      volumes['postgres-data'],
      containsPair('name', 'correlia-eval_postgres-data'),
    );
    expect(
      volumes['nats-data'],
      containsPair('name', 'correlia-eval_nats-data'),
    );
  });

  test(
    'unexpected_project_override_cannot_create_new_credentials_or_start',
    () async {
      final install = await EvaluationInstall.create();
      final refused = await Process.run(
        './setup',
        [],
        workingDirectory: install.directory.path,
        environment: {'COMPOSE_PROJECT_NAME': '${install.project}-wrong'},
      );
      expect(refused.exitCode, isNot(0));
      expect('${refused.stderr}', contains('use the bundle project'));
      expect(install.file('.private/storage.key').existsSync(), isFalse);

      expect((await install.setup()).exitCode, 0);
      final override = ['-p', '${install.project}-wrong'];
      addTearDown(() => install.checked([...override, 'down', '-v']));
      final start = await install.compose([...override, 'up', '--wait']);
      expect(start.exitCode, isNot(0));
      expect(
        await install.checked([...override, 'logs', 'preflight']),
        contains('use the bundle project'),
      );
      expect(
        await install.checked([...override, 'ps', '-q', 'postgres']),
        isEmpty,
      );
    },
    timeout: _hangGuard,
  );

  test(
    'clean_folder_starts_loaded_image_and_reads_initialized_schema',
    () async {
      final install = await EvaluationInstall.create();
      await install.start();
      expect(
        await install.sql('SELECT max(version) FROM correlia_schema_versions'),
        '26',
      );
      final web = await install.http(18082, '/incidents');
      expect(web.status, 200);
      expect(web.body, contains('flutter_bootstrap.js'));
      final startup = await install.http(18080, '/startupz');
      expect(startup.status, 200);
      final anonymous = await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
      );
      expect(anonymous.status, 401);
      expect(anonymous.body, isEmpty);
      await install.signIn();
      final snapshot = await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
      );
      expect(snapshot.status, 200);
      expect(jsonDecode(snapshot.body), containsPair('openTotal', 0));
    },
    timeout: _hangGuard,
  );

  test('dependency_and_schema_barriers_precede_readiness', () async {
    final install = await EvaluationInstall.create();
    expect((await install.setup()).exitCode, 0);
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
      test: [CMD-SHELL, 'test -f /fixture/pg-release && /bin/sh /run/input/pg-ready']
  stream-init:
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
      (await running()).intersection({'correlia', 'stream-init', 'host-relay'}),
      isEmpty,
    );
    await install.file('pg-release').writeAsString('continue\n');
    await install.observe(
      () async => (await running()).contains('stream-init') ? true : null,
    );
    expect((await running()).intersection({'correlia', 'host-relay'}), isEmpty);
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
      '26',
    );
    await install.signIn();
    expect(
      (await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
      )).status,
      200,
    );
    final token =
        (await install.file('.private/alertmanager.bearer').readAsString())
            .trim();
    final admitted = await install.http(
      18082,
      '/hooks/alertmanager/a63282a7-6aa6-4d61-97c3-66ff84362db1',
      payload: fixturePayload('AfterStartupGates'),
      bearer: token,
    );
    expect(admitted.status, 202, reason: admitted.body);
  }, timeout: _hangGuard);

  test('database_auth_failure_leaves_data_intact_and_relays_closed', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final active = await install.sql(
      'SELECT "snapshotId" FROM ingest_active_config',
    );
    await install.checked(['down']);
    final password = install.file('.private/postgres.password');
    final settings = install.file('.private/passwords.yaml');
    final savedPassword = await password.readAsString();
    final savedSettings = await settings.readAsString();
    final wrong = base64UrlEncode(
      List.generate(32, (i) => i + 1),
    ).replaceAll('=', '');
    await password.writeAsString('$wrong\n');
    await settings.writeAsString(
      savedSettings.replaceFirst(savedPassword.trim(), wrong),
    );
    await install.file('compose.fixture.yaml').writeAsString('''
services:
  postgres:
    healthcheck:
      retries: 2
''');
    final refused = await install.compose([
      '-f',
      'compose.yaml',
      '-f',
      'compose.fixture.yaml',
      'up',
      '--wait',
    ]);
    expect(refused.exitCode, isNot(0));
    expect('${refused.stderr}', contains('unhealthy'));
    expect(
      await install.checked(['logs', 'postgres']),
      contains('password authentication failed'),
    );
    expect(await install.checked(['ps', '-q', 'host-relay']), isEmpty);
    await install.checked(['down']);
    await password.writeAsString(savedPassword);
    await settings.writeAsString(savedSettings);
    await install.checked(['up', '--wait']);
    expect(
      await install.sql('SELECT "snapshotId" FROM ingest_active_config'),
      active,
    );
  }, timeout: _hangGuard);

  test('incompatible_stream_leaves_data_intact_and_relays_closed', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final active = await install.sql(
      'SELECT "snapshotId" FROM ingest_active_config',
    );
    await install.broker(['--replace-subject', 'unrelated.fixture.>']);
    final changed = await install.broker(['--inspect']);
    await install.checked(['down']);
    final denied = await install.compose(['up', '--wait']);
    expect(denied.exitCode, isNot(0));
    expect(
      await install.checked(['logs', 'stream-init']),
      contains('stream is incompatible'),
    );
    expect(
      await install.checked(['ps', '-q', 'correlia', 'host-relay']),
      isEmpty,
    );
    expect(await install.broker(['--inspect']), changed);
    expect(
      await install.sql('SELECT "snapshotId" FROM ingest_active_config'),
      active,
    );
  }, timeout: _hangGuard);

  test(
    'migration_refusal_leaves_the_active_snapshot_and_relays_unchanged',
    () async {
      final install = await EvaluationInstall.create();
      await install.start();
      final active = await install.sql(
        'SELECT "snapshotId" FROM ingest_active_config',
      );
      await install.checked(['stop', 'host-relay', 'inside-relay', 'correlia']);
      await install.sql('INSERT INTO correlia_schema_versions VALUES (999)');
      await install.checked(['down']);
      final failed = await install.compose(['up', '--wait']);
      expect(failed.exitCode, isNot(0));
      expect(
        await install.checked(['logs', 'correlia']),
        contains('unexpected Correlia schema version'),
      );
      expect(await install.checked(['ps', '-q', 'host-relay']), isEmpty);
      expect(
        await install.sql('SELECT "snapshotId" FROM ingest_active_config'),
        active,
      );
      expect(
        await install.sql('SELECT max(version) FROM correlia_schema_versions'),
        '999',
      );
    },
    timeout: _hangGuard,
  );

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
    expect(await install.checked(['logs', 'correlia']), contains('snapshot'));
    expect(
      await install.sql('SELECT "snapshotId" FROM ingest_active_config'),
      current,
    );
  }, timeout: _hangGuard);

  test('under_pressure_console_reads_and_webhook_reports_retry', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    await install.signIn();
    const webhook = '/hooks/alertmanager/a63282a7-6aa6-4d61-97c3-66ff84362db1';
    const name = 'StoredBeforePressure';
    final bearer =
        (await install.file('.private/alertmanager.bearer').readAsString())
            .trim();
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
    );
    expect(snapshot.status, 200);
    expect(snapshot.body, contains(name));
    final members = await install.http(
      18080,
      '/incidentConsole/members',
      payload: {'incidentId': incident},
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
    final bearer =
        (await install.file('.private/alertmanager.bearer').readAsString())
            .trim();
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

  test(
    'PK28 Replacing bundle artifacts preserves an existing installation',
    () async {
      final install = await EvaluationInstall.create();
      await install.start();
      await install.signIn();
      final volumes = await _volumes(install);
      final ingest = await install.file('ingest.yaml').readAsString();
      final inbox = install.file('.private/$inboxPasswordName');
      await inbox.delete();
      final files = install.privateFiles();
      await install.checked(['down']);
      final bundle = Platform.environment['CORRELIA_EVAL_TEST_BUNDLE']!;
      await install.copyBundle(bundle);
      final setup = await install.setup();
      expect(setup.exitCode, 0, reason: '${setup.stderr}');
      final after = install.privateFiles();
      expect(after.keys.toSet().difference(files.keys.toSet()), {
        inboxPasswordName,
      });
      for (final entry in files.entries) {
        expect(after[entry.key], entry.value, reason: entry.key);
      }
      expect(await install.file('ingest.yaml').readAsString(), ingest);
      await install.checked(['up', '--wait']);
      expect(await _volumes(install), volumes);
      // The same database still holds the session made before the swap.
      expect(
        (await install.http(
          18080,
          '/incidentConsole/snapshot',
          payload: {},
        )).status,
        200,
      );
    },
    timeout: _hangGuard,
  );

  test('PK29 Existing data cannot silently acquire new credentials', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    await install.checked(['down']);
    final volumes = await _volumes(install);
    final private = Directory('${install.directory.path}/.private');
    final aside = Directory('${install.directory.path}/private-aside');
    await private.rename(aside.path);
    final refused = await install.setup();
    expect(refused.exitCode, isNot(0));
    expect('${refused.stderr}', contains('Recover the matching .private'));
    expect(private.existsSync(), isFalse);
    expect(await _volumes(install), volumes);
    await aside.rename(private.path);
    final files = install.privateFiles();
    await install.file('.private/$inboxPasswordName').delete();
    final added = await install.setup();
    expect(added.exitCode, 0, reason: '${added.stderr}');
    final after = install.privateFiles();
    for (final entry in files.entries) {
      if (entry.key == inboxPasswordName) continue;
      expect(after[entry.key], entry.value, reason: entry.key);
    }
    expect(after[inboxPasswordName], isNot(files[inboxPasswordName]));
    expect(await _volumes(install), volumes);
  }, timeout: _hangGuard);
}
