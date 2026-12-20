import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'install.dart';

const _source = 'a63282a7-6aa6-4d61-97c3-66ff84362db1';
const _guard = Timeout(Duration(minutes: 8));
final _currentBundle = Platform.environment['CORRELIA_EVAL_TEST_BUNDLE']!;
final _oldBundles = Platform.environment['CORRELIA_EVAL_PREVIOUS_BUNDLES'];

Future<void> _fixture(
  EvaluationInstall install,
  String name, {
  DateTime? startsAt,
  DateTime? endsAt,
}) async {
  final bearer =
      (await install.file('.private/alertmanager.bearer').readAsString())
          .trim();
  final result = await install.http(
    18082,
    '/hooks/alertmanager/$_source',
    payload: fixturePayload(name, startsAt: startsAt, endsAt: endsAt),
    bearer: bearer,
  );
  expect(result.status, 202, reason: result.body);
}

Future<String> _incidence(EvaluationInstall install, String name) =>
    install.observe(() async {
      final result = await install.sql(
        "SELECT id FROM incidents WHERE display_parts::text LIKE '%$name%'",
      );
      return result.isEmpty ? null : result;
    });

String _image(EvaluationInstall install) =>
    install.file('image-reference').readAsStringSync().trim();

Future<String> _digest(EvaluationInstall install, String image) async {
  final probe = await install.execute('docker', [
    'run',
    '--rm',
    '--name',
    '${install.project}-plugin-digest',
    '--network',
    'none',
    '--pull',
    'never',
    '--entrypoint',
    '/opt/correlia/evaluation',
    image,
    'plugin-digest',
  ]);
  expect(probe.exitCode, 0, reason: '${probe.stderr}');
  final result = '${probe.stdout}'.trim();
  expect(result, matches(RegExp(r'^[a-f0-9]{64}$')));
  return result;
}

Future<String> _message(EvaluationInstall install, String name) =>
    install.broker([name]);

Future<void> _holdOutput(EvaluationInstall install) async {
  await install.broker(['--max-message-size', '64']);
}

Future<void> _releaseOutput(EvaluationInstall install) async {
  await install.broker(['--max-message-size', '-1']);
}

String _outputOf(String name, String incident) =>
    """(
  convert_from(o.payload, 'UTF8') LIKE '%$name%'
  OR convert_from(o.payload, 'UTF8')::jsonb->'data'->>'incident_id' = '$incident'
)""";

const _initialOutputs = ['event', 'opened', 'threshold_crossed'];

Future<List<int>> _dead(
  EvaluationInstall install,
  String name,
  String incident,
) => install.observe(() async {
  final result = await install.sql("""
    SELECT jsonb_agg(jsonb_build_object(
      'status', o.status, 'reason', o.dead_reason, 'occurrence', l.occurrence_id,
      'kind', coalesce(convert_from(o.payload, 'UTF8')::jsonb->'data'->>'change_kind', 'event')
    ))
    FROM outbox o LEFT JOIN pipeline_dead_letter l
      ON l.kind='delivery' AND (l.work_at,l.work_id)=(o.created_at,o.delivery_id)
    WHERE ${_outputOf(name, incident)};
  """);
  if (result.isEmpty) return null;
  final rows = (jsonDecode(result) as List<Object?>)
      .cast<Map<String, Object?>>();
  expect(
    rows.map((row) => row['status']),
    isNot(contains('delivered')),
    reason: 'The test-owned JetStream accepted oversized output',
  );
  if (rows.any((row) => row['status'] != 'dead')) return null;
  expect(rows.map((row) => row['kind']), unorderedEquals(_initialOutputs));
  expect(rows.map((row) => row['reason']), everyElement('payload_too_large'));
  return rows.map((row) => row['occurrence']! as int).toList();
});

Future<void> _waitForOutput(EvaluationInstall install, String name) async {
  final incident = await _incidence(install, name);
  await install.observe(() async {
    final result = await install.sql("""
      SELECT coalesce(convert_from(o.payload, 'UTF8')::jsonb->'data'->>'change_kind', 'event')
      FROM outbox o WHERE o.status='delivered' AND o.output_kind='plugin'
        AND ${_outputOf(name, incident)};
    """);
    final kinds = result.split('\n').toSet();
    return kinds.containsAll(_initialOutputs) ? true : null;
  });
}

