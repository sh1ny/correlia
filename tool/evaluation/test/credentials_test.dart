import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'install.dart';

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
        inboxPasswordName,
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
    final queueSetup = await asWrongOwner(['queue-ops', '/install']);
    expect(queueSetup.exitCode, isNot(0));
    expect(
      '${queueSetup.stderr}',
      contains('setup must run as the owner of the install folder'),
    );
    for (final name in ['queue-auth.json', 'queue-authorization.header']) {
      expect(
        install.file('.private/$name').existsSync(),
        isFalse,
        reason: name,
      );
    }
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('PK9 Missing or invalid credentials fail closed', () async {
    final install = await EvaluationInstall.create();
    final generated = await install.setup();
    expect(generated.exitCode, 0, reason: '${generated.stderr}');
    final image = install.file('image-reference').readAsStringSync().trim();
    final sample = base64UrlEncode(List.filled(32, 0)).replaceAll('=', '');
    final other = base64UrlEncode(
      List.generate(32, (i) => i + 1),
    ).replaceAll('=', '');
    final passwords = install.file('.private/passwords.yaml');
    final short = (await passwords.readAsString()).replaceFirst(
      RegExp(r'serviceSecret: "[^"]+"'),
      'serviceSecret: "${other.substring(0, 31)}"',
    );
    for (final (name, prefix) in [
      ('postgres.password', ''),
      (inboxPasswordName, 'evaluation:'),
      ('passwords.yaml', null),
    ]) {
      final file = install.file('.private/$name');
      final backup = file.readAsBytesSync();
      final path = file.path;
      final edits = <Future<void> Function()>[
        if (prefix == null)
          () => file.writeAsString(short)
        else ...[
          () => file.delete(),
          () => file.writeAsString('not a complete credential'),
          () => file.writeAsString('$prefix$sample'),
          // Only the database password has a counterpart to disagree with;
          // any well-formed inbox password is valid.
          if (name != inboxPasswordName)
            () => file.writeAsString('$prefix$other'),
          () async {
            await install.execute('chmod', ['644', path]);
          },
          () async {
            final moved = await file.rename('$path.original');
            await Link(path).create(moved.path);
          },
        ],
      ];
      for (final (index, edit) in edits.indexed) {
        await edit();
        final up = await install.compose(['up', '--wait']);
        expect(up.exitCode, isNot(0), reason: '$name edit $index');
        final logs = await install.checked([
          'logs',
          '--no-log-prefix',
          'preflight',
        ]);
        // An absent bind source can be rejected by Docker before preflight runs.
        final diagnosis = '${up.stderr}\n$logs';
        expect(diagnosis, contains(name));
        if (name == inboxPasswordName) {
          // A missing file stops at Compose's mount check (D33); every
          // other inbox fault stops in the preflight, which names setup.
          if (file.existsSync()) {
            expect(diagnosis, contains('./setup'));
          } else {
            await install.expectStoppedAtInboxMount(up);
          }
        }
        expect(diagnosis.contains(other), isFalse);
        final services = await install.services();
        for (final service in ['correlia', 'mailpit']) {
          expect(services[service]?['State'], isNot('running'));
        }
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
        if (FileSystemEntity.isLinkSync(path)) await Link(path).delete();
        if (File('$path.original').existsSync()) {
          await File('$path.original').delete();
        }
        await file.writeAsBytes(backup);
        expect((await install.execute('chmod', ['600', path])).exitCode, 0);
        await install.checked(['down', '-v']);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 16)));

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
      for (var i = 0; i < 4; i++)
        base64UrlEncode(
          List.generate(32, (n) => offset + i * 32 + n),
        ).replaceAll('=', ''),
    ];
    final [database, service, webhook, key] = generatedCanaries(1);
    await install
        .file('.private/passwords.yaml')
        .writeAsString(
          'development:\n  database: "$database"\n  serviceSecret: "$service"\n',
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
    final tokens = [database, service, webhook, key];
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
