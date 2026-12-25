import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'install.dart';

/// The files that setup creates, with their owners and modes.
const _layout = {
  'alertmanager.bearer': 'installer 600',
  'postgres.password': 'installer 600',
  'server': '10001 700',
  'server/passwords.yaml': '10001 600',
  'server/secrets.json': '10001 600',
  'server/storage.key': '10001 600',
};

/// A made-up secret of the same form as the ones setup creates.
String _canary(int offset) => base64UrlEncode(
  List.generate(32, (n) => offset * 32 + n),
).replaceAll('=', '');

Future<Map<String, Object?>> _rendered(
  EvaluationInstall install,
  List<String> args,
  Map<String, String> settings,
) async {
  final result = await install.compose([
    ...args,
    'config',
    '--format',
    'json',
  ], settings: settings);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  final layout = jsonDecode('${result.stdout}') as Map<String, Object?>;
  return (layout['services']! as Map<String, Object?>)['correlia']!
      as Map<String, Object?>;
}

/// The mail settings and the mail password mount that a service would get.
Map<String, Object?> _mail(Map<String, Object?> service) => {
  for (final MapEntry(:key, :value)
      in (service['environment']! as Map<String, Object?>).entries)
    if (key.startsWith('CORRELIA_SMTP')) key: value,
  for (final mount
      in (service['volumes']! as List).cast<Map<String, Object?>>())
    if ('${mount['source']}'.contains('smtp')) 'mount': mount['target'],
};

const _smtp = {
  'CORRELIA_SMTP_HOST': 'smtp.invalid',
  'CORRELIA_SMTP_PORT': '587',
  'CORRELIA_SMTP_SENDER': 'correlia@example.test',
  'CORRELIA_SMTP_USERNAME': 'mailer',
};

