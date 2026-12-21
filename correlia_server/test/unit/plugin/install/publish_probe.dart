import 'dart:io';

import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_server/src/plugin/install/installer.dart';

void main(List<String> arguments) {
  final [directory, source] = arguments;
  final fs = InstallFs(
    observe: (operation, _) {
      if (operation != 'published') return;
      final result = Process.runSync(
        '$directory/_installed/demo/1.0.0/linux_amd64/demo',
        [],
      );
      stdout.writeln('published: ${result.exitCode}');
    },
  );
  PluginInstaller(
    fs: fs,
  ).install(directory, 'demo', '1.0.0', {'linux_amd64': source});
}
