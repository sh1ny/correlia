import 'dart:io';
import 'dart:math';

import 'entry_check.dart';
import 'install_fs.dart';
import 'install_source.dart';
import 'layout.dart';
import 'preflight.dart';

/// The lock is created at 0600 and staging at 0700. Build everything else
/// inside staging: narrowing a public mode would not revoke an open handle.
final class InstallStaging {
  InstallStaging._(this.plan, this.name, this.directory);
  final InstallPlan plan;
  final String name;
  final InstallFd directory;
  InstallFs get fs => plan.fs;
  final _staged = <String, InstallFd>{};

  static InstallStaging create(InstallPlan plan) {
    final random = Random.secure();
    final root = plan.root;
    while (true) {
      final suffix = List.generate(
        16,
        (_) => random.nextInt(16).toRadixString(16),
      ).join();
      final name = '$stagingPrefix$suffix';
      try {
        root.mkdir(name);
      } on FileSystemException catch (e) {
        if (e.osError?.errorCode == 17) continue;
        rethrow;
      }
      plan.fs.observe?.call('stageCreated', '${root.path}/$name');
      return InstallStaging._(plan, name, _openNew(root, name));
    }
  }

  static InstallFd _openNew(InstallFd parent, String name) {
    parent.chmodAt(name, 0x1c0);
    final dir = openLayoutDirectory(parent, name, parent.stat().mount);
    if (dir.stat().mode != 0x1c0) {
      dir.close();
      throw FileSystemException('Unsafe staging mode', dir.path);
    }
    return dir;
  }

  /// Rehash each staged copy, sync it and close every writable executable
  /// descriptor before publication. Otherwise a racing exec can fail ETXTBSY.
  void stage() {
    for (final source in plan.sources.values) {
      final platform = source.platform;
      if (plan.existing.containsKey(platform)) continue;
      var parent = directory;
      var relative = '';
      for (final part in [installedName, plan.name, plan.version, platform]) {
        relative = relative.isEmpty ? part : '$relative/$part';
        parent = _staged.putIfAbsent(relative, () {
          parent.mkdir(part);
          return _openNew(parent, part);
        });
      }
      parent.create(plan.name, mode: 0x1c0).use((file) {
        file.chmod(0x1c0);
        try {
          source.file.copyTo(
            file,
            maxPluginBytes,
            onChunk: fs.observe == null
                ? null
                : () => fs.observe!('copyChunk', file.path),
          );
          if (hashDescriptor(file) != plan.entry.platforms[platform]) {
            throw FileSystemException('Source changed', source.file.path);
          }
        } on FileSystemException catch (e) {
          throw FileSystemException(
            '${source.argument}: ${e.message}',
            e.path,
            e.osError,
          );
        }
        fs.sync(file);
      });
    }
    for (final dir in _staged.values.toList().reversed) {
      fs.sync(dir);
    }
    fs.sync(directory);
    fs.observe?.call('staged', directory.path);
  }

  void publish() {
    // Move only the first absent component on each branch. If the common
    // ancestor was absent, one move publishes both platforms together.
    for (final relative in _staged.keys) {
      if (plan.directories.containsKey(relative)) continue;
      final slash = relative.lastIndexOf('/');
      final parent = slash < 0 ? '' : relative.substring(0, slash);
      final destination = parent.isEmpty ? plan.root : plan.directories[parent];
      if (destination != null) {
        fs.publish(
          parent.isEmpty ? directory : _staged[parent]!,
          destination,
          relative.substring(slash + 1),
        );
      }
    }
    for (final platform in plan.sources.keys) {
      final path = '${plan.folder}/$platform';
      final destination = plan.directories[path];
      if (destination != null && !plan.existing.containsKey(platform)) {
        fs.publish(_staged[path]!, destination, plan.name);
      }
    }
    for (final file in plan.existing.values) {
      if (file.stat().mode != 0x1c0) {
        fs.observe?.call('fchmod', file.path);
        file.chmod(0x1c0);
        fs.observe?.call('modeChanged', file.path);
      }
    }
    // A previous attempt can have died after any rename or chmod. Sync the
    // entire entry, including already correct files and adopted directories.
    for (final platform in plan.sources.keys) {
      var parent = plan.root;
      var relative = '';
      for (final part in [installedName, plan.name, plan.version, platform]) {
        relative = relative.isEmpty ? part : '$relative/$part';
        parent = plan.directories.putIfAbsent(
          relative,
          () => openLayoutDirectory(parent, part, plan.root.stat().mount),
        );
      }
      final file = plan.existing[platform];
      if (file != null) {
        fs.sync(file);
      } else {
        parent.open(plan.name).use(fs.sync);
      }
    }
    for (final dir in plan.directories.values.toList().reversed) {
      fs.sync(dir);
    }
    fs.sync(plan.root);
  }

  void close() {
    for (final dir in _staged.values) {
      dir.close();
    }
    directory.close();
    fs.removeStaging(plan.root, name);
  }
}
