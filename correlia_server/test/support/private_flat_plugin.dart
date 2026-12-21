import 'dart:io';

import 'package:correlia_tool/correlia_tool.dart';
import 'package:crypto/crypto.dart';

/// Pins a private copy so a concurrent rebuild cannot change launch bytes.
///
/// Tests use a private layout for format 3 or a private flat copy for older
/// pins. Never rewrite or delete another run's copy. The build publishes by
/// rename. The development server likewise launches only from its private
/// directory, even when `build/plugins/` was missing at startup.
Future<({Directory directory, File executable, String digest})>
privateFlatPluginCopy({Directory? source, String name = 'output-nats'}) async {
  final root = createPrivateTree();
  try {
    final directory =
        source ?? Directory('${Directory.current.parent.path}/build/plugins');
    final executable = File('${root.path}/$name');
    await File(
      '${directory.path}/$name',
    ).openRead().pipe(executable.openWrite());
    final chmod = await Process.run('chmod', ['700', executable.path]);
    if (chmod.exitCode != 0) {
      throw FileSystemException('Cannot set executable mode', executable.path);
    }
    final digest = await sha256.bind(executable.openRead()).first;
    return (directory: root, executable: executable, digest: digest.toString());
  } on Object {
    await root.delete(recursive: true);
    rethrow;
  }
}
