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

void main() {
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
    await _revise(
      install,
      (config) => config['pipeline_operations'] = {'disk_budget_bytes': 1},
    );
    await install.checked(['up', '--wait']);
    await install.observe(() async {
      final readiness = await install.http(18080, '/readyz');
      return readiness.status == 503 ? readiness.status : null;
    });
    expect(
      (await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
      )).status,
      200,
    );
    final bearer =
        (await install.file('.private/alertmanager.bearer').readAsString())
            .trim();
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final request = await client.postUrl(
        Uri.parse(
          'http://127.0.0.1:18082/hooks/alertmanager/a63282a7-6aa6-4d61-97c3-66ff84362db1',
        ),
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
