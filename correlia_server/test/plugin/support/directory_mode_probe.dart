import 'dart:io';
import 'package:correlia_server/src/plugin/install/installer.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import '../conformance/installed_entry.dart';
import 'install_mount_cases.dart' show bind, stage, root;

Future<void> main(List<String> args) async {
  final fixture = File('$root/fixture');
  const PluginInstaller().install(root, 'output-nats', '1.0.0', {
    hostPlatform: fixture.path,
  });
  final target = '$root/_installed/output-nats/1.0.0/$hostPlatform';
  Directory(stage).createSync();
  fixture.copySync('$stage/output-nats');
  if (args.length == 3) bind(stage, target);
  try {
    final entry = await selectEntry(root, 'output-nats', '1.0.0');
    stdout.writeln('selected ${entry.executable}');
  } on FileSystemException catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  }
}
