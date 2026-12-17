import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

final _projectRoot = Directory.current.parent;
final _templates = Directory('${_projectRoot.path}/tool/evaluation/bundle');

void main() {
  test('missing_local_image_cannot_pull_or_build', () async {
    final directory = await Directory.systemTemp.createTemp('correlia-m3c6-');
    addTearDown(() => directory.delete(recursive: true));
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
    for (final entity in _templates.listSync().whereType<File>()) {
      final name = entity.uri.pathSegments.last;
      if (name == 'compose.yaml') {
        final source = await entity.readAsString();
        await File(
          '${directory.path}/compose.yaml',
        ).writeAsString(source.replaceAll('@CORRELIA_IMAGE@', tag));
      } else if (!name.endsWith('.md')) {
        await entity.copy('${directory.path}/$name');
      }
    }
    Future<ProcessResult> compose(List<String> args) => Process.run(
      'docker',
      ['compose', '-p', project, ...args],
      workingDirectory: directory.path,
    );
    addTearDown(() => compose(['down', '-v']));
    final result = await compose(['up', '--no-deps', 'preflight']);
    expect(result.exitCode, isNot(0));
    expect('${result.stderr}', allOf(contains('No such image'), contains(tag)));
    expect(connectionCount, 0);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test(
    'canaries_absent_from_context_image_history_args_and_logs',
    () async {
      final proof = await Process.run('python3', [
        '${_projectRoot.path}/tool/evaluation/test/image_proof.py',
      ], workingDirectory: _projectRoot.path);
      expect(proof.exitCode, 0, reason: '${proof.stdout}\n${proof.stderr}');
      expect(jsonDecode('${proof.stdout}'), {
        'runtime_context_checked': true,
        'all_image_layers_checked': true,
        'standalone_artifacts_checked': true,
      });
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
