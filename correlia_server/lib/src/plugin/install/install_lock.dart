import 'dart:io';

import 'install_fs.dart';
import 'layout.dart';

const installLockName = '.correlia-plugins.lock';

/// The lock is nonblocking so a stuck installer cannot silently stall the next.
/// Its persistent name always selects the same inode. Normal close unlocks
/// explicitly. On a crash the kernel releases the last open description.
final class InstallLock {
  InstallLock._(this._file, this.identity);
  final InstallFd _file;
  final FileIdentity identity;
  void close() => _file.close();

  static InstallLock acquire(InstallFd root, InstallFs fs) {
    final path = '${root.path}/$installLockName';
    final mount = root.stat().mount;
    void check(InstallStat stat) {
      requireTrusted(stat, path, uid: InstallFs.uid, mount: mount);
      if (!stat.isFile || stat.links != 1 || stat.mode & 0x100 == 0) {
        throw FileSystemException(
          'Unsafe install lock type, link count or owner read',
          path,
        );
      }
    }

    final before = root.statAt(installLockName);
    InstallFd? file;
    try {
      if (before == null) {
        file = fs.createLock(root, installLockName);
        fs.observe?.call('lockPublished', path);
      }
      if (file == null) {
        final lookup = before ?? root.statAt(installLockName);
        if (lookup == null) {
          throw FileSystemException('Missing install lock', path);
        }
        check(lookup);
        fs.observe?.call('openLock', path);
        file = root.open(installLockName);
        requireSameFile(lookup, file.stat(), path);
      }
      final stat = file.stat();
      check(stat);
      try {
        file.lock();
      } on FileSystemException catch (e) {
        if (e.osError?.errorCode == 11) {
          throw FileSystemException('Install lock held', path);
        }
        throw FileSystemException('flock failed', path, e.osError);
      }
      fs.observe?.call('locked', path);
      return InstallLock._(file, stat.identity);
    } on Object {
      file?.close();
      rethrow;
    }
  }
}