String _oldBundle(String kind) {
  return '${_oldBundles ?? (throw StateError('Load the pre-0026 fixture images'))}/$kind';
}

Future<ProcessResult> _drain(
  EvaluationInstall install,
  String candidate,
) => install.execute('bash', [
  '-ec',
  'docker compose exec -T --user postgres postgres psql -X -v ON_ERROR_STOP=1 -At '
      '-v candidate_sha256="\$1" -U postgres -d correlia < upgrade-check.sql',
  'check',
  candidate,
]);

Future<void> _writePending(EvaluationInstall install, String name) async {
  final snapshot = await install.sql(
    'SELECT "snapshotId" FROM ingest_active_config',
  );
  final raw = jsonEncode(fixturePayload(name)).replaceAll("'", "''");
  final inserted = await install.sql('''
    BEGIN;
    INSERT INTO raw_inbox(observed_at, raw_id, source_id, body, body_sha256, content_type, config_snapshot_id)
    VALUES(now(), '2fcbe6cd-e0c9-44f9-9422-3833b79147e5', '$_source', convert_to('$raw', 'UTF8'),
      encode(sha256(convert_to('$raw', 'UTF8')), 'hex'), 'application/json', '$snapshot');
    SELECT correlia_storage_settle('accept');
    COMMIT;
  ''');
  expect(inserted.split('\n'), contains('t'));
}

