import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';

import 'install.dart';

const _guard = Timeout(Duration(minutes: 14));
final _currentBundle = Platform.environment['CORRELIA_EVAL_TEST_BUNDLE']!;
final _previousBundles = Platform.environment['CORRELIA_EVAL_PREVIOUS_BUNDLES'];
final _proxy = File('evaluation/test/commit_drop_proxy.py').absolute.path;

/// The bundle before this change, which has no people tables.
String _previousBundle() =>
    '${_previousBundles ?? (throw StateError('Load the previous bundle fixtures'))}/same-plugin';

String _image(EvaluationInstall install) =>
    install.file('image-reference').readAsStringSync().trim();

/// Stops the stack and archives both stopped data volumes as `<tag>-*.tar`.
Future<void> _backup(EvaluationInstall install, String tag) async {
  await install.checked(['stop']);
  for (final kind in ['postgres', 'nats']) {
    final result = await install.execute('bash', [
      '-ec',
      r'''
set -o noclobber
umask 077
docker run --rm --name "${COMPOSE_PROJECT_NAME}-archive" --pull never --network none --user 0:0 --entrypoint tar \
  --mount "type=volume,source=$1,target=/state,readonly" "$3" \
  --numeric-owner -cpf - -C /state . > "$2"
''',
      'archive',
      '${install.project}_$kind-data',
      '$tag-$kind.tar',
      _image(install),
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }
}

/// Replaces both data volumes with the `<tag>` archives, starting nothing.
Future<void> _restoreVolumes(EvaluationInstall install, String tag) async {
  await install.checked(['down']);
  final result = await install.execute('bash', [
    '-ec',
    r'''
docker volume rm "${COMPOSE_PROJECT_NAME}_postgres-data" "${COMPOSE_PROJECT_NAME}_nats-data"
docker compose create --no-build --pull never postgres nats
for kind in postgres nats; do
  docker run --rm -i --name "${COMPOSE_PROJECT_NAME}-$kind-restore" --pull never --network none --user 0:0 --entrypoint tar \
    --mount "type=volume,source=${COMPOSE_PROJECT_NAME}_${kind}-data,target=/state" \
    "$1" --numeric-owner --same-owner -xpf - -C /state < "$2-$kind.tar"
done
''',
    'restore',
    _image(install),
    tag,
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
}

/// Starts only PostgreSQL, as the restore steps do before the reset.
Future<void> _startDatabaseOnly(EvaluationInstall install) async {
  await install.checked(['up', '--wait', 'postgres']);
  _expectOnlyDatabase(await install.services());
}

/// No Correlia server, relay, broker or catcher container runs. The
/// restore steps create the broker's container without starting it.
void _expectOnlyDatabase(Map<String, Map<String, Object?>> services) {
  expect(
    {
      for (final MapEntry(:key, :value) in services.entries)
        if (value['State'] == 'running') key,
    },
    {'postgres'},
    reason: 'only PostgreSQL may run before the reset exits 0',
  );
}

/// Runs the shipped reset in a one-off container, as the restore steps do.
Future<ProcessResult> _reset(
  EvaluationInstall install, {
  Map<String, String> environment = const {},
}) => install.compose([
  'run',
  '--rm',
  '--no-deps',
  for (final MapEntry(:key, :value) in environment.entries) ...[
    '-e',
    '$key=$value',
  ],
  '--entrypoint',
  '/bin/sh',
  'correlia',
  '/install/reset-sessions',
]);

/// Sessions in the database that have not ended.
Future<int> _liveSessions(EvaluationInstall install) async => int.parse(
  await install.sql(
    'SELECT count(*) FROM person_session WHERE "endedAt" IS NULL',
  ),
);

/// The status a list read gets with [cookie].
Future<int> _readWith(EvaluationInstall install, String cookie) async =>
    (await install.http(
      18080,
      '/alertConsole/snapshot',
      payload: {},
      cookie: cookie,
    )).status;

/// Runs the commit-dropping proxy in PostgreSQL's namespace until teardown.
Future<void> _proxyDropping(EvaluationInstall install, String mode) async {
  final database = (await install.checked(['ps', '-q', 'postgres'])).trim();
  final name = '${install.project}-commit-proxy';
  final started = await install.execute('docker', [
    'run',
    '-d',
    '--name',
    name,
    '--network',
    'container:$database',
    '--mount',
    'type=bind,source=$_proxy,target=/proxy.py,readonly',
    pythonImage,
    'python',
    '-u',
    '/proxy.py',
    mode,
  ]);
  expect(started.exitCode, 0, reason: '${started.stderr}');
  addTearDown(() => install.execute('docker', ['rm', '-f', name]));
  await install.observe(() async {
    final logs = await install.execute('docker', ['logs', name]);
    return '${logs.stdout}'.contains('ready') ? true : null;
  });
}

String _secret() => base64Url
    .encode(List.generate(32, (_) => Random.secure().nextInt(256)))
    .replaceAll('=', '');

void main() {
  test('PK37 a restore does not revive ended sessions', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    await install.signIn();
    final admin = install.session!;
    final person = install.person!;
    await install.invite('viewer@evaluation.invalid', 'viewer');
    final asked = await install.http(
      18080,
      '/signIn/requestCode',
      payload: {'address': 'viewer@evaluation.invalid'},
      anonymous: true,
    );
    expect(asked.status, 200, reason: asked.body);
    final pending = await install.codeFor('viewer@evaluation.invalid');
    await _backup(install, 'after-admin');

    // After the backup, the admin signs out.
    await install.checked(['up', '--wait']);
    final out = await install.http(
      18080,
      '/signIn/signOut',
      payload: {
        'expectedSession': person['sessionHandle'],
        'expectedInstallation': person['installationId'],
      },
    );
    expect(out.status, 200, reason: out.body);
    expect(await _readWith(install, admin), 401);

    await _restoreVolumes(install, 'after-admin');
    await _startDatabaseOnly(install);
    expect(await _liveSessions(install), 1, reason: 'the backup holds it');
    final reset = await _reset(install);
    expect(reset.exitCode, 0, reason: '${reset.stderr}');
    expect('${reset.stdout}', contains('Ended 1 sessions'));
    // The reset stages its own inputs and starts no other Correlia process.
    expect('${reset.stdout}${reset.stderr}', isNot(contains('upgrade')));
    _expectOnlyDatabase(await install.services());
    expect(await _liveSessions(install), 0);

    await install.checked(['up', '--wait']);
    expect(await _readWith(install, admin), 401);
    final entered = await install.http(
      18080,
      '/signIn/enterCode',
      payload: {'address': 'viewer@evaluation.invalid', 'code': pending},
      anonymous: true,
    );
    expect(entered.status, isNot(200));
    expect(entered.setCookie, isEmpty);
    final fresh = await install.signInWithCode('admin@evaluation.invalid');
    expect(await _readWith(install, fresh), 200);
    final viewer = await install.signInWithCode('viewer@evaluation.invalid');
    expect(await _readWith(install, viewer), 200);
  }, timeout: _guard);

  test('PK37d a backup from before the first admin', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    final token = await install.firstAdminToken();
    const address = 'claimant@evaluation.invalid';
    final asked = await install.http(
      18080,
      '/firstAdmin/requestCode',
      payload: {'token': token, 'address': address},
      anonymous: true,
    );
    expect(asked.status, 200, reason: asked.body);
    final code = await install.codeFor(address);
    await _backup(install, 'claim');
    await _restoreVolumes(install, 'claim');
    await _startDatabaseOnly(install);
    final reset = await _reset(install);
    expect(reset.exitCode, 0, reason: '${reset.stderr}');
    await install.checked(['up', '--wait']);
    final entered = await install.http(
      18080,
      '/firstAdmin/enterCode',
      payload: {'token': token, 'address': address, 'code': code},
      anonymous: true,
    );
    expect(entered.status, isNot(200));
    expect(entered.setCookie, isEmpty);
    // The reset keeps the claims' shared limit; a minute after the voided
    // claim a new one may start.
    await install.sql(
      'UPDATE first_admin SET "claimLastAt" = "claimLastAt" - '
      "interval '61 seconds' WHERE slot = 1",
    );
    await install.signIn(address: 'first@evaluation.invalid');
    expect(await _readWith(install, install.session!), 200);
  }, timeout: _guard);

  test('PK37e a backup from before the people tables', () async {
    final install = await EvaluationInstall.create();
    await install.copyBundle(_previousBundle());
    await install.start();
    expect(await install.sql("SELECT to_regclass('person') IS NULL"), 't');
    await _backup(install, 'before-accounts');
    await install.checked(['down']);
    await install.copyBundle(_currentBundle);
    final setup = await install.setup();
    expect(setup.exitCode, 0, reason: '${setup.stderr}');
    await _restoreVolumes(install, 'before-accounts');
    await install.checked(['up', '--wait']);
    expect(await install.sql("SELECT to_regclass('person') IS NULL"), 'f');
    expect(await install.sql('SELECT count(*) FROM person'), '0');
    await install.signIn();
    expect(await _readWith(install, install.session!), 200);
  }, timeout: _guard);

  test('PK37f a rollback to the older bundle', () async {
    final install = await EvaluationInstall.create();
    await install.copyBundle(_previousBundle());
    await install.start();
    final before = await install.sql(
      'SELECT max(version) FROM correlia_schema_versions',
    );
    await _backup(install, 'pre-upgrade');
    await install.checked(['down']);
    await install.copyBundle(_currentBundle);
    final setup = await install.setup();
    expect(setup.exitCode, 0, reason: '${setup.stderr}');
    await install.checked(['up', '--wait']);
    await install.signIn();
    await install.checked(['down']);

    // The rollback puts back the previous bundle and its volumes and
    // starts them, with no reset and no access command.
    await install.copyBundle(_previousBundle());
    await _restoreVolumes(install, 'pre-upgrade');
    await install.checked(['up', '--wait']);
    expect(
      await install.sql('SELECT max(version) FROM correlia_schema_versions'),
      before,
    );
    expect(await install.sql("SELECT to_regclass('person') IS NULL"), 't');
    // The older build has the alert console and no incident console.
    final snapshot = await install.http(
      18080,
      '/alertConsole/snapshot',
      payload: {},
      anonymous: true,
    );
    expect(snapshot.status, 200, reason: 'the older stack reads as before');
  }, timeout: _guard);

  test('PK37b a failed reset keeps the stack down', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    await install.signIn();
    final admin = install.session!;
    await _backup(install, 'signed-in');
    await _restoreVolumes(install, 'signed-in');
    await _startDatabaseOnly(install);

    final unreachable = await _reset(
      install,
      environment: {'SERVERPOD_DATABASE_PORT': '1'},
    );
    expect(unreachable.exitCode, isNot(0));
    expect('${unreachable.stderr}', contains('not reachable'));
    expect('${unreachable.stderr}', contains('Nothing changed.'));
    _expectOnlyDatabase(await install.services());
    expect(await _liveSessions(install), 1);

    final passwords = install.file('.private/passwords.yaml');
    final original = await passwords.readAsString();
    final service = RegExp(r'serviceSecret: "([^"]+)"').firstMatch(original)!;
    await passwords.writeAsString(
      original.replaceFirst(service.group(1)!, _secret()),
    );
    final mismatch = await _reset(install);
    await passwords.writeAsString(original);
    expect(mismatch.exitCode, isNot(0));
    expect('${mismatch.stderr}', contains('key check'));
    expect('${mismatch.stderr}', contains('changed nothing'));
    _expectOnlyDatabase(await install.services());
    expect(await _liveSessions(install), 1);

    final fixed = await _reset(install);
    expect(fixed.exitCode, 0, reason: '${fixed.stderr}');
    await install.checked(['up', '--wait']);
    expect(await _readWith(install, admin), 401);
  }, timeout: _guard);

  test('PK37h a reset whose outcome is unknown', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    await install.signIn();
    await _backup(install, 'signed-in');
    for (final (mode, left) in [('dropped', 1), ('applied', 0)]) {
      await _restoreVolumes(install, 'signed-in');
      await _startDatabaseOnly(install);
      await _proxyDropping(install, mode);
      final reset = await _reset(
        install,
        environment: {'SERVERPOD_DATABASE_PORT': '15432'},
      );
      await install.execute('docker', [
        'rm',
        '-f',
        '${install.project}-commit-proxy',
      ]);
      expect(reset.exitCode, 1, reason: mode);
      final said = '${reset.stdout}${reset.stderr}';
      expect(said, contains('outcome is unknown'));
      expect(said, contains('cannot be read back'));
      expect(said, isNot(matches(RegExp('retry|rerun|run it again|ready'))));
      _expectOnlyDatabase(await install.services());
      expect(await _liveSessions(install), left, reason: mode);
    }
  }, timeout: _guard);

  test('PK37c the instructions say what comes back', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    await install.signIn();
    final admin = install.session!;
    const removed = 'second-admin@evaluation.invalid';
    const lowered = 'operator@evaluation.invalid';
    await install.invite(removed, 'admin');
    await install.invite(lowered, 'operator');
    final removedSession = await install.signInWithCode(removed);
    final loweredSession = await install.signInWithCode(lowered);
    install.session = admin;
    await _backup(install, 'before-changes');

    await install.checked(['up', '--wait']);
    final removedId = await install.personId(removed);
    final loweredId = await install.personId(lowered);
    expect(
      (await install.http(
        18080,
        '/people/remove',
        payload: {'personId': removedId},
      )).status,
      200,
    );
    expect(
      (await install.http(
        18080,
        '/people/changeRole',
        payload: {'personId': loweredId, 'role': 'viewer'},
      )).status,
      200,
    );

    await _restoreVolumes(install, 'before-changes');
    await _startDatabaseOnly(install);
    final reset = await _reset(install);
    expect(reset.exitCode, 0, reason: '${reset.stderr}');
    await install.checked(['up', '--wait']);
    expect(
      await install.sql(
        "SELECT state || ' ' || role FROM person WHERE id = $removedId",
      ),
      'active admin',
    );
    expect(
      await install.sql('SELECT role FROM person WHERE id = $loweredId'),
      'operator',
    );
    for (final cookie in [admin, removedSession, loweredSession]) {
      expect(await _readWith(install, cookie), 401);
    }
    // Ending sessions does not stop the restored admin from asking for a
    // code: people and roles are back as at the backup.
    final again = await install.signInWithCode(removed);
    expect(await _readWith(install, again), 200);
  }, timeout: _guard);
}
