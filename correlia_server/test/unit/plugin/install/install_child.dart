import 'dart:io';
import 'package:correlia_server/src/plugin/install/installer.dart';
import 'package:correlia_server/src/plugin/install/install_fs.dart';

void main(List<String> args) {
  try {
    final [root, source, stop, inspect] = args;
    final fs = InstallFs(
      observe: (op, path) {
        if (op == stop) exit(77);
        if (inspect == 'race' &&
            ['lockPrepared', 'lockPublished', 'locked'].contains(op)) {
          stdout.writeln(op);
          if (stdin.readLineSync() == null) exit(79);
        }
        if (op == inspect) {
          stdout.writeln('${FileStat.statSync(path).mode & 0xfff} $path');
          if (op == 'staged') {
            if (Directory('$root/_installed').existsSync()) exit(78);
            for (final e in Directory(root).listSync(recursive: true)) {
              stdout.writeln('${e.statSync().mode & 0xfff} ${e.path}');
            }
          }
        }
      },
    );
    stdout.writeln(
      PluginInstaller(
        fs: fs,
      ).install(root, 'output-nats', '1.0.0', {'linux_amd64': source}).name,
    );
  } on FileSystemException catch (e) {
    stderr.writeln(e);
    exitCode = 1;
  }
}
