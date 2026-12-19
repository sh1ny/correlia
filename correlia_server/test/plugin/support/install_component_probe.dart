import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_server/src/plugin/install/install_lock.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'install_mount_cases.dart';
import 'package:correlia_server/src/plugin/install/preflight.dart';

void main(List<String> args) => scenario(args, (name, sources) {
  openPluginDirectory(root).use((dir) {
    final fs = InstallFs(
      observe: (op, _) {
        if (op == 'openLock' &&
            args.length == 3 &&
            name.startsWith('lock_file_')) {
          throw StateError('opened lock');
        }
      },
    );
    final lock = InstallLock.acquire(dir, fs);
    try {
      if (!name.startsWith('lock_file_')) {
        final plan = InstallPlan.prepare(
          dir,
          fs,
          lock,
          'demo',
          '1.0.0',
          sources,
        );
        try {
          fs.cleanStaging(dir, {
            for (final input in plan.sources.values)
              input.identity: input.argument,
          });
        } finally {
          plan.close();
        }
      }
    } finally {
      lock.close();
    }
  });
});
