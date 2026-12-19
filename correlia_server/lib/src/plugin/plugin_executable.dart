import 'dart:convert';
import 'dart:io';

import 'install/entry_check.dart';
import 'install/install_fs.dart';
import 'install/install_lock.dart';
import 'install/layout.dart';
import 'install/lockfile.dart';

/// A configured plugin executable failed an ownership, path or integrity check.
final class PluginExecutableRejected implements Exception {
  const PluginExecutableRejected(this.reason);
  final String reason;
}

/// Checks the pinned digest, never the current lockfile. A replacement of
/// both bytes and manifest cannot change what runs for historical work.
/// Install may add missing files or fix a private mode, never replace bytes
/// after this check. Flat targets need trusted parents all the way down:
/// otherwise another user could replace the target before exec. Metadata
/// identity belongs to first-party conformance, not launch admission.
Future<String> verifyPluginExecutable(
  String directory,
  String name,
  String? digest, {
  String? version,
}) async {
  if (digest == null) {
    throw const PluginExecutableRejected('missing checksum for host platform');
  }
  try {
    if (version != null) {
      return await checkedPluginPath(
        directory,
        name,
        version,
        hostPlatform,
        digest,
      );
    }
    if (!validPluginName(name)) {
      throw const PluginExecutableRejected('invalid file name');
    }
    final root = openPluginDirectory(directory);
    var current = root;
    try {
      // Only collapse `..` after checking every directory on the supplied path.
      final canonicalRoot = Link(root.procPath).targetSync();
      final prefix = canonicalRoot == '/' ? '/' : '$canonicalRoot/';
      final resolved = await File('$prefix$name').resolveSymbolicLinks();
      if (!resolved.startsWith(prefix)) {
        throw const PluginExecutableRejected('outside plugin directory');
      }
      final parts = resolved.substring(prefix.length).split('/');
      final mount = root.stat().mount;
      for (final part in parts.take(parts.length - 1)) {
        if (isStagingName(part)) {
          throw FileSystemException(
            'staging directory',
            '${current.path}/$part',
          );
        }
        final parent = current;
        current = openLayoutDirectory(parent, part, mount);
        if (parent != root) parent.close();
      }
      final stat = current.statAt(parts.last);
      if (stat == null) {
        throw const PluginExecutableRejected('missing executable');
      }
      for (final reserved in [lockfileName, installLockName]) {
        if ((current == root && parts.last == reserved) ||
            root.statAt(reserved)?.identity == stat.identity) {
          throw PluginExecutableRejected('reserved lock file $reserved');
        }
      }
      void check(InstallStat s) {
        requireTrusted(s, resolved, uid: InstallFs.uid, mount: mount);
        if (!s.isFile || s.mode & 0x40 == 0) {
          throw const PluginExecutableRejected(
            'unsafe executable type or mode',
          );
        }
      }

      check(stat);
      final file = current.open(parts.last);
      try {
        final opened = file.stat();
        requireSameFile(stat, opened, resolved);
        check(opened);
        if (await descriptorDigest(file, limit: null) != digest) {
          throw const PluginExecutableRejected('checksum mismatch');
        }
        return resolved;
      } finally {
        file.close();
      }
    } finally {
      if (current != root) current.close();
      root.close();
    }
  } on PluginChecksumMismatch {
    throw const PluginExecutableRejected('checksum mismatch');
  } on FileSystemException catch (e) {
    final rule = e.osError?.errorCode == 2 ? 'missing executable' : e.message;
    final raw = (e.path ?? '').replaceAll(
      RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]'),
      '?',
    );
    final bytes = utf8.encode(raw);
    var end = bytes.length;
    if (end > 256) {
      end = 256;
      while ((bytes[end] & 0xc0) == 0x80) {
        end--;
      }
    }
    throw PluginExecutableRejected(
      '$rule: ${utf8.decoder.convert(bytes, 0, end)}',
    );
  }
}
