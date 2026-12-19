import 'dart:io';

import 'package:correlia_tool/correlia_tool.dart';
import 'package:test/test.dart';

/// Copies build inputs only. Each demo suite owns its catalog and console.
Future<Directory> demoCheckout() async {
  final tree = createPrivateTree();
  addTearDown(() => tree.deleteSync(recursive: true));
  final repo = await copyTrackedBuildInputs(tree, demo: true);
  final result = await Process.run(
    'mise',
    ['exec', '--', 'flutter', 'pub', 'get', '--offline'],
    workingDirectory: repo.path,
    environment: {'MISE_TRUSTED_CONFIG_PATHS': repo.path},
  );
  if (result.exitCode != 0) fail('${result.stdout}${result.stderr}');
  return Directory('${repo.path}/correlia_server');
}
