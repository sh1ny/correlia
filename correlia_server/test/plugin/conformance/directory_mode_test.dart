@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:io';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'private_layout.dart';

void main() {
  late Directory repo;
  late File version;
  setUpAll(() async {
    repo = createPrivateTree();
    final original = Directory.current.parent.path;
    await File('$original/mise.toml').copy('${repo.path}/mise.toml');
    Directory('${repo.path}/correlia_server').createSync();
    // Share only the test runner and resolved package inputs. The command
    // runs from a private workspace with its own VERSION and built bytes.
    Directory('${repo.path}/tool').createSync();
    for (final path in [
      'correlia_server/test',
      'correlia_server/lib',
      'tool/lib',
      '.dart_tool',
    ]) {
      Link('${repo.path}/$path').createSync('$original/$path');
    }
    version = File('${repo.path}/plugins/output-nats/VERSION')
      ..createSync(recursive: true);
    final build = Directory('${repo.path}/build/plugins')
      ..createSync(recursive: true);
    for (final name in ['output-nats', 'natsdev']) {
      await File('$original/build/plugins/$name').copy('${build.path}/$name');
    }
  });
  tearDownAll(() => repo.deleteSync(recursive: true));
  Future<ProcessResult> command([Directory? directory, String? pin]) =>
      Process.run(
        'mise',
        [
          'run',
          'plugin:conformance',
          if (directory != null) ...[
            '--',
            '--dir',
            directory.path,
            '--name',
            'output-nats',
            '--version',
            pin ?? outputNatsVersion(),
          ],
        ],
        workingDirectory: repo.path,
        environment: {'MISE_TRUSTED_CONFIG_PATHS': repo.path},
      );
  Future<PrivateLayout> install() async {
    final layout = await PrivateLayout.install();
    addTearDown(layout.dispose);
    return layout;
  }

  test('plugin_missing_from_the_lockfile', () async {
    final result = await command((await install()).directory, '3.2.1');
    expect(result.exitCode, 1, reason: '${result.stderr}');
    expect(result.stderr, contains('missing output-nats 3.2.1'));
    expect(result.stdout, isNot(contains('identification:')));
  });
  test('tampered_plugin_before_conformance', () async {
    final root = (await install()).directory;
    final target = File(
      '${root.path}/_installed/output-nats/${outputNatsVersion()}/$hostPlatform/output-nats',
    );
    final marker = '${repo.path}/started';
    target.writeAsStringSync('#!/bin/sh\ntouch "$marker"\n');
    final result = await command(root);
    expect(result.exitCode, 1, reason: '${result.stderr}');
    expect(
      result.stderr,
      contains('mismatch output-nats ${outputNatsVersion()}'),
    );
    expect(File(marker).existsSync(), isFalse);
  });
  test(
    'directory mode needs no checkout VERSION and changes no installed file',
    () async {
      final root = (await install()).directory;
      version.deleteSync();
      Future<Map<String, String>> contents() async => {
        for (final file in root.listSync(recursive: true).whereType<File>())
          file.path:
              '${file.statSync().modified} ${await sha256.bind(file.openRead()).first}',
      };
      final before = await contents();
      final result = await command(root);
      expect(result.exitCode, 0, reason: '${result.stderr}${result.stdout}');
      expect(result.stdout, contains('controller: pass'));
      expect(await contents(), before);
    },
  );
  test(
    'default invocation cleans separate private layouts on pass and failure',
    () async {
      final paths = <String>{};
      for (final valid in [true, false]) {
        version.writeAsStringSync(valid ? outputNatsVersion() : '3.2.1');
        final result = await command();
        expect(
          result.exitCode,
          valid ? 0 : 1,
          reason: '${result.stderr}${result.stdout}',
        );
        expect(
          result.stdout,
          contains(
            valid
                ? 'identification: pass'
                : 'identification: GetMetadata expected 3.2.1',
          ),
        );
        final root = RegExp(
          r'^Private layout: (.+)$',
          multiLine: true,
        ).firstMatch(result.stdout as String)!.group(1)!;
        expect(paths.add(root), isTrue);
        expect(Directory(root).existsSync(), isFalse);
      }
    },
  );
}
