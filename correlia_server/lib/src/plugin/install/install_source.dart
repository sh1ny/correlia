import 'dart:collection';
import 'dart:io';

import 'package:correlia_server/src/plugin/install/install_usage.dart';
import 'package:crypto/crypto.dart';

import 'install_fs.dart';
import 'install_lock.dart';
import 'layout.dart';

final class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

String hashDescriptor(InstallFd file) {
  file.rewind();
  final result = _DigestSink();
  final sink = sha256.startChunkedConversion(result);
  file.consume(maxPluginBytes, sink.add);
  sink.close();
  return result.value.toString();
}

/// One pinned input. Relative links start at the link's checked parent, not
/// the process directory. Never normalize away a directory before checking it.
final class InstallSource {
  InstallSource._(this.platform, this.argument, this.file, this.identity);
  final String platform, argument;
  final InstallFd file;
  final FileIdentity identity;
  String digest() => hashDescriptor(file);

  static InstallSource open(
    InstallFs fs,
    InstallFd root,
    InstallLock lock,
    String platform,
    String path,
  ) {
    final argument = '--platform $platform=$path';
    final pending = ListQueue<String>.from(File(path).absolute.path.split('/'));
    final reserved = {lock.identity, ?root.statAt(lockfileName)?.identity};
    final pluginDir = root.stat().identity;
    final uid = InstallFs.uid;
    var current = InstallFs.directory('/', search: true);
    var hops = 0;
    try {
      while (pending.isNotEmpty) {
        final parent = current.stat();
        requireTrusted(parent, current.path, uid: uid, allowRoot: true);
        final part = pending.removeFirst();
        if (part.isEmpty || part == '.') continue;
        if (parent.identity == pluginDir &&
            (part == installedName ||
                part == installLockName ||
                part == lockfileName ||
                isStagingName(part))) {
          throw InstallUsage('$argument: managed plugin path $part');
        }
        final stat = current.statAt(part);
        if (stat == null) {
          throw InstallUsage('$argument: missing source component $part');
        }
        if (stat.isLink) {
          if (++hops > 40) {
            throw InstallUsage('$argument: too many symbolic links');
          }
          final target = Link('${current.procPath}/$part').targetSync();
          for (final component in target.split('/').reversed) {
            pending.addFirst(component);
          }
          if (target.startsWith('/')) {
            current.close();
            current = InstallFs.directory('/', search: true);
          }
          continue;
        }
        if (pending.isNotEmpty) {
          final previous = current;
          current = previous.directory(part, search: true);
          previous.close();
          requireSameFile(stat, current.stat(), current.path);
          continue;
        }
        final resolved = '${current.path}/$part';
        void validate(InstallStat s) {
          requireTrusted(s, resolved, uid: uid, allowRoot: true);
          if (!s.isFile ||
              reserved.contains(
                fs.identity?.call(resolved, s.identity) ?? s.identity,
              )) {
            throw InstallUsage(
              '$argument: not a regular source or aliases a lock',
            );
          }
          if (s.size > maxPluginBytes) {
            throw InstallUsage('$argument: source exceeds 256 MiB');
          }
        }

        validate(stat);
        fs.observe?.call('openSource', resolved);
        final file = current.open(part);
        try {
          final opened = file.stat();
          requireSameFile(stat, opened, resolved);
          validate(opened);
          return InstallSource._(platform, argument, file, opened.identity);
        } on Object {
          file.close();
          rethrow;
        }
      }
      throw InstallUsage('$argument: expected a file');
    } on FileSystemException catch (e) {
      throw InstallUsage('$argument: ${e.message}: ${e.path}');
    } finally {
      current.close();
    }
  }
}
