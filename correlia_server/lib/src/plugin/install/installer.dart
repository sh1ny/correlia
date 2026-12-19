import 'install_fs.dart';
import 'install_lock.dart';
import 'install_usage.dart';
import 'layout.dart';
import 'lockfile.dart';
import 'preflight.dart';
import 'staging.dart';

final class PluginInstaller {
  const PluginInstaller({this.fs = const InstallFs()});
  final InstallFs fs;

  /// Installs one plugin version under a validated directory.
  ///
  /// Takes the persistent lock once and never changes an existing lock file.
  /// Ownership, link, mount and inode checks exclude aliases of that lock
  /// before other opens. Preflight checks all inputs and destinations before
  /// cleanup. Only creating the lock and restoring owner permissions on
  /// leftover staging directories during recovery may precede a refusal.
  ///
  /// A source descriptor pins its inode, not its contents. Hash and copy from
  /// that descriptor and rehash the staged copy. Sync every executable in the
  /// entry and every directory on its paths up to and including the plugin
  /// directory before publishing the entry in the lockfile or reporting success.
  InstallOutcome install(
    String directory,
    String name,
    String version,
    Map<String, String> sources,
  ) {
    if (!validPluginName(name)) throw const InstallUsage('Invalid --name');
    if (!validPluginVersion(version)) {
      throw const InstallUsage('Invalid --version');
    }
    if (sources.isEmpty ||
        sources.entries.any(
          (e) => !pluginPlatforms.contains(e.key) || e.value.isEmpty,
        )) {
      throw const InstallUsage('Invalid --platform');
    }
    return openPluginDirectory(directory).use((root) {
      final lock = InstallLock.acquire(root, fs);
      try {
        final plan = InstallPlan.prepare(
          root,
          fs,
          lock,
          name,
          version,
          sources,
        );
        try {
          fs.cleanStaging(root, {
            for (final input in plan.sources.values)
              input.identity: input.argument,
          });
          final stage = InstallStaging.create(plan);
          try {
            stage.stage();
            stage.publish();
            if (plan.newLockfile case final bytes?) {
              stage.directory.create(lockfileName).use((file) {
                file.chmod(0x180);
                file.write(bytes);
                fs.sync(file);
              });
              fs.observe?.call(
                'lockfileSynced',
                '${stage.directory.path}/$lockfileName',
              );
              final target = '${root.path}/$lockfileName';
              fs.observe?.call('beforeLockRename', target);
              stage.directory.rename(
                lockfileName,
                root,
                lockfileName,
                replace: true,
              );
              fs.observe?.call('lockRenamed', target);
              fs.sync(root);
            }
            return plan.outcome;
          } finally {
            stage.close();
          }
        } finally {
          plan.close();
        }
      } finally {
        lock.close();
      }
    });
  }
}
