import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

final _projectRoot = Directory.current.parent;
final _templates = Directory('${_projectRoot.path}/tool/evaluation/bundle');

/// The value that `tool/packaging/check.py` refuses in every image input.
const _canary = 'correlia-private-canary';

/// Every shipped file with its mode.
const _shipped = {
  'README.md': '644',
  'alertmanager.yaml': '644',
  'compose.alertmanager.yaml': '644',
  'compose.https.yaml': '644',
  'compose.mail.yaml': '644',
  'compose.smtp.yaml': '644',
  'compose.yaml': '644',
  'correlia-image.tar': '644',
  'dead-letters': '755',
  'image-reference': '644',
  'ingest.example.yaml': '644',
  'nats.conf': '644',
  'nginx.conf.example': '644',
  'send-example': '755',
  'setup': '755',
};

/// Answers setup's questions from the environment and records each call.
const _fakeDocker = r'''
#!/bin/sh
echo "$1" >> "$FAKE_CALLS"
case $1 in
  version) echo "$FAKE_ENGINE"; test -n "$FAKE_ENGINE" ;;
  image) test -n "$FAKE_IMAGE" ;;
esac
''';

Future<Directory> _scratch() async {
  final directory = await Directory.systemTemp.createTemp('correlia-m3c6-');
  addTearDown(() => directory.delete(recursive: true));
  return directory;
}

/// Copies the shipped templates to [directory] for an [image] of any name.
Future<void> _copyTemplates(Directory directory, String image) async {
  for (final entity in _templates.listSync().whereType<File>()) {
    await entity.copy('${directory.path}/${entity.uri.pathSegments.last}');
  }
  final compose = File('${directory.path}/compose.yaml');
  final source = await compose.readAsString();
  await compose.writeAsString(source.replaceAll('@CORRELIA_IMAGE@', image));
  await File('${directory.path}/image-reference').writeAsString('$image\n');
}

/// Runs [program] and returns its output, without printing it on a failure
/// that shows the canary.
Future<String> _run(String program, List<String> args, {String? from}) async {
  final result = await Process.run(program, args, workingDirectory: from);
  final output = '${result.stdout}${result.stderr}';
  expect(output.contains(_canary), isFalse, reason: '$program shows a canary');
  expect(result.exitCode, 0, reason: '$program $args: $output');
  return '${result.stdout}'.trim();
}

void main() {
  test('missing_local_image_cannot_pull_or_build', () async {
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
    await _copyTemplates(directory, tag);
    Future<ProcessResult> compose(List<String> args) => Process.run(
      'docker',
      ['compose', '-p', project, ...args],
      workingDirectory: directory.path,
    );
    addTearDown(() => compose(['down', '-v']));
    final result = await compose(['up', '--no-deps', 'stream-init']);
    expect(result.exitCode, isNot(0));
    expect('${result.stderr}', allOf(contains('No such image'), contains(tag)));
    expect(connectionCount, 0);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('setup_requires_supported_daemon', () async {
    final directory = await _scratch();
    final install = await Directory('${directory.path}/install').create();
    await _copyTemplates(install, 'correlia:fixture');
    final calls = File('${directory.path}/calls');
    final docker = File('${directory.path}/docker');
    await docker.writeAsString(_fakeDocker.trimLeft());
    await _run('chmod', ['700', docker.path, '${install.path}/setup']);

    final files = install.listSync().length;
    for (final (engine, image, called, message) in [
      ('28.3.2', 'loaded', ['version'], '28.3.2'),
      ('', 'loaded', ['version'], 'is Docker running'),
      ('unknown', 'loaded', ['version'], 'unknown'),
      ('28.3.3', '', ['version', 'image'], 'docker load -i correlia-image.tar'),
      ('28.3.3', 'loaded', ['version', 'image', 'volume', 'run'], null),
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
          'FAKE_IMAGE': image,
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

  test(
    'canaries_absent_from_context_image_history_args_and_logs',
    () async {
      final candidate = Platform.environment['CORRELIA_EVAL_CANDIDATE'];
      if (candidate == null) {
        fail('Set CORRELIA_EVAL_CANDIDATE to the checked candidate archive');
      }
      final directory = await _scratch();
      final checkout = '${directory.path}/checkout';
      final bundle = '${directory.path}/bundle';
      await _run('git', [
        ...['clone', '--quiet', '--shared', '--no-tags'],
        ...[_projectRoot.path, checkout],
      ]);
      for (final part in ['evaluation', 'packaging']) {
        await _run('cp', [
          ...['-a', '--', '${_projectRoot.path}/tool/$part/.'],
          '$checkout/tool/$part/',
        ]);
      }
      // The modes in a private checkout must not reach the bundle.
      await _run('chmod', ['-R', 'go-rwx', '$checkout/tool/evaluation']);
      for (final name in [
        'correlia_server/config/passwords.yaml',
        '.private/secret',
        'build/evaluation/old',
        'tool/evaluation/bundle/.private/local-test',
        'tool/evaluation/bundle/ingest.yaml',
      ]) {
        final file = await File('$checkout/$name').create(recursive: true);
        await file.writeAsString(_canary);
      }

      // This also scans the inputs, history and every layer for the canary.
      await _run('bash', [
        'tool/evaluation/build.sh',
        ...[bundle, File(candidate).absolute.path],
      ], from: checkout);
      final reference = File('$bundle/image-reference').readAsStringSync();
      final image = reference.trim();
      addTearDown(() => _run('docker', ['image', 'rm', image]));

      final modes = await _run('find', [
        ...[bundle, '-mindepth', '1', '-printf', r'%P %m\n'],
      ]);
      expect({
        for (final line in modes.split('\n'))
          line.split(' ').first: line.split(' ').last,
      }, _shipped);
      final leaked = await Process.run('grep', ['-rlF', _canary, bundle]);
      expect(leaked.exitCode, 1, reason: 'the bundle holds a private input');
      final compose = File('$bundle/compose.yaml').readAsStringSync();
      expect(compose, contains("image: '$image'"));
      final saved =
          jsonDecode(
                await _run('tar', [
                  ...['-xOf', '$bundle/correlia-image.tar', 'manifest.json'],
                ]),
              )
              as List<Object?>;
      expect(saved.single, containsPair('RepoTags', [image]));

      final output = Platform.environment['CORRELIA_EVAL_VERIFIED_BUNDLE'];
      if (output != null) await _run('mv', ['-T', '--', bundle, output]);
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
