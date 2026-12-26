import 'dart:io';

import 'package:test/test.dart';

final _projectRoot = Directory.current.parent;
final _templates = Directory('${_projectRoot.path}/tool/evaluation/bundle');

/// Answers setup's questions from the environment and records each call.
const _fakeDocker = r'''
#!/bin/sh
echo "$1" >> "$FAKE_CALLS"
case $1 in
  version) echo "$FAKE_ENGINE"; test -n "$FAKE_ENGINE" ;;
  compose) printf '%s\n' "$FAKE_IMAGES" ;;
  image) test "$3" = correlia:fixture ;;
esac
''';

Future<Directory> _scratch() async {
  final directory = await Directory.systemTemp.createTemp('correlia-m3c6-');
  addTearDown(() => directory.delete(recursive: true));
  return directory;
}

/// Copies the shipped files to [directory].
Future<void> _copyTemplates(Directory directory) async {
  for (final entity in _templates.listSync().whereType<File>()) {
    await entity.copy('${directory.path}/${entity.uri.pathSegments.last}');
  }
}

void main() {
  test('missing_image_requires_local_build', () async {
    final directory = await _scratch();
    final registry = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    var connectionCount = 0;
    final listener = registry.listen((socket) {
      connectionCount++;
      socket.destroy();
    });
    addTearDown(() async {
      await registry.close();
      await listener.cancel();
    });
    final tag = '127.0.0.1:${registry.port}/correlia:missing';
    final project = 'correlia-m3c6-${registry.port}';
    await _copyTemplates(directory);
    Future<ProcessResult> run(
      String image,
      String program,
      List<String> args,
    ) => Process.run(
      program,
      args,
      workingDirectory: directory.path,
      environment: {'COMPOSE_PROJECT_NAME': project, 'CORRELIA_IMAGE': image},
    );
    Future<ProcessResult> compose(List<String> args) =>
        run(tag, 'docker', ['compose', ...args]);
    final missing = 'correlia:missing-${registry.port}';
    final setup = await run(missing, './setup', []);
    expect(setup.exitCode, 1);
    expect(
      '${setup.stderr}',
      allOf(contains(missing), contains('docker compose build correlia')),
    );
    expect(Directory('${directory.path}/.private').existsSync(), isFalse);

    addTearDown(() => compose(['down', '-v']));
    final result = await compose(['up', '--no-deps', 'stream-init']);
    expect(result.exitCode, isNot(0));
    expect('${result.stderr}', allOf(contains('No such image'), contains(tag)));
    expect(connectionCount, 0);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('setup_requires_supported_daemon', () async {
    final directory = await _scratch();
    final install = await Directory('${directory.path}/install').create();
    await _copyTemplates(install);
    final calls = File('${directory.path}/calls');
    final docker = File('${directory.path}/docker');
    await docker.writeAsString(_fakeDocker.trimLeft());
    final chmod = await Process.run('chmod', ['700', docker.path]);
    expect(chmod.exitCode, 0);

    final files = install.listSync().length;
    // Compose prints the image once for each service that runs it.
    const images = 'postgres:16\ncorrelia:fixture\ncorrelia:fixture';
    const asked = ['version', 'compose'];
    for (final (engine, images, called, message) in [
      ('28.3.2', images, ['version'], '28.3.2'),
      ('', images, ['version'], 'is Docker running'),
      ('unknown', images, ['version'], 'unknown'),
      ('28.3.3', 'postgres:16', asked, 'Check CORRELIA_IMAGE'),
      (
        '28.3.3',
        'correlia:other',
        [...asked, 'image'],
        'docker compose build correlia',
      ),
      ('28.3.3', images, [...asked, 'image', 'volume', 'run'], null),
    ]) {
      if (calls.existsSync()) await calls.delete();
      final setup = await Process.run(
        './setup',
        [],
        workingDirectory: install.path,
        environment: {
          'PATH': '${directory.path}:${Platform.environment['PATH']}',
          'FAKE_CALLS': calls.path,
          'FAKE_ENGINE': engine,
          'FAKE_IMAGES': images,
        },
      );
      expect(await calls.readAsLines(), called, reason: engine);
      expect(setup.exitCode, message == null ? 0 : 1, reason: engine);
      if (message != null) {
        expect('${setup.stderr}', contains(message));
        expect(install.listSync(), hasLength(files), reason: engine);
      }
    }
    expect(File('${install.path}/ingest.yaml').existsSync(), isTrue);
  });
}
