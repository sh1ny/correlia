import 'dart:ffi';
import 'dart:io';

import 'install_fs.dart';

const lockfileName = '_correlia-plugins.lock.json';
const installedName = '_installed';
const stagingPrefix = '._correlia-plugins.install-';
bool isStagingName(String name) =>
    name.startsWith(stagingPrefix) && name.length == stagingPrefix.length + 16;
const maxPluginBytes = 256 * 1024 * 1024;
const pluginPlatforms = ['linux_amd64', 'linux_arm64'];

String get hostPlatform => switch (Abi.current()) {
  Abi.linuxX64 => 'linux_amd64',
  Abi.linuxArm64 => 'linux_arm64',
  _ => throw UnsupportedError('Expected Linux amd64 or arm64'),
};

void requireTrusted(
  InstallStat stat,
  String path, {
  required int uid,
  bool allowRoot = false,
  int? mount,
}) {
  if (mount != null && stat.mount != mount) {
    throw FileSystemException('Different mount', path);
  }
  if (stat.uid != uid && !(allowRoot && stat.uid == 0)) {
    throw FileSystemException('Unsafe owner', path);
  }
  if (stat.mode & 0x12 != 0) {
    throw FileSystemException('Unsafe group or other write permission', path);
  }
}

void validateLayoutDirectory(
  InstallStat stat,
  String path, {
  required int uid,
  required int mount,
}) {
  if (!stat.isDirectory) {
    throw FileSystemException('Expected directory, not a link or file', path);
  }
  requireTrusted(stat, path, uid: uid, mount: mount);
}

/// Walks the supplied path, including every ancestor, without following links.
/// The caller owns the returned descriptor. Ancestors only need search access.
InstallFd openPluginDirectory(String path) {
  if (path.isEmpty) {
    throw FileSystemException('Expected plugin directory', path);
  }
  final parts = Directory(path).absolute.path
      .split('/')
      .where((part) => part.isNotEmpty && part != '.')
      .toList();
  final uid = InstallFs.uid;
  var current = InstallFs.directory('/', search: parts.isNotEmpty);
  try {
    requireTrusted(current.stat(), '/', uid: uid, allowRoot: parts.isNotEmpty);
    for (var i = 0; i < parts.length; i++) {
      final parent = current;
      final ancestor = i + 1 < parts.length;
      current = parent.directory(parts[i], search: ancestor);
      parent.close();
      requireTrusted(
        current.stat(),
        current.path,
        uid: uid,
        allowRoot: ancestor,
      );
    }
    return current;
  } on Object {
    current.close();
    rethrow;
  }
}

/// Refuses a swap before using the opened descriptor for install or launch.
void requireSameFile(InstallStat before, InstallStat opened, String path) {
  if (opened.identity != before.identity || opened.mount != before.mount) {
    throw FileSystemException('File changed during open', path);
  }
}