Future<void> _archive(
  EvaluationInstall install,
  String volume,
  String file,
  String image,
) async {
  final result = await install.execute('bash', [
    '-ec',
    r'''
set -o noclobber
umask 077
docker volume inspect "$1" > /dev/null
docker run --rm --name "${COMPOSE_PROJECT_NAME}-archive" --pull never --network none --user 0:0 --entrypoint tar \
  --mount "type=volume,source=$1,target=/state,readonly" "$3" \
  --numeric-owner -cpf - -C /state . > "$2"
tar -tf "$2" >/dev/null
''',
    'archive',
    '${install.project}_$volume',
    file,
    image,
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
}

Future<ProcessResult> _restore(
  EvaluationInstall install,
  String image,
) => install.execute('bash', [
  '-ec',
  r'''
sha256sum --check volumes.sha256
tar -tf postgres-before.tar >/dev/null
tar -tf nats-before.tar >/dev/null
docker volume rm "${COMPOSE_PROJECT_NAME}_postgres-data" "${COMPOSE_PROJECT_NAME}_nats-data"
docker compose create --no-build --pull never postgres nats
for kind in postgres nats; do
  docker run --rm -i --name "${COMPOSE_PROJECT_NAME}-$kind-restore" --pull never --network none --user 0:0 --entrypoint tar \
    --mount "type=volume,source=${COMPOSE_PROJECT_NAME}_${kind}-data,target=/state" \
    "$1" --numeric-owner --same-owner -xpf - -C /state < "$kind-before.tar"
done
''',
  'restore',
  image,
]);

Future<void> _setup(EvaluationInstall install) async {
  final result = await install.setup();
  expect(result.exitCode, 0, reason: '${result.stderr}');
}

/// The private files and volumes an upgrade must keep.
Future<(Map<String, String>, String)> _kept(
  EvaluationInstall install,
) async => (
  install.privateFiles(),
  '${(await install.execute('docker', ['volume', 'ls', '-q', '--filter', 'label=com.docker.compose.project=${install.project}'])).stdout}',
);

/// Starts an install made before sign-in on this bundle: the start stops at
/// Compose's mount check naming the inbox password file (D33) and changes
/// nothing, setup adds only the inbox password, and then the stack starts.
Future<void> _gainInboxPassword(EvaluationInstall install) async {
  final (files, volumes) = await _kept(install);
  expect(files.keys, isNot(contains(inboxPasswordName)));
  await install.expectStoppedAtInboxMount(
    await install.compose(['up', '--wait']),
  );
  final (filesNow, volumesNow) = await _kept(install);
  expect(filesNow, files);
  expect(volumesNow, volumes);
  await _setup(install);
  final (after, volumesAfter) = await _kept(install);
  expect(after.keys.toSet().difference(files.keys.toSet()), {
    inboxPasswordName,
  });
  for (final entry in files.entries) {
    expect(after[entry.key], entry.value, reason: entry.key);
  }
  expect(volumesAfter, volumes);
  await install.checked(['up', '--wait']);
}

void main() {
  test('offline_0026_upgrade_keeps_incident_and_restores_physical_state', () async {
    final install = await EvaluationInstall.create();
    final candidate = _image(install);
    await install.copyBundle(_oldBundle('same-plugin'));
    final old = _image(install);
    expect(old, isNot(candidate));
    expect(await _digest(install, old), await _digest(install, candidate));
    await install.start();
    expect(
      await install.sql('SELECT max(version) FROM correlia_schema_versions'),
      '25',
    );
    const name = 'BeforeOfflineUpgrade';
    final started = DateTime.now().toUtc().subtract(const Duration(seconds: 5));
    await _fixture(install, name, startsAt: started);
    final before = await _incidence(install, name);
    final alert = await install.sql(
      'SELECT alert_id FROM incident_alerts WHERE incident_id=$before',
    );
    expect(alert, matches(RegExp(r'^[1-9][0-9]*$')));
    await _waitForOutput(install, name);
    final output = await _message(install, name);
    await _fixture(
      install,
      name,
      startsAt: started,
      endsAt: started.add(const Duration(seconds: 1)),
    );
    await install.observe(() async {
      final status = await install.sql(
        'SELECT status FROM incidents WHERE id=$before',
      );
      return status == 'resolved' ? true : null;
    });
    await _fixture(
      install,
      name,
      startsAt: started.add(const Duration(seconds: 2)),
    );
    await install.observe(() async {
      final reopened = await install.sql("""
        SELECT EXISTS (SELECT FROM activity
          WHERE entity_kind='incident' AND entity_id=$before AND change_kind='reopened');
      """);
      return reopened == 't' ? true : null;
    });
    final identity = await install.sql("SELECT 'raw_inbox'::regclass::oid");
    await install.checked(['stop', 'host-relay', 'inside-relay', 'correlia']);
    await _writePending(install, 'PendingAtBackup');
    final clear = await _drain(install, await _digest(install, candidate));
    expect(clear.exitCode, 0, reason: '${clear.stderr}');
    await install.checked(['stop', 'nats', 'postgres']);
    await _archive(install, 'postgres-data', 'postgres-before.tar', old);
    await _archive(install, 'nats-data', 'nats-before.tar', old);
    final manifest = await install.execute('sha256sum', [
      'postgres-before.tar',
      'nats-before.tar',
    ]);
    expect(manifest.exitCode, 0, reason: '${manifest.stderr}');
    await install.file('volumes.sha256').writeAsString('${manifest.stdout}');
    final files = install.privateFiles();
    await install.checked(['down']);
    await install.copyBundle(_currentBundle);
    await _gainInboxPassword(install);
    final anonymous = await install.http(
      18080,
      '/incidentConsole/snapshot',
      payload: {},
      anonymous: true,
    );
    expect(anonymous.status, 401);
    expect(anonymous.body, isEmpty);
    await install.signIn();
    expect(
      await install.sql(
        'SELECT count(*) FROM correlia_schema_versions WHERE version=26',
      ),
      '1',
    );
    final snapshot = await install.http(
      18080,
      '/incidentConsole/snapshot',
      payload: {},
    );
    expect(snapshot.status, 200);
    final window = jsonDecode(snapshot.body) as Map<String, Object?>;
    final rows = (window['rows']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final oldIncident = rows.singleWhere((row) => row['id'] == before);
    expect(oldIncident, containsPair('status', 'open'));
    expect(oldIncident, containsPair('wasReopened', true));
    expect(oldIncident['reopenedAt'], isNull);
    expect(oldIncident['previousResolveAt'], isNull);
    final members = await install.http(
      18080,
      '/incidentConsole/members',
      payload: {'incidentId': before},
    );
    expect(members.status, 200);
    final page = jsonDecode(members.body) as Map<String, Object?>;
    final member =
        (page['rows']! as List<Object?>).single as Map<String, Object?>;
    expect(member, containsPair('alertId', alert));
    expect(member, containsPair('active', true));
    expect(member['summary'], contains(name));
    expect(await _message(install, name), output);
    await _waitForOutput(install, 'PendingAtBackup');
    await install.checked(['stop', 'host-relay', 'inside-relay', 'correlia']);
    await _writePending(install, 'OldWriterMustNotFinish');
    final oldProcessor = await install.compose([
      'exec',
      '-T',
      '--user',
      'postgres',
      'postgres',
      'psql',
      '-X',
      '-v',
      'ON_ERROR_STOP=1',
      '-At',
      '-U',
      'postgres',
      '-d',
      'correlia',
      '-c',
      "SET correlia.processor_version='1'; UPDATE raw_inbox SET attempt_count=attempt_count "
          "WHERE raw_id='2fcbe6cd-e0c9-44f9-9422-3833b79147e5' AND status='pending';",
    ]);
    expect(oldProcessor.exitCode, isNot(0));
    expect('${oldProcessor.stderr}', contains('outdated pipeline processor'));
    final oldOperator = await install.compose([
      'exec',
      '-T',
      '--user',
      'postgres',
      'postgres',
      'psql',
      '-X',
      '-v',
      'ON_ERROR_STOP=1',
      '-At',
      '-U',
      'postgres',
      '-d',
      'correlia',
      '-c',
      "INSERT INTO incident_operator_requests(actor_ref,request_id,request_hash,created_at,deadline,result) "
          "VALUES('old-fixture','c2f608af-b8f2-4aff-aff0-6a9c10f92c66',sha256('fixture'),now(),now()+interval '1 hour','{}');",
    ]);
    expect(oldOperator.exitCode, isNot(0));
    expect(
      '${oldOperator.stderr}',
      contains('outdated incident operator writer'),
    );
    expect(
      await install.sql(
        "SELECT count(*) FROM incident_operator_requests WHERE actor_ref='old-fixture'",
      ),
      '0',
    );
    expect(
      await install.sql(
        "SELECT count(*) FROM raw_inbox WHERE status='pending'",
      ),
      '1',
    );
    await install.checked(['down']);
    await install.checked(['up', '--wait']);
    expect(
      await install.sql(
        'SELECT count(*) FROM correlia_schema_versions WHERE version=26',
      ),
      '1',
    );
    await install.checked(['down']);
    await _archive(
      install,
      'postgres-data',
      'postgres-upgraded.tar',
      candidate,
    );
    await _archive(install, 'nats-data', 'nats-upgraded.tar', candidate);
    await install.copyBundle(_oldBundle('same-plugin'));
    Future<void> checkVolumes({required bool mark}) async {
      for (final volume in ['postgres-data', 'nats-data']) {
        final named = '${install.project}_$volume';
        final result = await install.execute('docker', [
          'run',
          '--rm',
          '--name',
          '$named-restore-witness',
          '--pull',
          'never',
          '--network',
          'none',
          '--user',
          '0:0',
          '--entrypoint',
          '/bin/sh',
          '--mount',
          'type=volume,source=$named,target=/state${mark ? '' : ',readonly'}',
          old,
          '-ec',
          mark
              ? 'printf current-volume > /state/.restore-witness'
              : 'test "\$(cat /state/.restore-witness)" = current-volume',
        ]);
        expect(result.exitCode, 0, reason: '$named: ${result.stderr}');
      }
    }

    await checkVolumes(mark: true);
    const changed = 'unexpected-archive-member';
    await install.file(changed).writeAsString('unexpected archive contents');
    Future<void> flipArchiveData(String name) async {
      final appended = await install.execute('tar', ['-rf', name, changed]);
      expect(appended.exitCode, 0, reason: '${appended.stderr}');
      final listing = await install.execute('tar', ['-tf', name, changed]);
      expect(listing.exitCode, 0, reason: '${listing.stderr}');
    }

    for (final name in ['postgres-before.tar', 'nats-before.tar']) {
      final archive = install.file(name);
      final saved = await archive.rename('${archive.path}.saved');
      try {
        Future<void> checkRefusal() async {
          final refusal = await _restore(install, old);
          expect(refusal.exitCode, isNot(0), reason: name);
          expect('${refusal.stdout}', contains('$name: FAILED'));
          await checkVolumes(mark: false);
        }

        await checkRefusal();
        await archive.writeAsString('not a tar archive');
        await checkRefusal();
        await saved.copy(archive.path);
        await flipArchiveData(name);
        await checkRefusal();
      } finally {
        await saved.rename(archive.path);
      }
    }
    final restored = await _restore(install, old);
    expect(restored.exitCode, 0, reason: '${restored.stderr}');
    await install.checked(['up', '--wait']);
    expect(
      await install.sql('SELECT max(version) FROM correlia_schema_versions'),
      '25',
    );
    expect(await install.sql("SELECT 'raw_inbox'::regclass::oid"), identity);
    expect(await _incidence(install, 'BeforeOfflineUpgrade'), before);
    expect(await _message(install, 'BeforeOfflineUpgrade'), output);
    await _waitForOutput(install, 'PendingAtBackup');
    final after = install.privateFiles();
    for (final entry in files.entries) {
      expect(after[entry.key] == entry.value, isTrue, reason: entry.key);
    }
    await install.checked(['stop', 'host-relay', 'inside-relay', 'correlia']);
    await install.sql("""
      SELECT correlia_maintain('raw', max(observed_at) + interval '31 days', 100)
      FROM raw_inbox WHERE status='done';
    """);
    expect(
      await install.sql("SELECT count(*) FROM raw_inbox WHERE status='done'"),
      '0',
    );
    await install.checked(['down']);
    await install.copyBundle(_currentBundle);
    await install.checked(['up', '--wait']);
    // The restored volumes predate accounts, so the earlier session is gone.
    await install.signIn(address: 'restored-admin@evaluation.invalid');
    final state = await install.http(
      18080,
      '/incidentConsole/snapshot',
      payload: {},
    );
    expect(state.status, 200);
    final data = jsonDecode(state.body) as Map<String, Object?>;
    final cursor = data['cursor']! as String;
    await _fixture(install, 'AfterPhysicalRestore');
    final afterRestore = await _incidence(install, 'AfterPhysicalRestore');
    final visible = await install.observe(() async {
      final result = await install.http(
        18080,
        '/incidentConsole/feed',
        payload: {'cursor': cursor, 'limit': 100},
      );
      expect(result.status, 200);
      final page = jsonDecode(result.body) as Map<String, Object?>;
      final entries = page['entries']! as List<Object?>;
      return entries.isEmpty || page['heldBack'] == true ? null : page;
    });
    expect(visible, containsPair('heldBack', false));
    expect(
      (await install.http(
        18080,
        '/incidentConsole/members',
        payload: {'incidentId': afterRestore},
      )).status,
      200,
    );
  }, timeout: const Timeout(Duration(minutes: 14)));
  test('failed_migration_keeps_legacy_data_and_relays_closed', () async {
    final install = await EvaluationInstall.create();
    await install.copyBundle(_oldBundle('same-plugin'));
    await install.start();
    const name = 'BeforeFailed0026';
    await _fixture(install, name);
    final incident = await _incidence(install, name);
    await _waitForOutput(install, name);
    final output = await _message(install, name);
    final active = await install.sql(
      'SELECT "snapshotId" FROM ingest_active_config',
    );
    final credentials = install.privateFiles();

    await install.checked(['stop', 'host-relay', 'inside-relay', 'correlia']);
    await install.sql(
      'CREATE INDEX activity_incident_console_visible_idx ON activity(id)',
    );
    await install.checked(['down']);
    await install.copyBundle(_currentBundle);
    await _setup(install);
    final failed = await install.compose(['up', '--wait']);
    expect(failed.exitCode, isNot(0));
    final logs = await install.checked(['logs', 'correlia']);
    expect(logs, contains('upgrade check passed'));
    expect(logs, contains('Schema step 26 failed:'));
    expect(logs.contains('activity_incident_console_visible_idx'), isFalse);
    for (final file in [
      'postgres.password',
      'alertmanager.bearer',
      'storage.key',
    ]) {
      expect(
        logs.contains(install.file('.private/$file').readAsStringSync().trim()),
        isFalse,
        reason: 'startup leaked $file',
      );
    }
    expect(
      await install.checked(['ps', '-q', 'host-relay', 'inside-relay']),
      isEmpty,
    );
    expect(
      await install.sql('SELECT max(version) FROM correlia_schema_versions'),
      '25',
    );
    expect(
      await install.sql(
        "SELECT to_regprocedure('correlia_console_visible(text)') IS NULL",
      ),
      't',
    );
    expect(
      await install.sql('SELECT "snapshotId" FROM ingest_active_config'),
      active,
    );
    expect(await _incidence(install, name), incident);
    expect(await _message(install, name), output);

    await install.sql('DROP INDEX activity_incident_console_visible_idx');
    await install.checked(['up', '--wait']);
    expect(
      await install.sql('SELECT max(version) FROM correlia_schema_versions'),
      '26',
    );
    expect(await _incidence(install, name), incident);
    expect(await _message(install, name), output);
    final after = install.privateFiles();
    for (final entry in credentials.entries) {
      expect(after[entry.key] == entry.value, isTrue, reason: entry.key);
    }
  }, timeout: _guard);

  test('old_plugin_replay_then_new_plugin_publishes', () async {
    final install = await EvaluationInstall.create();
    final candidate = _image(install);
    await install.copyBundle(_oldBundle('different-plugin'));
    final old = _image(install);
    final oldPin = await _digest(install, old);
    final newPin = await _digest(install, candidate);
    expect(oldPin, isNot(newPin));
    expect((await install.setup()).exitCode, 0);
    final ops = await install.execute('./setup', ['queue-ops']);
    expect(ops.exitCode, 0, reason: '${ops.stderr}');
    await install.checked([
      '-f',
      'compose.yaml',
      '-f',
      'compose.queue-ops.yaml',
      'up',
      '--wait',
    ]);
    await _holdOutput(install);
    await _fixture(install, 'ReplayOnOldPlugin');
    final incident = await _incidence(install, 'ReplayOnOldPlugin');
    final occurrences = await _dead(install, 'ReplayOnOldPlugin', incident);
    final blocked = await _drain(install, newPin);
    expect(blocked.exitCode, isNot(0));
    expect('${blocked.stderr}', contains('replayable output'));
    final active = await install.sql(
      'SELECT "snapshotId" FROM ingest_active_config',
    );
    final config = install.file('ingest.yaml');
    final original = await config.readAsString();
    final updated = original
        .replaceFirst('revision: 1', 'revision: 2')
        .replaceFirst(
          'expected_active_snapshot: null',
          'expected_active_snapshot: $active',
        )
        .replaceFirst(oldPin, newPin);
    await install.checked(['down']);
    await install.copyBundle(_currentBundle);
    await _setup(install);
    await config.writeAsString(updated);
    final refused = await install.compose(['up', '--wait']);
    expect(refused.exitCode, isNot(0));
    expect(
      await install.checked(['logs', 'correlia']),
      contains('replayable output'),
    );
    expect(
      await install.sql('SELECT max(version) FROM correlia_schema_versions'),
      '25',
    );
    expect(
      await install.sql('SELECT "snapshotId" FROM ingest_active_config'),
      active,
    );
    await install.checked(['down']);
    await install.copyBundle(_oldBundle('different-plugin'));
    await config.writeAsString(original);
    await install.checked([
      '-f',
      'compose.yaml',
      '-f',
      'compose.queue-ops.yaml',
      'up',
      '--wait',
    ]);
    await _releaseOutput(install);
    final header =
        (await install
                .file('.private/queue-authorization.header')
                .readAsString())
            .trim();
    final bearer = header.substring('Authorization: Bearer '.length);
    final listed = await install.http(
      18080,
      '/deadLetter/list',
      payload: {
        'filter': {'kind': 'delivery'},
        'limit': 10,
      },
      bearer: bearer,
    );
    expect(listed.status, 200);
    final page = jsonDecode(listed.body) as Map<String, Object?>;
    final failures = (page['failures']! as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(
      failures.map((failure) => failure['occurrence']),
      unorderedEquals(occurrences),
    );
    for (final failure in failures) {
      final id = failure['occurrence'];
      final replayed = await install.http(
        18080,
        '/deadLetter/replay',
        payload: {'kind': 'delivery', 'occurrence': id},
        bearer: bearer,
      );
      expect(replayed.status, 200);
    }
    await _waitForOutput(install, 'ReplayOnOldPlugin');
    final oldMessage = await _message(install, 'ReplayOnOldPlugin');
    await install.observe(() async {
      final result = await _drain(install, newPin);
      return result.exitCode == 0 ? true : null;
    });
    await install.checked(['down']);
    await _archive(install, 'postgres-data', 'postgres-before.tar', old);
    await _archive(install, 'nats-data', 'nats-before.tar', old);
    await install.copyBundle(_currentBundle);
    await _setup(install);
    await install.file('ingest.yaml').writeAsString(updated);
    await install.checked(['up', '--wait']);
    expect(
      await install.sql('SELECT max(version) FROM correlia_schema_versions'),
      '26',
    );
    expect(await _message(install, 'ReplayOnOldPlugin'), oldMessage);
    await _fixture(install, 'PublishedOnNewPlugin');
    await _waitForOutput(install, 'PublishedOnNewPlugin');
    expect(await _message(install, 'PublishedOnNewPlugin'), isNot(oldMessage));
    await install.checked(['down']);
    await install.checked(['up', '--wait']);
    expect(await _message(install, 'ReplayOnOldPlugin'), oldMessage);
  }, timeout: const Timeout(Duration(minutes: 14)));

  test(
    'normal_dead_letter_expiry_unblocks_upgrade_without_acknowledgement',
    () async {
      final install = await EvaluationInstall.create();
      final candidate = _image(install);
      await install.copyBundle(_oldBundle('different-plugin'));
      final newPin = await _digest(install, candidate);
      await install.start();
      await _holdOutput(install);
      await _fixture(install, 'ExpiredOnOldPlugin');
      final incident = await _incidence(install, 'ExpiredOnOldPlugin');
      await _dead(install, 'ExpiredOnOldPlugin', incident);
      expect((await _drain(install, newPin)).exitCode, isNot(0));
      await install.checked(['stop', 'host-relay', 'inside-relay', 'correlia']);
      expect(
        await install.sql("""
      SELECT correlia_maintain('expiry', max(failed_at) + interval '14 days', 100)
      FROM pipeline_dead_letter
      WHERE kind='delivery';
    """),
        '${_initialOutputs.length}',
      );
      expect(
        await install.sql(
          "SELECT count(*) FROM outbox WHERE status='discarded'",
        ),
        '${_initialOutputs.length}',
      );
      expect(
        await install.sql(
          "SELECT count(*) FROM outbox WHERE status='delivered'",
        ),
        '0',
      );
      expect(
        await install.sql(
          "SELECT count(*) FROM activity WHERE change_kind='dead_letter_expired'",
        ),
        '1',
      );
      expect(await _incidence(install, 'ExpiredOnOldPlugin'), incident);
      final clear = await _drain(install, newPin);
      expect(clear.exitCode, 0, reason: '${clear.stderr}');
    },
    timeout: _guard,
  );

  test(
    'queued_and_delivering_plugin_intents_refuse_binary_replacement',
    () async {
      final install = await EvaluationInstall.create();
      final candidate = await _digest(install, _image(install));
      await install.copyBundle(_oldBundle('different-plugin'));
      final old = await _digest(install, _image(install));
      expect(candidate, isNot(old));
      await install.start();
      await _fixture(install, 'PinnedOutput');
      await _waitForOutput(install, 'PinnedOutput');
      await install.checked(['stop', 'host-relay', 'inside-relay', 'correlia']);
      for (final state in ['queued', 'delivering']) {
        final lease = state == 'queued'
            ? 'NULL'
            : "correlia_now() + interval '30 seconds'";
        final claim = state == 'queued'
            ? 'NULL'
            : "'a7ef0896-4ff9-471d-a922-7ba386af1de2'";
        // Use the real intents from the old plugin, but set their state offline
        // so no running relay can change it before the candidate's check.
        await install.sql("""
        UPDATE outbox SET status='$state', terminal_at=NULL, next_attempt_at=NULL,
          dead_reason=NULL, lease_until=$lease, claim_id=$claim
        WHERE output_kind='plugin';
      """);
        final identities = await install.sql("""
        SELECT delivery_id FROM outbox WHERE status='$state' ORDER BY delivery_id;
      """);
        expect(identities.split('\n'), hasLength(_initialOutputs.length));
        final same = await _drain(install, old);
        expect(same.exitCode, 0, reason: '${same.stderr}');
        final replaced = await _drain(install, candidate);
        expect(replaced.exitCode, isNot(0), reason: state);
        expect('${replaced.stderr}', contains('replayable output'));
        expect(
          await install.sql("""
        SELECT delivery_id FROM outbox WHERE status='$state' ORDER BY delivery_id;
      """),
          identities,
        );
      }
      expect(
        await install.sql('SELECT max(version) FROM correlia_schema_versions'),
        '25',
      );
    },
    timeout: _guard,
  );

  test('unfinished_old_pin_or_incorrect_candidate_blocks_migration', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final old = await _digest(install, _image(install));
    await install.checked(['stop', 'host-relay', 'inside-relay', 'correlia']);
    await _writePending(install, 'PinnedBeforeUpgrade');
    final same = await _drain(install, old);
    expect(same.exitCode, 0, reason: '${same.stderr}');
    final different = await _drain(
      install,
      old.startsWith('0') ? 'a' * 64 : '0' * 64,
    );
    expect(different.exitCode, isNot(0));
    expect(
      '${different.stderr}',
      contains('pending raw input pins a different output-nats executable'),
    );
    expect(
      await install.sql(
        "SELECT status FROM raw_inbox WHERE raw_id='2fcbe6cd-e0c9-44f9-9422-3833b79147e5'",
      ),
      'pending',
    );
    final config = install.file('ingest.yaml');
    await config.writeAsString(
      (await config.readAsString()).replaceFirst(old, '0' * 64),
    );
    await install.checked(['down']);
    final rejected = await install.compose(['up', '--wait']);
    expect(rejected.exitCode, isNot(0));
    expect(
      await install.checked(['logs', 'preflight']),
      contains('plugin pin does not match'),
    );
  }, timeout: _guard);

  test('PK36 upgrading an install made before this change', () async {
    final install = await EvaluationInstall.create();
    await install.copyBundle(_oldBundle('same-plugin'));
    await install.start();
    await install.checked(['down']);
    await install.copyBundle(_currentBundle);
    await _gainInboxPassword(install);
    await install.signIn();
    expect(
      (await install.http(
        18080,
        '/incidentConsole/snapshot',
        payload: {},
      )).status,
      200,
    );
  }, timeout: _guard);

  test('PK36b start before setup, interruption and races', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final inbox = install.file('.private/$inboxPasswordName');
    final (files, volumes) = await _kept(install);
    await install.checked(['down']);

    // A setup killed before its rename leaves only its scratch file, and
    // start stops at Compose's mount check naming the missing file (D33).
    await inbox.delete();
    final scratch = install.file('.private/.inbox-interrupted');
    await scratch.writeAsString('evaluation:');
    await install.execute('chmod', ['600', scratch.path]);
    await install.expectStoppedAtInboxMount(
      await install.compose(['up', '--wait']),
    );
    await scratch.delete();

    // Two setups at once write exactly one value, and both succeed.
    final racing = await Future.wait([install.setup(), install.setup()]);
    for (final result in racing) {
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }
    final first = await inbox.readAsString();
    expect(first, matches(RegExp(r'^evaluation:[A-Za-z0-9_-]{43}\n$')));
    expect((await _kept(install)).$1, {
      ...files,
      inboxPasswordName: base64Encode(utf8.encode(first)),
    });

    // A deleted inbox password is replaced by a new one and nothing else.
    await inbox.delete();
    await _setup(install);
    final second = await inbox.readAsString();
    expect(second, isNot(first));
    final (after, volumesAfter) = await _kept(install);
    expect(after, {
      ...files,
      inboxPasswordName: base64Encode(utf8.encode(second)),
    });
    expect(volumesAfter, volumes);
    await install.checked(['up', '--wait']);
    await install.signIn();
  }, timeout: _guard);

  test('PK36c another credential is missing too', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    await install.checked(['down']);
    await install.file('.private/$inboxPasswordName').delete();
    await install.file('.private/postgres.password').delete();
    final refused = await install.setup();
    expect(refused.exitCode, isNot(0));
    expect('${refused.stderr}', contains('postgres.password'));
    expect(
      install.file('.private/$inboxPasswordName').existsSync(),
      isFalse,
    );
  }, timeout: _guard);
}
