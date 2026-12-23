import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'install.dart';

final _browser = File('evaluation/test/browser.mjs').absolute.path;

/// Checks that a refused start stopped before PostgreSQL initialized its volume.
Future<void> _expectNoDatabase(EvaluationInstall install) async {
  final image = install.file('image-reference').readAsStringSync().trim();
  final volume = '${install.project}_postgres-data';
  final volumes = await install.execute('docker', [
    'volume',
    'ls',
    '-q',
    '--filter',
    'name=^$volume\$',
  ]);
  expect(volumes.exitCode, 0);
  if ('${volumes.stdout}'.trim() == volume) {
    final initialized = await install.execute('docker', [
      'run',
      '--rm',
      '--pull',
      'never',
      '--network',
      'none',
      '--mount',
      'type=volume,source=$volume,target=/state,readonly',
      '--entrypoint',
      '/usr/bin/test',
      image,
      '-f',
      '/state/PG_VERSION',
    ]);
    expect(initialized.exitCode, 1, reason: '${initialized.stderr}');
  }
}

void main() {
  test('setup_and_restart_keep_private_files_and_working_key', () async {
    final install = await EvaluationInstall.create();
    final first = await install.setup();
    expect(first.exitCode, 0, reason: '${first.stderr}');
    expect('${first.stdout}', contains('http://127.0.0.1:18082'));
    final initial = install.privateFiles();
    expect(
      initial.keys,
      unorderedEquals([
        'passwords.yaml',
        'postgres.password',
        'secrets.json',
        'alertmanager.bearer',
        'storage.key',
      ]),
    );
    for (final name in initial.keys) {
      final mode = (await install.file('.private/$name').stat()).mode;
      expect(mode & 0x1ff, 0x180, reason: name);
    }
    expect(
      (await Directory('${install.directory.path}/.private').stat()).mode &
          0x1ff,
      0x1c0,
    );
    await install.checked(['up', '--wait']);
    await install.checked(['stop']);
    final repeated = await install.setup();
    expect(repeated.exitCode, 0, reason: '${repeated.stderr}');
    await install.checked(['down']);
    await install.checked(['up', '--wait']);
    final finalFiles = install.privateFiles();
    for (final name in initial.keys) {
      expect(finalFiles[name] == initial[name], isTrue, reason: name);
    }
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('setup_by_a_different_uid_never_writes_private_files', () async {
    final install = await EvaluationInstall.create();
    final uid = await install.execute('id', ['-u']);
    expect(uid.exitCode, 0);
    // Normally run as root to exercise the sudo case, including write access
    // to the private folder. On a root runner use a different unprivileged UID.
    final otherUser = '${uid.stdout}'.trim() == '0' ? '65534' : '0';
    if (otherUser != '0') {
      expect((await install.execute('chmod', ['0777', '.'])).exitCode, 0);
    }
    final image = install.file('image-reference').readAsStringSync().trim();
    final args = [
      'run',
      '--rm',
      '--name',
      '${install.project}-wrong-owner',
      '--network',
      'none',
      '--pull',
      'never',
      '--user',
      '$otherUser:$otherUser',
      '--mount',
      'type=bind,source=${install.directory.path},target=/install',
    ];
    Future<ProcessResult> asWrongOwner(List<String> command) =>
        install.execute('docker', [
          ...args,
          '--entrypoint',
          '/opt/correlia/evaluation',
          image,
          ...command,
        ]);
    final private = Directory('${install.directory.path}/.private');
    try {
      final result = await asWrongOwner(['setup', '/install', 'new-install']);
      expect(result.exitCode, isNot(0));
      expect(
        '${result.stderr}',
        contains('setup must run as the owner of the install folder'),
      );
      expect(install.file('ingest.yaml').existsSync(), isFalse);
      expect(private.existsSync(), isFalse);
    } finally {
      if (private.existsSync()) {
        final cleanup = await install.execute('docker', [
          ...args,
          '--entrypoint',
          '/bin/rm',
          image,
          '-rf',
          '/install/.private',
        ]);
        expect(cleanup.exitCode, 0, reason: '${cleanup.stderr}');
      }
    }

    final setup = await install.setup();
    expect(setup.exitCode, 0, reason: '${setup.stderr}');
    final prepared = install.privateFiles();
    final repeated = await asWrongOwner(['setup', '/install', 'existing-data']);
    expect(repeated.exitCode, isNot(0));
    expect(
      '${repeated.stderr}',
      contains('setup must run as the owner of the install folder'),
    );
    expect(install.privateFiles(), prepared);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('missing_invalid_sample_or_mismatched_files_stop_before_init', () async {
    final install = await EvaluationInstall.create();
    final generated = await install.setup();
    expect(generated.exitCode, 0, reason: '${generated.stderr}');
    final password = install.file('.private/postgres.password');
    final backup = password.readAsBytesSync();
    final path = password.path;
    final sample = base64UrlEncode(List.filled(32, 0)).replaceAll('=', '');
    final other = base64UrlEncode(
      List.generate(32, (i) => i + 1),
    ).replaceAll('=', '');
    final edits = <Future<void> Function()>[
      () => password.delete(),
      () => password.writeAsString('not a complete credential'),
      () => password.writeAsString(sample),
      () => password.writeAsString(other),
      () async {
        await install.execute('chmod', ['644', path]);
      },
      () async {
        final moved = await password.rename('$path.original');
        await Link(path).create(moved.path);
      },
    ];
    for (final edit in edits) {
      await edit();
      final up = await install.compose(['up', '--wait']);
      expect(up.exitCode, isNot(0));
      final logs = await install.checked([
        'logs',
        '--no-log-prefix',
        'preflight',
      ]);
      // An absent bind source can be rejected by Docker before preflight runs.
      final diagnosis = '${up.stderr}\n$logs';
      expect(diagnosis, contains('postgres.password'));
      expect(diagnosis.contains(other), isFalse);
      await _expectNoDatabase(install);
      if (FileSystemEntity.isLinkSync(path)) await Link(path).delete();
      await password.writeAsBytes(backup);
      expect((await install.execute('chmod', ['600', path])).exitCode, 0);
      await install.checked(['down', '-v']);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('partial keys never trigger replacement', () async {
    final install = await EvaluationInstall.create();
    final generated = await install.setup();
    expect(generated.exitCode, 0, reason: '${generated.stderr}');
    final passwords = install.file('.private/passwords.yaml');
    final complete = await passwords.readAsString();
    const fields = ['emailSecretHashPepper', 'serverSideSessionKeyHashPepper'];
    final values = {
      for (final field in fields)
        field: RegExp('$field: "(.+)"').firstMatch(complete)![1]!,
    };
    expect(values.values.toSet(), hasLength(2));

    final broken = {
      for (final field in fields) ...{
        'no $field': (
          field,
          complete.replaceFirst(RegExp('  $field: .*\n'), ''),
        ),
        'malformed $field': (
          field,
          complete.replaceFirst(values[field]!, 'not-a-real-value'),
        ),
      },
    };
    for (final MapEntry(key: name, value: (field, content)) in broken.entries) {
      await passwords.writeAsString(content);
      final setup = await install.setup();
      expect(setup.exitCode, isNot(0), reason: name);
      expect('${setup.stderr}', contains(field), reason: name);
      expect(await passwords.readAsString(), content, reason: name);

      final up = await install.compose(['up', '--wait']);
      expect(up.exitCode, isNot(0), reason: name);
      final logs = await install.checked([
        'logs',
        '--no-log-prefix',
        'preflight',
      ]);
      expect(logs, contains(field), reason: name);
      final printed = '${setup.stdout}${setup.stderr}${up.stderr}$logs';
      expect(values.values.any(printed.contains), isFalse, reason: name);
      await _expectNoDatabase(install);
      await install.checked(['down', '-v']);
    }
  }, timeout: const Timeout(Duration(minutes: 6)));

  test('fresh private keys support real email sign-in', () async {
    const email = 'installer@example.test';
    final install = await EvaluationInstall.create();
    final first = await install.setup();
    expect(first.exitCode, 0, reason: '${first.stderr}');
    final passwords = install.file('.private/passwords.yaml');
    final original = await passwords.readAsString();
    final peppers = [
      for (final field in [
        'emailSecretHashPepper',
        'serverSideSessionKeyHashPepper',
      ])
        RegExp('$field: "(.+)"').firstMatch(original)![1]!,
    ];
    expect(peppers.toSet(), hasLength(2));

    Future<void> signInWithBrowser(String profile) async {
      final code = await install.mailedCode('codeSignIn', {'email': email});
      final chrome = await install.execute('node', [
        _browser,
        '${install.directory.path}/$profile',
        '--sign-in',
        email,
        code,
      ]);
      expect(chrome.exitCode, 0, reason: '${chrome.stderr}');
      expect(
        '${chrome.stdout}',
        contains('cookie survives reload but not sign-out'),
      );
    }

    await install.withMail(['up', '--wait']);
    await install.claimAdmin(email);
    await signInWithBrowser('chrome-first');
    // Left running, the mailbox would keep the network of the old containers.
    await install.withMail(['stop']);
    final repeated = await install.setup();
    expect(repeated.exitCode, 0, reason: '${repeated.stderr}');
    expect(await passwords.readAsString() == original, isTrue);
    await install.withMail(['up', '--wait']);
    await signInWithBrowser('chrome-second');
    expect(await passwords.readAsString() == original, isTrue);

    final ids = (await install.withMail(['ps', '-a', '-q'])).trim().split('\n');
    final inspected = await install.execute('docker', ['inspect', ...ids]);
    expect(inspected.exitCode, 0);
    final image = install.file('image-reference').readAsStringSync().trim();
    final built = await install.execute('docker', [
      'image',
      'inspect',
      image,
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

  test('retired_secrets_have_no_effect', () async {
    const admin = 'installer@example.test';
    final install = await EvaluationInstall.create();
    expect((await install.setup()).exitCode, 0);
    final fresh = install.privateFiles();
    expect(fresh.keys, everyElement(isNot(startsWith('queue-'))));
    final former = await install.execute('./setup', ['queue-ops']);
    expect(former.exitCode, isNot(0));
    expect(install.privateFiles(), fresh);

    // What the previous release's `./setup queue-ops` left behind.
    const token = 'BwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyAhIiMkJSY';
    const digest =
        'ce43f3395c4c07e8448c723936759a5613f1dc518912267543ccac6e945ae75b';
    const leftovers = {
      'queue-auth.json': '{"evaluation-operator":"$digest"}\n',
      'queue-authorization.header': 'Authorization: Bearer $token\n',
    };
    for (final MapEntry(key: name, value: content) in leftovers.entries) {
      final file = install.file('.private/$name');
      await file.writeAsString(content);
      expect((await install.execute('chmod', ['600', file.path])).exitCode, 0);
    }
    await install.file('compose.queue-ops.yaml').writeAsString('''
services:
  correlia:
    environment:
      CORRELIA_DEAD_LETTER_CREDENTIALS_FILE: /run/evaluation/queue-auth.json
''');
    final kept = install.privateFiles();
    expect((await install.setup()).exitCode, 0);
    expect(install.privateFiles(), kept);
    await install.withMail(['-f', 'compose.queue-ops.yaml', 'up', '--wait']);
    final staged = await install.checked([
      'exec',
      '-T',
      'correlia',
      'ls',
      '/run/evaluation',
    ]);
    expect(staged, contains('secrets.json'));
    expect(staged, isNot(contains('queue')));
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
        bearer: token,
      );
      expect(refused.status, 401, reason: call);
    }
    await install.claimAdmin(admin);
    final listed = await install.deadLetters(admin, ['list']);
    expect(listed.status, 0, reason: listed.err);

    // The files can go, and a restart neither needs nor makes them.
    await install.withMail(['down']);
    for (final name in leftovers.keys) {
      await install.file('.private/$name').delete();
    }
    await install.file('compose.queue-ops.yaml').delete();
    await install.withMail(['up', '--wait']);
    final again = await install.deadLetters(admin, ['list']);
    expect(again.status, 0, reason: again.err);
    expect(install.privateFiles(), fresh);
  }, timeout: const Timeout(Duration(minutes: 6)));

  test('interrupted_setup_does_not_replace_credentials', () async {
    final install = await EvaluationInstall.create();
    await Directory('${install.directory.path}/.private').create();
    await install.execute('chmod', ['700', '.private']);
    final file = install.file('.private/postgres.password');
    await file.writeAsString('synthetic interrupted input');
    await install.execute('chmod', ['600', file.path]);
    final setup = await install.setup();
    expect(setup.exitCode, isNot(0));
    expect('${setup.stderr}', contains('ingest.yaml'));
    expect(await file.readAsString(), 'synthetic interrupted input');
    expect(
      await install.compose(['up', '--wait']).then((r) => r.exitCode),
      isNot(0),
    );
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('runtime_canaries_stay_out_of_container_metadata_and_logs', () async {
    final install = await EvaluationInstall.create();
    expect((await install.setup()).exitCode, 0);
    List<String> generatedCanaries(int offset) => [
      for (var i = 0; i < 6; i++)
        base64UrlEncode(
          List.generate(32, (n) => offset + i * 32 + n),
        ).replaceAll('=', ''),
    ];
    final [database, service, webhook, key, email, session] = generatedCanaries(
      1,
    );
    await install
        .file('.private/passwords.yaml')
        .writeAsString(
          'development:\n  database: "$database"\n  serviceSecret: "$service"\n'
          '  emailSecretHashPepper: "$email"\n'
          '  serverSideSessionKeyHashPepper: "$session"\n',
        );
    await install
        .file('.private/postgres.password')
        .writeAsString('$database\n');
    await install
        .file('.private/alertmanager.bearer')
        .writeAsString('$webhook\n');
    await install
        .file('.private/secrets.json')
        .writeAsString(
          jsonEncode({'evaluation-alertmanager': webhook}),
        );
    await install.file('.private/storage.key').writeAsString('$key\n');
    final tokens = [database, service, webhook, key, email, session];
    void assertNoCanaries(String captured) {
      expect(
        tokens.any(captured.contains),
        isFalse,
        reason: 'A runtime credential leaked outside its input file',
      );
    }

    Future<void> checkStart(bool success) async {
      final result = await install.compose(['up', '--wait']);
      assertNoCanaries('${result.stdout}\n${result.stderr}');
      expect(
        result.exitCode == 0,
        success,
        reason: 'Unexpected startup result',
      );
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

    await checkStart(true);
    await install.checked(['down']);
    await install
        .file('.private/postgres.password')
        .writeAsString('$webhook\n');
    await checkStart(false);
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
