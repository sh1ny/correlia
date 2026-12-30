// Copied into the scratch server's test directory by plugin_build_test.dart.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:correlia_server/src/plugin/output_plugin_connection.dart';
import 'package:correlia_server/src/plugin/plugin_supervisor.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'child_server.dart';
import 'output_process.dart';
import '../plugin/support/plugin_fixture_suite.dart';

const guard = Duration(minutes: 2);
final server = Directory.current;
final build = Directory('${server.parent.path}/build/plugins');
final data = Directory('${server.path}/.serverpod');
void expectPrivate(FileSystemEntity entity) =>
    expect(entity.statSync().mode & 0xfff, 0x1c0, reason: entity.path);
Future<void> waitFile(File file) async {
  final ready = Completer<void>();
  final stream = file.parent.watch().listen((_) {
    if (file.existsSync() && !ready.isCompleted) ready.complete();
  });
  try {
    if (!file.existsSync()) await ready.future.timeout(guard);
  } finally {
    await stream.cancel();
  }
}

void main() {
  if (Platform.environment['CORRELIA_SCRATCH_SERVER'] != server.path ||
      !server.parent.parent.path.contains('/.correlia-test-')) {
    throw StateError('Expected a disposable development checkout');
  }
  setUp(() {
    // `flutter pub get` leaves its own files in the parent of the plugins.
    for (final dir in [data, build]) {
      expect(dir.existsSync(), isFalse);
    }
  });
  tearDown(() {
    for (final dir in [data, build.parent]) {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  });
  test('explicit directory untouched', () async {
    final path = Directory('${server.path}/manual')..createSync();
    final mode = path.statSync().mode;
    await withDevelopmentPlugins(server, {'CORRELIA_PLUGIN_DIR': path.path}, (
      selected,
    ) async {
      expect(selected, path.path);
    });
    expect(path.statSync().mode, mode);
    expect(data.existsSync(), isFalse);
  });
  test('unsafe existing parent is refused without repair', () async {
    data.createSync();
    InstallFs.directory(
      server.path,
    ).use((fd) => fd.chmodAt('.serverpod', 0x1f8));
    await expectLater(
      withDevelopmentPlugins(server, {}, (path) async => fail(path)),
      throwsA(
        isA<FileSystemException>().having((e) => e.path, 'path', data.path),
      ),
    );
    expect(data.statSync().mode & 0xfff, 0x1f8);
  });
  test('populated build, launch overlaps a replacement', () async {
    final suite = PluginFixtureSuite.create();
    addTearDown(suite.dispose);
    final fixture =
        (await suite.build()).binaries[PluginFixtureBinary.outputProduction]!;
    build.createSync(recursive: true);
    final source = await fixture.copy('${build.path}/fixture');
    final digest = (await sha256.bind(source.openRead()).first).toString();
    late Directory copy;
    await withDevelopmentPlugins(server, {}, (path) async {
      copy = Directory(path);
      for (final d in [copy, copy.parent, data, File('$path/fixture')]) {
        expectPrivate(d);
      }
      final entered = Completer<void>(), release = Completer<void>();
      final supervisor = PluginSupervisor(
        runMode: 'test',
        pluginDirectory: path,
        hostInstanceId: 'overlap',
        openSession: () => throw StateError('unexpected database'),
        resolveSecret: (_, _) => throw StateError('unexpected secret'),
        log: fail,
        afterVerify: () {
          entered.complete();
          return release.future;
        },
      );
      final verify = supervisor.verifyLaunch('fixture', digest);
      await entered.future.timeout(guard);
      final replacement = File('${build.path}/next')
        ..writeAsStringSync('changed');
      replacement.renameSync(source.path);
      release.complete();
      final plugin = await OutputPluginConnection.start(
        executable: await verify,
        configJson: utf8.encode('{"subject":"alerts"}'),
        secrets: {'token': utf8.encode('fixture-secret')},
        timeout: guard,
        deadlines: PluginDeadlines.forRunMode(
          'test',
          start: guard,
          health: guard,
          override: (start: guard, health: guard),
        ),
      );
      try {
        expect((await plugin.health(timeout: guard)).serving, isTrue);
      } finally {
        await plugin.stop();
      }
    });
    expect(copy.existsSync(), isFalse);
  }, timeout: const Timeout(Duration(minutes: 5)));
  test('empty checkout keeps historical work off a later build', () async {
    final root = Directory('${data.path}/test-e2e/dev-launch');
    final config = File('${server.path}/ingest.json');
    final secrets = File('${server.path}/secrets.json')
      ..writeAsStringSync(
        jsonEncode({'source': outputToken, 'sign': outputKey}),
      );
    InstallFs.directory(
      server.path,
    ).use((fd) => fd.chmodAt('secrets.json', 0x180));
    final source = '${server.path}/output-nats';
    final compile = await Process.run('mise', [
      'exec',
      '--',
      'go',
      '-C',
      '../plugins',
      'build',
      '-mod=readonly',
      '-trimpath',
      '-o',
      source,
      './output-nats',
    ]);
    expect(compile.exitCode, 0, reason: '${compile.stderr}');
    final digest = (await sha256.bind(File(source).openRead()).first)
        .toString();
    Future<void> child(
      int revision,
      bool plugin,
      Future<void> Function(ChildServer, File, String) action,
    ) async {
      final gate = File('${server.path}/launch-$revision');
      config.writeAsStringSync(
        jsonEncode({
          'format_version': 2,
          'revision': revision,
          'sources': [
            {
              'id': outputSource,
              'kind': 'alertmanager',
              'enabled': true,
              'credentials': [
                {'ref': 'source', 'type': 'bearer'},
              ],
              'output_ids': [outputId],
            },
          ],
          'outputs': [
            if (plugin)
              {
                'kind': 'plugin',
                'id': outputId,
                'plugin': 'output-nats',
                'sha256': digest,
                'config': <String, Object?>{},
                'secret_refs': <String, Object?>{},
              }
            else
              {
                'kind': 'webhook',
                'id': outputId,
                'url': 'http://127.0.0.1:8081/events',
                'signing_key_ref': 'sign',
              },
          ],
        }),
      );
      await withDevelopmentPlugins(server, {}, (path) async {
        expect(Directory(path).listSync(), isEmpty);
        for (final d in [data, Directory(path).parent, Directory(path)]) {
          expectPrivate(d);
        }
        expect(build.existsSync(), isFalse);
        final running = await ChildServer.start(
          serverDir: server,
          root: root,
          readyTimeout: guard,
          vmArgs: ['-Dcorrelia.testHooks=true'],
          environment: {
            'CORRELIA_PLUGIN_DIR': path,
            'CORRELIA_INGEST_CONFIG': config.path,
            'CORRELIA_INGEST_SECRETS': secrets.path,
            'CORRELIA_TEST_PLUGIN_LAUNCH_GATE': gate.path,
          },
        );
        try {
          await running.waitUntilReady();
          await action(running, gate, path);
        } finally {
          await running.closeStdin(deadline: guard);
        }
      });
    }

    await child(1, false, (child, gate, path) async {
      expect(child.webPort, isPositive);
    });
    await child(2, true, (child, gate, path) async {
      await postOutputAlert(child);
      await waitFile(File('${gate.path}.entered'));
    });
    await child(3, false, (child, gate, path) async {
      await waitFile(File('${gate.path}.entered'));
      final result = await Process.run('mise', [
        'run',
        'plugins:build',
      ], workingDirectory: server.parent.path);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
        (await sha256.bind(File('${build.path}/output-nats').openRead()).first)
            .toString(),
        digest,
      );
      gate.writeAsStringSync('release');
      await child.waitForOutput(
        RegExp('plugin_executable_rejected .*missing executable'),
        timeout: guard,
      );
      expect(Directory(path).listSync(), isEmpty);
      expect(child.output, isNot(contains('plugin-reaped')));
    });
  }, timeout: const Timeout(Duration(minutes: 15)));
}
