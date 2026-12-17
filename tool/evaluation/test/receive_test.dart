import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'install.dart';

const _browserGuard = Timeout(Duration(minutes: 8));
final _chromeProbe = File('evaluation/test/browser.mjs').absolute.path;
final _jetStreamProbe = File(
  'evaluation/test/jetstream_probe.py',
).absolute.path;
const _python =
    'python:3.13-alpine@sha256:8451adc2cf05f2fb0c76ef80e3a9f9b6866b1d20137f6d39e9dc955c41cb7f56';
const _demo = 'CorreliaEvaluation';
const _source = 'a63282a7-6aa6-4d61-97c3-66ff84362db1';

Future<void> _chrome(EvaluationInstall install, [String? expected]) async {
  final chrome = await install.execute('node', [
    _chromeProbe,
    '${install.directory.path}/chrome-${DateTime.now().microsecondsSinceEpoch}',
    ?expected,
  ]);
  expect(chrome.exitCode, 0, reason: '${chrome.stderr}');
  expect('${chrome.stdout}', contains('upgraded the local wake-up WebSocket'));
}

Future<String> _retainedOutput(EvaluationInstall install) async {
  final namespace = (await install.checked(['ps', '-q', 'postgres'])).trim();
  expect(namespace, matches(RegExp(r'^[0-9a-f]{12,64}$')));
  final output = await install.execute('docker', [
    'run',
    '--rm',
    '--name',
    '${install.project}-jetstream-probe',
    '--network',
    'container:$namespace',
    '--mount',
    'type=bind,source=$_jetStreamProbe,target=/probe.py,readonly',
    _python,
    'python',
    '/probe.py',
    _demo,
  ]);
  expect(output.exitCode, 0, reason: '${output.stderr}');
  return '${output.stdout}'.trim();
}

void main() {
  test('chrome_reads_and_opens_local_stream', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    await _chrome(install);
  }, timeout: _browserGuard);

  test(
    'real_alertmanager_delivers_incident_and_nats_output_and_restart',
    () async {
      final install = await EvaluationInstall.create();
      await install.start();
      expect(
        (await install.execute('chmod', ['700', 'send-example'])).exitCode,
        0,
      );
      addTearDown(
        () => install.checked([
          '-f',
          'compose.yaml',
          '-f',
          'compose.alertmanager.yaml',
          'stop',
          'alertmanager',
        ]),
      );
      final sent = await install.execute('./send-example', []);
      expect(sent.exitCode, 0, reason: '${sent.stderr}');
      await install.checked([
        '-f',
        'compose.yaml',
        '-f',
        'compose.alertmanager.yaml',
        'stop',
        'alertmanager',
      ]);
      final id = await install.observe(() async {
        final result = await install.sql('''
        SELECT id FROM incidents
        WHERE crossed_version IS NOT NULL AND active_members = 1
          AND display_parts::text LIKE '%CorreliaEvaluation%';
      ''');
        return result.isEmpty ? null : result;
      });
      final members = await install.http(
        18080,
        '/incidentConsole/members',
        payload: {'incidentId': id},
      );
      expect(members.status, 200);
      expect(members.body, contains(_demo));
      await _chrome(install, _demo);
      await install.observe(
        () async =>
            await install.sql(
                  "SELECT count(*) FROM outbox WHERE status='delivered' AND output_kind='plugin';",
                ) ==
                '0'
            ? null
            : true,
      );
      final retained = await _retainedOutput(install);
      await install.checked(['stop']);
      final stopped = (await install.checked([
        'ps',
        '-a',
        '--format',
        'json',
      ])).trim().split('\n');
      final rows = stopped.map(
        (line) => jsonDecode(line) as Map<String, Object?>,
      );
      final app = rows.singleWhere((row) => row['Service'] == 'correlia');
      expect(app, containsPair('State', 'exited'));
      expect(app, containsPair('ExitCode', 0));
      await install.checked(['down', '--remove-orphans']);
      await install.checked(['up', '--wait']);
      final restored = await install.http(
        18080,
        '/incidentConsole/members',
        payload: {'incidentId': id},
      );
      expect(restored.status, 200);
      expect(restored.body, contains(_demo));
      expect(await _retainedOutput(install), retained);
    },
    timeout: _browserGuard,
  );

  test('bad_or_absent_bearer_is_not_admitted', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    for (final credential in [null, 'unrecognized']) {
      final result = await install.http(
        18082,
        '/hooks/alertmanager/$_source',
        payload: fixturePayload('Unauthorized'),
        bearer: credential,
      );
      expect(result.status, anyOf(401, 403, 404));
    }
    expect(await install.sql('SELECT count(*) FROM raw_inbox'), '0');
    expect(await install.sql('SELECT count(*) FROM incidents'), '0');
    expect(await install.sql('SELECT count(*) FROM outbox'), '0');
  }, timeout: _browserGuard);

  test('guarded_rule_and_source_edit_applies_on_restart', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final snapshot = await install.sql(
      'SELECT "snapshotId" FROM ingest_active_config',
    );
    expect(snapshot, matches(RegExp(r'^[a-f0-9]{64}$')));
    final source = '30145eb0-acde-4500-9a47-f44bddc313fe';
    final token = base64UrlEncode(
      List.generate(32, (n) => 70 + n),
    ).replaceAll('=', '');
    final file = install.file('ingest.yaml');
    final text = await file.readAsString();
    final yaml = loadYaml(text) as YamlMap;
    final config = jsonDecode(jsonEncode(yaml)) as Map<String, Object?>;
    final entries = config['sources']! as List<Object?>;
    entries.add({
      'id': source,
      'kind': 'alertmanager',
      'enabled': true,
      'credentials': [
        {'type': 'bearer', 'ref': 'test-edited-bearer'},
      ],
      'output_ids': <Object?>[],
    });
    final correlation = config['correlation']! as Map<String, Object?>;
    final rules = correlation['rules']! as List<Object?>;
    (rules.single! as Map<String, Object?>)['id'] = 'edited-evaluation-rule';
    config['expected_active_snapshot'] = snapshot;
    config['revision'] = 2;
    final secrets = install.file('.private/secrets.json');
    final imported =
        jsonDecode(await secrets.readAsString()) as Map<String, Object?>;
    imported['test-edited-bearer'] = token;
    await install.checked(['down']);
    await secrets.writeAsString(jsonEncode(imported));
    await file.writeAsString(jsonEncode(config));
    await install.checked(['up', '--wait']);
    final accepted = await install.http(
      18082,
      '/hooks/alertmanager/$source',
      payload: fixturePayload('EditedEvaluation'),
      bearer: token,
    );
    expect(accepted.status, 202, reason: accepted.body);
    final fresh = await install.observe(() async {
      final records = await install.sql(
        "SELECT rule_id FROM incidents WHERE display_parts::text LIKE '%EditedEvaluation%'",
      );
      return records.isEmpty ? null : records;
    });
    expect(fresh, 'edited-evaluation-rule');
  }, timeout: _browserGuard);
}
