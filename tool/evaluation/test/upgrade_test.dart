import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'install.dart';

const _source = 'a63282a7-6aa6-4d61-97c3-66ff84362db1';
const _guard = Timeout(Duration(minutes: 8));

void main() {
  test('unfinished_old_pin_or_incorrect_candidate_blocks_migration', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final snapshot = await install.sql(
      'SELECT "snapshotId" FROM ingest_active_config',
    );
    final image = install.file('image-reference').readAsStringSync().trim();
    final digest = await install.execute('docker', [
      'run',
      '--rm',
      '--network',
      'none',
      '--pull',
      'never',
      '--entrypoint',
      '/opt/correlia/evaluation',
      image,
      'plugin-digest',
    ]);
    expect(digest.exitCode, 0, reason: '${digest.stderr}');
    final old = '${digest.stdout}'.trim();
    expect(old, matches(RegExp(r'^[a-f0-9]{64}$')));
    await install.checked(['stop', 'host-relay', 'inside-relay', 'correlia']);
    final raw = jsonEncode(
      fixturePayload('PinnedBeforeUpgrade'),
    ).replaceAll("'", "''");
    await install.sql('''
      INSERT INTO raw_inbox(observed_at, raw_id, source_id, body, body_sha256, content_type, config_snapshot_id)
      VALUES(now(), '2fcbe6cd-e0c9-44f9-9422-3833b79147e5', '$_source', convert_to('$raw', 'UTF8'),
        encode(sha256(convert_to('$raw', 'UTF8')), 'hex'), 'application/json', '$snapshot');
    ''');

    Future<ProcessResult> gate(String candidate) => install.execute('bash', [
      '-ec',
      'docker compose exec -T postgres psql -X -v ON_ERROR_STOP=1 -At '
          '-v candidate_sha256="\$1" -U postgres -d correlia < upgrade-check.sql',
      'check',
      candidate,
    ]);
    final same = await gate(old);
    expect(same.exitCode, 0, reason: '${same.stderr}');
    final different = await gate(old.startsWith('0') ? 'a' * 64 : '0' * 64);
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
}
