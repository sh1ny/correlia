import 'dart:convert';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'install.dart';

const _browserGuard = Timeout(Duration(minutes: 8));
const _demo = 'CorreliaExample';
const _source = 'a63282a7-6aa6-4d61-97c3-66ff84362db1';

Future<void> _chrome(EvaluationInstall install, [String? expected]) async =>
    expect(
      await install.browse(expected),
      contains('upgraded the local wake-up WebSocket'),
    );

/// Requires that [session] can read the example alert in incident [id].
Future<void> _expectMember(
  EvaluationInstall install,
  String id,
  String session,
) async {
  final members = await install.http(
    18080,
    '/incidentConsole/members',
    payload: {'incidentId': id},
    bearer: session,
  );
  expect(members.status, 200);
  expect(members.body, contains(_demo));
}

void main() {
  test('chrome_reads_and_opens_local_stream', () async {
    final install = await EvaluationInstall.create();
    await install.startSignedIn();
    await _chrome(install);
  }, timeout: _browserGuard);

  test(
    'real_alertmanager_delivers_incident_and_nats_output_and_restart',
    () async {
      final install = await EvaluationInstall.create();
      await install.select(['compose.yaml', 'compose.mail.yaml']);
      // The operator's site and certificate are in the folder too.
      await install.file('nginx.conf').writeAsString('# my own site\n');
      await install.file('tls/key.pem').create(recursive: true);
      await install.execute('chmod', ['600', 'tls/key.pem']);
      Future<List<String>> choices() async => [
        await install.file('.env').readAsString(),
        await install.file('nginx.conf').readAsString(),
        '${(await install.execute('stat', ['-c', '%a %u', 'tls/key.pem'])).stdout}',
      ];
      final chosen = await choices();
      final session = await install.startSignedIn();
      const alertmanager = [
        ...['-f', 'compose.yaml', '-f', 'compose.alertmanager.yaml'],
      ];
      final sent = await install.execute('./send-example', []);
      expect(sent.exitCode, 0, reason: '${sent.stderr}');
      final acknowledged = await install.checked([
        ...[...alertmanager, 'exec', '-T', 'alertmanager'],
        ...['wget', '-q', '-O', '-', 'http://127.0.0.1:19093/api/v2/alerts'],
      ]);
      expect(acknowledged, contains(_demo));
      final id = await install.observe(() async {
        final result = await install.sql('''
        SELECT id FROM incidents
        WHERE crossed_version IS NOT NULL AND active_members = 1
          AND display_parts::text LIKE '%$_demo%';
      ''');
        return result.isEmpty ? null : result;
      });
      await _expectMember(install, id, session);
      await _chrome(install, _demo);
      await install.observe(() async {
        const delivered =
            "SELECT count(*) FROM outbox WHERE status='delivered'";
        return await install.sql(delivered) == '3' ? true : null;
      });
      final retained = await install.broker(['--digests']);
      // Each row holds the change kind, empty for the event, and the digest.
      final records = (await install.sql('''
        SELECT data->>'change_kind', digest FROM (
          SELECT convert_from(payload, 'UTF8')::jsonb->'data' AS data,
            encode(sha256(payload), 'hex') AS digest FROM outbox) records
        WHERE data->'labels'->>'alertname' = '$_demo'
           OR data->>'incident_id' = '$id';
      ''')).split('\n').map((row) => row.split('|'));
      expect(
        records.map((record) => record.first),
        unorderedEquals(['', 'opened', 'threshold_crossed']),
      );
      expect(
        jsonDecode(retained),
        unorderedEquals(records.map((record) => record.last)),
      );
      final files = await install.privateFiles();
      final config = await install.file('ingest.yaml').readAsString();
      Future<void> expectSameInstallation(String session) async {
        await _expectMember(install, id, session);
        expect(await install.broker(['--digests']), retained);
        expect(await install.privateFiles(), files);
        expect(await install.file('ingest.yaml').readAsString(), config);
      }

      await install.checked([...alertmanager, 'stop', 'alertmanager']);
      final running = await install.checked(['ps', '--services']);
      expect(
        running.trim().split('\n'),
        unorderedEquals(['postgres', 'nats', 'correlia', 'mail']),
      );
      expect((await install.http(18082, '/incidents')).status, 200);
      await install.withMail(['stop']);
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
      await install.withMail(['up', '--wait']);
      await expectSameInstallation(session);

      final firstImage = install.image;
      final first = await install.runningImage();
      expect(first, await install.imageId(firstImage));
      await install.withMail(['stop']);
      await install.update();
      await install.prepare();
      await install.withMail(['up', '--wait']);
      final second = await install.runningImage();
      expect(second, isNot(first));
      expect(second, await install.imageId(install.image));
      expect(await install.imageId(firstImage), first);
      final again = await install.signIn(installer);
      await expectSameInstallation(again);
      expect(await choices(), chosen);
      final accepted = await install.http(
        18082,
        '/hooks/alertmanager/$_source',
        payload: fixturePayload('AfterRecreation'),
        bearer: await install.bearer(),
      );
      expect(accepted.status, 202, reason: accepted.body);
      // The second version delivers new work, too.
      final fresh = await install.observe(() async {
        final digest = await install.sql('''
          SELECT encode(sha256(payload), 'hex') FROM outbox
          WHERE status = 'delivered' AND convert_from(payload, 'UTF8')::jsonb
            ->'data'->'labels'->>'alertname' = 'AfterRecreation';
        ''');
        return digest.isEmpty ? null : digest;
      });
      expect(jsonDecode(await install.broker(['--digests'])), contains(fresh));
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
    (rules.single! as Map<String, Object?>)['id'] = 'edited-rule';
    config['expected_active_snapshot'] = snapshot;
    config['revision'] = 2;
    final imported =
        jsonDecode(await install.readServerFile('secrets.json'))
            as Map<String, Object?>;
    imported['test-edited-bearer'] = token;
    await install.checked(['down']);
    await install.writeServerFile('secrets.json', jsonEncode(imported));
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
    expect(fresh, 'edited-rule');
  }, timeout: _browserGuard);
}
