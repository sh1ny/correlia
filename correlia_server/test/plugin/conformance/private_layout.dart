import 'dart:io';

import 'package:correlia_server/src/plugin/install/command.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_tool/correlia_tool.dart';

import '../../support/private_flat_plugin.dart';

/// Installs a private copy for one conformance run.
///
/// Tests pin and launch their own installed layout (format 3) or flat copy
/// (format 2). Never overwrite another run's copy. Builds publish by rename;
/// the development server likewise starts only from its private snapshot,
/// even when no build existed at startup.
final class PrivateLayout {
  PrivateLayout._(this.source, this.directory);
  final Directory source, directory;
  static Future<PrivateLayout> install({
    Directory? source,
    void Function(Directory)? onCreated,
  }) async {
    final copy = await privateFlatPluginCopy(source: source);
    try {
      onCreated?.call(copy.directory);
      final root = createPrivateTree();
      try {
        onCreated?.call(root);
        final errors = StringBuffer();
        final status = await runPluginCommand(
          [
            'install',
            '--dir',
            root.path,
            '--name',
            'output-nats',
            '--version',
            outputNatsVersion(),
            '--platform',
            '$hostPlatform=${copy.executable.path}',
          ],
          const {},
          StringBuffer(),
          errors,
        );
        if (status != 0) {
          throw FileSystemException(errors.toString(), root.path);
        }
        return PrivateLayout._(copy.directory, root);
      } on Object {
        await root.delete(recursive: true);
        rethrow;
      }
    } on Object {
      await copy.directory.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> dispose() async {
    try {
      if (directory.existsSync()) await directory.delete(recursive: true);
    } finally {
      if (source.existsSync()) await source.delete(recursive: true);
    }
  }
}

String outputNatsVersion() =>
    File('../plugins/output-nats/VERSION').readAsStringSync().trim();
