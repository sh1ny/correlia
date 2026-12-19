import 'dart:io';

import 'package:correlia_tool/correlia_tool.dart';
import 'package:test/test.dart';

void _writeSentinel(Directory repo) {
  File(
    '${repo.path}/correlia_server/test/plugin/build_sentinel_test.dart',
  ).writeAsStringSync('''
import 'dart:io';
import 'package:test/test.dart';
void main() {
  test('tier sentinel', () {
    File('build_sentinel_ran').writeAsStringSync('ran');
  }, tags: ['plugin']);
}
''');
}

Future<ProcessResult> _runTier(Directory repo) => Process.run(
  'mise',
  [
    'run',
    'test',
    '--',
    '--tags',
    'plugin',
    'test/plugin/build_sentinel_test.dart',
  ],
  workingDirectory: repo.path,
  environment: {'MISE_TRUSTED_CONFIG_PATHS': repo.path},
);

void main() {
  late Directory scratch;
  late Directory repo;
  setUp(() async {
    scratch = createPrivateTree();
    repo = await copyTrackedBuildInputs(scratch);
  });
  tearDown(() => scratch.deleteSync(recursive: true));
  test('private build inputs exclude prose and untracked files', () async {
    final tracked = await Process.run('git', [
      'ls-files',
      '-z',
      '--cached',
    ], workingDirectory: Directory.current.parent.path);
    expect(tracked.exitCode, 0);
    final paths = (tracked.stdout as String).split('\x00').toSet();
    for (final entity in [repo, ...repo.listSync(recursive: true)]) {
      if (entity is Directory) {
        expect(entity.statSync().mode & 0xfff, 0x1c0, reason: entity.path);
      } else {
        final relative = entity.path.substring(repo.path.length + 1);
        expect(paths, contains(relative));
        expect(relative, isNot(endsWith('.md')));
      }
    }
    expect(File('${repo.path}/plugins/go.mod').existsSync(), isTrue);
  });

  test(
    'build and fixture binary roots stay private under umask 0002',
    () async {
      final result = await Process.run(
        '/bin/bash',
        [
          '-ec',
          r'''
umask 0002
mise run plugins:build
mise exec -- flutter pub get --offline
cd correlia_server
mise exec -- dart test --tags plugin test/plugin/plugin_fixture_suite_test.dart
''',
        ],
        workingDirectory: repo.path,
        environment: {'MISE_TRUSTED_CONFIG_PATHS': repo.path},
      );
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      final root = Directory('${repo.path}/build/plugins');
      final files = root.listSync();
      expect(
        files.map((file) => file.uri.pathSegments.last),
        unorderedEquals(['output-nats', 'natsdev']),
      );
      for (final item in [root.parent, root, ...files]) {
        expect(item.statSync().mode & 0xfff, 0x1c0, reason: item.path);
      }
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
  test('development launches from an isolated checkout', () async {
    await File('../correlia_server/test/support/development_plugins.dart').copy(
      '${repo.path}/correlia_server/test/support/development_plugins.dart',
    );
    final result = await Process.run(
      '/bin/bash',
      [
        '-ec',
        r'''
umask 0002
mise exec -- flutter pub get --offline
mise run setup
cd correlia_server
CORRELIA_SCRATCH_SERVER="$PWD" mise exec -- dart test test/support/development_plugins.dart
''',
      ],
      workingDirectory: repo.path,
      environment: {'MISE_TRUSTED_CONFIG_PATHS': repo.path},
    );
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  }, timeout: const Timeout(Duration(minutes: 25)));
  test('plugin_tier_on_clean_clone', () async {
    _writeSentinel(repo);
    final result = await _runTier(repo);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(File('${repo.path}/build/plugins/output-nats').existsSync(), isTrue);
    expect(File('${repo.path}/build/plugins/natsdev').existsSync(), isTrue);
    expect(
      File('${repo.path}/correlia_server/build_sentinel_ran').existsSync(),
      isTrue,
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('module_checksum_mismatch', () async {
    final build = await Process.run(
      'mise',
      ['run', 'plugins:build'],
      workingDirectory: repo.path,
      environment: {'MISE_TRUSTED_CONFIG_PATHS': repo.path},
    );
    expect(build.exitCode, 0, reason: '${build.stdout}${build.stderr}');
    _writeSentinel(repo);
    final sum = File('${repo.path}/plugins/go.sum');
    final original = sum.readAsStringSync();
    final line = RegExp(
      r'^github\.com/hashicorp/go-plugin v1\.8\.0 h1:[^\n]+',
      multiLine: true,
    ).firstMatch(original);
    expect(line, isNotNull);
    sum.writeAsStringSync(
      original.replaceRange(
        line!.start,
        line.end,
        'github.com/hashicorp/go-plugin v1.8.0 h1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
      ),
    );
    final result = await _runTier(repo);
    expect(result.exitCode, isNot(0));
    expect('${result.stdout}${result.stderr}', contains('plugins'));
    expect(
      '${result.stdout}${result.stderr}'.toLowerCase(),
      contains('checksum'),
    );
    expect(
      File('${repo.path}/correlia_server/build_sentinel_ran').existsSync(),
      isFalse,
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