void main() {
  test('shell_setup_preserves_private_inputs', () async {
    final install = await EvaluationInstall.create();
    await install.prepare();
    final created = await install.privateFiles();
    final passwords = await install.readServerFile('passwords.yaml');
    final names = [
      'database',
      'serviceSecret',
      'emailSecretHashPepper',
      'serverSideSessionKeyHashPepper',
    ];
    final values = RegExp(
      '^production:\n${names.map((name) => '  $name: "([\\w-]{43})"\n').join()}\$',
    ).firstMatch(passwords)?.groups([1, 2, 3, 4]);
    expect(values != null, isTrue, reason: 'only the production passwords');
    final database =
        (await install.file('.private/postgres.password').readAsString())
            .trim();
    expect(values!.first == database, isTrue, reason: 'one database password');
    final bearer = await install.bearer();
    final secrets = jsonDecode(await install.readServerFile('secrets.json'));
    expect(
      secrets is Map &&
          secrets.length == 1 &&
          secrets['alertmanager'] == bearer,
      isTrue,
      reason: 'one webhook bearer',
    );
    final key = (await install.readServerFile('storage.key')).trim();
    final all = {...values.nonNulls, bearer, key};
    expect(all.length, 6, reason: 'every value is independent');
    // 32 bytes in unpadded base64url. A failed decode would print the value.
    final key32 = RegExp(r'^[\w-]{42}[AEIMQUYcgkosw048]$');
    expect(
      all.every(key32.hasMatch),
      isTrue,
      reason: 'every value is 32 bytes',
    );

    // As if setup had been interrupted before its last step.
    await install.file('ingest.yaml').delete();
    final repeated = await install.setup();
    expect(repeated.exitCode, 1);
    expect('${repeated.stderr}', contains('sudo rm -rf .private ingest.yaml'));
    expect(install.file('ingest.yaml').existsSync(), isFalse);
    final up = await install.compose(['up', '--wait']);
    expect(up.exitCode, isNot(0));
    expect(
      await install.checked(['ps', '-q', '--status', 'running', 'correlia']),
      isEmpty,
    );

    // Its volumes exist now, so new files would no longer fit the database.
    final volumes = await install.setup();
    expect(volumes.exitCode, 1);
    expect('${volumes.stderr}', contains('Restore the matching .private'));
    expect(await install.privateFiles(), created);
  }, timeout: const Timeout(Duration(minutes: 6)));

  test('setup_and_restart_keep_private_files_and_working_key', () async {
    final install = await EvaluationInstall.create();
    final first = await install.setup();
    expect(first.exitCode, 0, reason: '${first.stderr}');
    expect('${first.stdout}', contains('README.md'));
    final initial = await install.privateFiles();
    expect(
      initial.map(
        (name, value) => MapEntry(name, value.split(' ').take(2).join(' ')),
      ),
      _layout,
    );
    final mode = (await install.file('ingest.yaml').stat()).mode;
    expect(mode & 0x1ff, 0x1a4);
    await install.checked(['up', '--wait']);
    await install.checked(['stop']);
    await install.prepare();
    await install.checked(['down']);
    await install.checked(['up', '--wait']);
    expect(await install.privateFiles(), initial);
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('fresh private keys support real email sign-in', () async {
    final install = await EvaluationInstall.create();
    final first = await install.setup();
    expect(first.exitCode, 0, reason: '${first.stderr}');
    final files = await install.privateFiles();
    final original = await install.readServerFile('passwords.yaml');
    final peppers = [
      for (final field in [
        'emailSecretHashPepper',
        'serverSideSessionKeyHashPepper',
      ])
        RegExp('$field: "(.+)"').firstMatch(original)![1]!,
    ];
    expect(peppers.toSet().length, 2);

    Future<void> signInWithBrowser() async => expect(
      await install.browse('--sign-in'),
      contains('cookie survives reload but not sign-out'),
    );

    await install.withMail(['up', '--wait']);
    await install.claimAdmin(installer);
    await signInWithBrowser();
    await install.withMail(['stop']);
    final repeated = await install.setup();
    expect(repeated.exitCode, 0, reason: '${repeated.stderr}');
    expect(await install.privateFiles(), files);
    await install.withMail(['up', '--wait']);
    await signInWithBrowser();
    expect(await install.privateFiles(), files);

    final ids = (await install.withMail(['ps', '-a', '-q'])).trim().split('\n');
    final inspected = await install.execute('docker', ['inspect', ...ids]);
    expect(inspected.exitCode, 0);
    final built = await install.execute('docker', [
      'image',
      'inspect',
      install.image,
    ]);
    final logs = await install.withMail(['logs', '--no-log-prefix']);
    final printed = [
      for (final result in [first, repeated, inspected, built]) ...[
        result.stdout,
        result.stderr,
      ],
      logs,
    ].join();
    expect(peppers.any(printed.contains), isFalse);

    // The mailbox adds no way in or out: no published port, only loopback.
    final containers = (jsonDecode('${inspected.stdout}') as List)
        .cast<Map<String, dynamic>>();
    final mail = containers.singleWhere(
      (container) => '${container['Name']}'.contains('-mail-'),
    );
    final host = mail['HostConfig'] as Map<String, dynamic>;
    expect('${host['NetworkMode']}', startsWith('container:'));
    expect(host['PortBindings'], anyOf(isNull, isEmpty));
    for (final port in [1025, 8025]) {
      await expectLater(
        Socket.connect(InternetAddress.loopbackIPv4, port).then(
          (socket) => socket.destroy(),
        ),
        throwsA(isA<SocketException>()),
        reason: 'port $port',
      );
    }
    expect((await install.http(18082, '/incidents')).status, 200);
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('machine_token_cannot_maintain_queues', () async {
    final install = await EvaluationInstall.create();
    await install.start();
    expect(
      (await install.privateFiles()).keys,
      everyElement(isNot(contains('queue'))),
    );
    final mounted = await install.checked([
      ...['exec', '-T', 'correlia', 'ls', '/run/correlia'],
    ]);
    expect(mounted.trim().split('\n'), [
      'passwords.yaml',
      'secrets.json',
      'storage.key',
    ]);
    final machine = await install.bearer();
    for (final MapEntry(key: call, value: payload) in {
      'list': {
        'filter': {'kind': 'delivery'},
        'limit': 10,
      },
      'replay': {'kind': 'delivery', 'occurrence': 1},
    }.entries) {
      final refused = await install.http(
        18080,
        '/deadLetter/$call',
        payload: payload,
        bearer: machine,
      );
      expect(refused.status, 401, reason: call);
    }
  }, timeout: const Timeout(Duration(minutes: 6)));

  test('runtime_canaries_stay_out_of_container_metadata_and_logs', () async {
    final install = await EvaluationInstall.create();
    await install.prepare();
    final tokens = [for (var i = 1; i <= 6; i++) _canary(i)];
    final [database, service, webhook, key, email, session] = tokens;
    await install.writeServerFile(
      'passwords.yaml',
      'production:\n  database: "$database"\n  serviceSecret: "$service"\n'
          '  emailSecretHashPepper: "$email"\n'
          '  serverSideSessionKeyHashPepper: "$session"\n',
    );
    await install.writeServerFile(
      'secrets.json',
      jsonEncode({'alertmanager': webhook}),
    );
    await install.writeServerFile('storage.key', '$key\n');
    await install
        .file('.private/postgres.password')
        .writeAsString('$database\n');
    await install
        .file('.private/alertmanager.bearer')
        .writeAsString('$webhook\n');
    void assertNoCanaries(String captured) {
      expect(
        tokens.any(captured.contains),
        isFalse,
        reason: 'A runtime credential leaked outside its input file',
      );
    }

    Future<void> checkStart({required bool ready}) async {
      final result = ready
          ? await install.compose(['up', '--wait'])
          : await install.startDoomed();
      assertNoCanaries('${result.stdout}\n${result.stderr}');
      expect(result.exitCode == 0, ready, reason: 'Unexpected startup result');
      assertNoCanaries(await install.checked(['logs', '--no-log-prefix']));
      final ids = (await install.checked([
        'ps',
        '-a',
        '-q',
      ])).trim().split('\n');
      final inspected = await install.execute('docker', ['inspect', ...ids]);
      expect(inspected.exitCode, 0);
      assertNoCanaries('${inspected.stdout}\n${inspected.stderr}');
    }

    await checkStart(ready: true);
    final files = await install.privateFiles();
    expect(
      files.map(
        (name, value) => MapEntry(name, value.split(' ').take(2).join(' ')),
      ),
      _layout,
    );
    final writes = await install.checked([
      ...['exec', '-T', 'correlia', 'sh', '-c'],
      'id -u; for f in /run/correlia/storage.key /run/correlia/new '
          '/etc/correlia/ingest.yaml; do (: >> "\$f") 2>/dev/null && echo "\$f"; '
          'done; true',
    ]);
    expect(writes.trim(), '10001', reason: 'the inputs are read-only');

    await install.checked(['down']);
    await install.writeServerFile(
      'passwords.yaml',
      (await install.readServerFile(
        'passwords.yaml',
      )).replaceFirst(database, webhook),
    );
    await checkStart(ready: false);
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('base_and_demo_pass_only_selected_settings', () async {
    final install = await EvaluationInstall.create();
    const demo = ['compose.yaml', 'compose.mail.yaml'];
    final names = [..._smtp.keys, 'CORRELIA_SMTP_PASSWORD_FILE'];
    const selected = {
      'CORRELIA_SMTP_PORT': '1025',
      'CORRELIA_SMTP_SENDER': 'correlia@localhost',
    };
    final decoys = [
      for (final decoy in ['', '2525']) {for (final name in names) name: decoy},
    ];
    for (final settings in decoys) {
      expect(_mail(await _rendered(install, [], settings)), isEmpty);
    }
    await install.select([
      'compose.yaml',
      'compose.smtp.yaml',
    ], settings: _smtp);
    expect(_mail(await _rendered(install, [], {})), {
      ..._smtp,
      'CORRELIA_SMTP_PASSWORD_FILE': '/run/smtp.password',
      'mount': '/run/smtp.password',
    });
    await install.select(demo);
    for (final settings in decoys) {
      expect(_mail(await _rendered(install, [], settings)), selected);
    }
    final saved = await install.file('.env').readAsString();
    await install.prepare();
    expect(await install.file('.env').readAsString(), saved);
    final up = await install.compose(['up', '--wait'], settings: decoys.last);
    expect(up.exitCode, 0, reason: '${up.stderr}');
    expect(
      (await install.checked(['ps', '--services'])).trim().split('\n'),
      unorderedEquals(['postgres', 'nats', 'correlia', 'mail']),
    );
    // The code arrives in the demo mailbox, or this throws.
    await install.claimAdmin(installer);
  }, timeout: const Timeout(Duration(minutes: 6)));

  test('smtp_requires_nonblank_inputs', () async {
    final install = await EvaluationInstall.create();
    const files = ['-f', 'compose.yaml', '-f', 'compose.smtp.yaml'];
    for (final name in _smtp.keys) {
      for (final settings in [
        {..._smtp}..remove(name),
        {..._smtp, name: ''},
      ]) {
        final refused = await install.compose([
          ...files,
          'config',
        ], settings: settings);
        expect(refused.exitCode, isNot(0), reason: name);
        expect('${refused.stderr}', contains(name));
      }
    }
    await install.prepare();
    Future<ProcessResult> up(Map<String, String> settings) => install.compose([
      ...files,
      'up',
      '--wait',
      '--force-recreate',
    ], settings: settings);
    final missing = await up(_smtp);
    expect(missing.exitCode, isNot(0));
    expect('${missing.stderr}', contains('smtp.password'));
    final password = install.file('.private/smtp.password');
    expect(
      FileSystemEntity.typeSync(password.path),
      FileSystemEntityType.notFound,
    );

    final canary = _canary(1);
    for (final (settings, content, name) in [
      ({..._smtp, 'CORRELIA_SMTP_HOST': ' '}, canary, 'CORRELIA_SMTP_HOST'),
      (_smtp, '$canary\nsecond line\n', 'CORRELIA_SMTP_PASSWORD_FILE'),
    ]) {
      if (password.existsSync()) await password.delete();
      await password.writeAsString(content);
      await install.privateFolder(
        'chmod 600 smtp.password; chown 10001:10001 smtp.password',
      );
      final started = await up(settings);
      expect(started.exitCode, 0, reason: '${started.stderr}');
      expect((await install.http(18082, '/incidents')).status, 200);
      final log = await install.checked([
        'logs',
        '--no-log-prefix',
        'correlia',
      ]);
      expect(
        log.contains(
          'Sign-in codes cannot be sent: $name is missing or invalid',
        ),
        isTrue,
        reason: name,
      );
      expect(log.contains(canary), isFalse, reason: name);
    }
  }, timeout: const Timeout(Duration(minutes: 8)));

  for (final data in ['postgres-data', 'nats-data']) {
    test('existing_project_volume_blocks_new_credentials ($data)', () async {
      final install = await EvaluationInstall.create();
      final name = '${install.project}_$data';
      expect(
        (await install.execute('docker', ['volume', 'create', name])).exitCode,
        0,
      );
      try {
        final result = await install.setup();
        expect(result.exitCode, isNot(0));
        expect('${result.stderr}', contains(name));
        expect(
          Directory('${install.directory.path}/.private').existsSync(),
          isFalse,
        );
        expect(
          (await install.execute('docker', [
            'volume',
            'inspect',
            name,
          ])).exitCode,
          0,
        );
      } finally {
        expect(
          (await install.execute('docker', ['volume', 'rm', name])).exitCode,
          0,
        );
      }
    });
  }
}
