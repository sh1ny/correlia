import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'install_fs.dart';
import 'layout.dart';
import 'lockfile.dart';

enum EntryResult { ok, missing, unsafe, mismatch }

/// Validates each path component before opening it and then checks its inode.
InstallFd openLayoutDirectory(InstallFd parent, String name, int mount) {
  final stat = parent.statAt(name);
  final path = '${parent.path}/$name';
  if (stat == null) {
    throw FileSystemException(
      'Missing directory',
      path,
      const OSError('ENOENT', 2),
    );
  }
  final uid = InstallFs.uid;
  validateLayoutDirectory(stat, path, uid: uid, mount: mount);
  final dir = parent.directory(name);
  try {
    final opened = dir.stat();
    requireSameFile(stat, opened, path);
    validateLayoutDirectory(opened, path, uid: uid, mount: mount);
    return dir;
  } on Object {
    dir.close();
    rethrow;
  }
}

/// Hashes only the checked descriptor. Each read yields to the event loop.
Future<String> descriptorDigest(
  InstallFd file, {
  int? limit = maxPluginBytes,
  Future<void> Function()? onRead,
}) async {
  Stream<List<int>> chunks() async* {
    final input = await File(file.procPath).open();
    try {
      var size = 0;
      final buffer = Uint8List(64 * 1024);
      while (true) {
        final count = await input.readInto(buffer);
        if (count == 0) break;
        size += count;
        if (limit != null && size > limit) {
          throw FileSystemException('Executable exceeds 256 MiB', file.path);
        }
        if (onRead != null) await onRead();
        yield count == buffer.length
            ? buffer
            : Uint8List.sublistView(buffer, 0, count);
      }
    } finally {
      await input.close();
    }
  }

  return (await sha256.bind(chunks()).first).toString();
}

void requireExecutable(InstallStat stat, String path, int mount) {
  requireTrusted(stat, path, uid: InstallFs.uid, mount: mount);
  if (!stat.isFile || stat.mode & 0x40 == 0 || stat.size > maxPluginBytes) {
    throw FileSystemException('Unsafe executable type, mode or size', path);
  }
}

/// Checks a versioned executable against a pin without consulting the lockfile.
/// Throws a path-specific error for launch and directory-mode diagnostics.
Future<String> checkedPluginPath(
  String directory,
  String name,
  String version,
  String platform,
  String digest, {
  Future<void> Function()? onRead,
}) async {
  if (!validPluginName(name) ||
      !validPluginVersion(version) ||
      !pluginPlatforms.contains(platform)) {
    throw FileSystemException('Invalid plugin identity', directory);
  }
  var current = openPluginDirectory(directory);
  try {
    final mount = current.stat().mount;
    for (final part in [installedName, name, version, platform]) {
      final parent = current;
      current = openLayoutDirectory(parent, part, mount);
      parent.close();
    }
    final stat = current.statAt(name);
    final path = '${current.path}/$name';
    if (stat == null) {
      throw FileSystemException(
        'Missing executable',
        path,
        const OSError('ENOENT', 2),
      );
    }
    requireExecutable(stat, path, mount);
    final file = current.open(name);
    try {
      final opened = file.stat();
      requireSameFile(stat, opened, path);
      requireExecutable(opened, path, mount);
      if (await descriptorDigest(file, onRead: onRead) != digest) {
        throw PluginChecksumMismatch(path);
      }
      return path;
    } finally {
      file.close();
    }
  } finally {
    current.close();
  }
}

final class PluginChecksumMismatch implements Exception {
  const PluginChecksumMismatch(this.path);
  final String path;
  @override
  String toString() => 'Checksum mismatch: $path';
}

Future<EntryResult> checkPluginEntry(
  String directory,
  String name,
  String version,
  String platform,
  String digest, {
  Future<void> Function()? onRead,
}) async {
  try {
    await checkedPluginPath(
      directory,
      name,
      version,
      platform,
      digest,
      onRead: onRead,
    );
    return EntryResult.ok;
  } on PluginChecksumMismatch {
    return EntryResult.mismatch;
  } on FileSystemException catch (e) {
    return e.osError?.errorCode == 2 ? EntryResult.missing : EntryResult.unsafe;
  }
}
