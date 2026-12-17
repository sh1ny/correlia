import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

final _bundlePath = Platform.environment['CORRELIA_EVAL_TEST_BUNDLE'];

/// One test-owned Compose installation and its independent private inputs.
final class EvaluationInstall {
  EvaluationInstall._(this.directory);

  /// The isolated installation directory, without a development checkout.
  final Directory directory;

  /// The Compose name, also used to identify test-owned Docker resources.
  String get project =>
      directory.uri.pathSegments.reversed.skip(1).first.toLowerCase();

  /// Prepares an installation from the job's already built bundle.
  static Future<EvaluationInstall> create() async {
    final directory = await Directory.systemTemp.createTemp('correlia-m3c6-');
    final install = EvaluationInstall._(directory);
    addTearDown(() async {
      try {
        if (File('${directory.path}/compose.yaml').existsSync()) {
          await install.checked(['down', '-v', '--remove-orphans']);
        }
      } finally {
        await directory.delete(recursive: true);
      }
    });
    final bundle = _bundlePath;
    if (bundle == null) {
      throw StateError('Set CORRELIA_EVAL_TEST_BUNDLE to the checked bundle');
    }
    for (final entity in Directory(bundle).listSync().whereType<File>()) {
      final name = entity.uri.pathSegments.last;
      if (name != 'correlia-image.tar' && !name.endsWith('.md')) {
        await entity.copy('${directory.path}/$name');
      }
    }
    await install.execute('chmod', ['700', 'setup']);
    return install;
  }

  /// Returns an installation-relative file.
  File file(String name) => File('${directory.path}/$name');

  /// Runs [program] in the installation with the same project identity as Compose.
  Future<ProcessResult> execute(String program, List<String> args) =>
      Process.run(
        program,
        args,
        workingDirectory: directory.path,
        environment: {'COMPOSE_PROJECT_NAME': project},
      );

  /// Runs a Compose command against the owned stack.
  Future<ProcessResult> compose(List<String> args) =>
      execute('docker', ['compose', ...args]);

  /// Runs a Compose command and returns its successful output.
  Future<String> checked(List<String> args) async {
    final result = await compose(args);
    expect(
      result.exitCode,
      0,
      reason: 'docker compose $args: ${result.stderr}',
    );
    return '${result.stdout}';
  }

  /// Runs setup without exposing its contents in the arguments.
  Future<ProcessResult> setup() => execute('./setup', const []);

  /// Reads the stable names of the files created by setup.
  Map<String, String> privateFiles() => {
    for (final file in Directory(
      '${directory.path}/.private',
    ).listSync().whereType<File>())
      file.uri.pathSegments.last: base64Encode(file.readAsBytesSync()),
  };
}
