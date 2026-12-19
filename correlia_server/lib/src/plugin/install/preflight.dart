import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_server/src/plugin/install/install_usage.dart';

import 'entry_check.dart';
import 'install_fs.dart';
import 'install_lock.dart';
import 'install_source.dart';
import 'layout.dart';
import 'lockfile.dart';

enum InstallOutcome { installed, repaired, unchanged }

/// The descriptors and checksums from read-only preflight. Existing binaries
/// stay open read-only until their final sync. The caller retains [root].
final class InstallPlan {
  InstallPlan._(this.root, this.fs, this.name, this.version);
  final InstallFd root;
  final InstallFs fs;
  final String name, version;
  final sources = <String, InstallSource>{};
  final directories = <String, InstallFd>{};
  final existing = <String, InstallFd>{};
  late final PluginEntry entry;
  late final InstallOutcome outcome;
  Uint8List? newLockfile;
  String get folder => '$installedName/$name/$version';

  static InstallPlan prepare(
    InstallFd root,
    InstallFs fs,
    InstallLock lock,
    String name,
    String version,
    Map<String, String> inputs,
  ) {
    final plan = InstallPlan._(root, fs, name, version);
    try {
      for (final platform in pluginPlatforms) {
        if (inputs[platform] case final path?) {
          plan.sources[platform] = InstallSource.open(
            fs,
            root,
            lock,
            platform,
            path,
          );
        }
      }
      final catalog = readLockfileAt(root, installing: true);
      plan.entry = PluginEntry(name, version, {
        for (final source in plan.sources.values)
          source.platform: source.digest(),
      });
      fs.observe?.call('hashed', root.path);
      final previous = catalog.find(name, version);
      if (previous != null &&
          (previous.platforms.length != inputs.length ||
              plan.entry.platforms.entries.any(
                (e) => previous.platforms[e.key] != e.value,
              ))) {
        throw FileSystemException(
          'Immutable entry $name $version has different bytes or platforms',
          '${root.path}/$lockfileName',
        );
      }
      plan._inspect(lock);
      if (previous == null) {
        plan.newLockfile = PluginLockfile([
          ...catalog.entries,
          plan.entry,
        ]).bytes();
        plan.outcome = InstallOutcome.installed;
      } else {
        plan.outcome =
            plan.existing.length != inputs.length ||
                plan.existing.values.any((file) => file.stat().mode != 0x1c0)
            ? InstallOutcome.repaired
            : InstallOutcome.unchanged;
      }
      return plan;
    } on Object {
      plan.close();
      rethrow;
    }
  }

  void _inspect(InstallLock lock) {
    final mount = root.stat().mount;
    final uid = InstallFs.uid;
    final versionDir = folder;
    for (final relative in [
      installedName,
      '$installedName/$name',
      versionDir,
      for (final platform in sources.keys) '$versionDir/$platform',
    ]) {
      final slash = relative.lastIndexOf('/');
      final parent = slash < 0
          ? root
          : directories[relative.substring(0, slash)];
      if (parent == null) continue;
      final part = relative.substring(slash + 1);
      final stat = parent.statAt(part);
      if (stat == null) continue;
      final path = '${parent.path}/$part';
      if (relative.startsWith('$versionDir/')) {
        for (final other in sources.keys) {
          if (other != part &&
              parent.statAt(other)?.identity == stat.identity) {
            throw FileSystemException(
              'Platform directories share an inode: ${parent.path}/$other',
              path,
            );
          }
        }
      }
      if ((fs.owner?.call(path, stat.uid) ?? stat.uid) != uid) {
        throw FileSystemException('Unsafe directory owner', path);
      }
      directories[relative] = openLayoutDirectory(parent, part, mount);
    }
    for (final platform in sources.keys) {
      final dir = directories['$versionDir/$platform'];
      if (dir == null) continue;
      final stat = dir.statAt(name);
      if (stat == null) continue;
      final path = '${dir.path}/$name';
      for (final source in sources.values) {
        if (source.identity == stat.identity) {
          throw InstallUsage('${source.argument}: alias of $path');
        }
      }
      void check(InstallStat s) {
        if (s.mount != mount) {
          throw FileSystemException('Different mount', path);
        }
        if (!s.isFile ||
            s.uid != uid ||
            s.links != 1 ||
            s.mode & 0x12 != 0 ||
            s.identity == lock.identity ||
            s.size > maxPluginBytes) {
          throw FileSystemException(
            'Unsafe executable: stop its outputs and remove the file before repairing',
            path,
          );
        }
        if (s.mode & 0x100 == 0) {
          throw FileSystemException(
            'Please restore owner read before repairing',
            path,
          );
        }
      }

      check(stat);
      final file = existing[platform] = dir.open(name);
      final opened = file.stat();
      requireSameFile(stat, opened, path);
      check(opened);
      if (hashDescriptor(file) != entry.platforms[platform]) {
        throw FileSystemException(
          'Different bytes: stop its outputs and remove the file before repairing',
          path,
        );
      }
    }
  }

  void close() {
    for (final file in existing.values) {
      file.close();
    }
    for (final directory in directories.values) {
      directory.close();
    }
    for (final source in sources.values) {
      source.file.close();
    }
  }
}
