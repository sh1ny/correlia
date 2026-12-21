import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'install_fs.dart';
import 'layout.dart';

const _maxBytes = 64 * 1024;
const _maxEntries = 256;
const _protocol = 'correlia.plugin.v1';
final _name = RegExp(r'^[a-z0-9][a-z0-9._-]{0,63}$');
final _version = RegExp(
  r'^(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$',
);
final _leadingZero = RegExp(r'^0[0-9]+$');
final _checksum = RegExp(r'^[a-f0-9]{64}$');

bool validPluginName(String value) => _name.hasMatch(value);

bool validPluginVersion(String value) {
  if (value.length > 64) return false;
  final match = _version.firstMatch(value);
  return match != null &&
      !(match[1]?.split('.').any(_leadingZero.hasMatch) ?? false);
}

Never _malformed(String field) =>
    throw FileSystemException('Malformed lockfile at $field', lockfileName);

/// One immutable version, including every platform it was published for.
final class PluginEntry {
  PluginEntry(
    this.name,
    this.version,
    Map<String, String> platforms, {
    String field = 'plugins',
  }) : platforms = Map.unmodifiable(platforms) {
    if (!validPluginName(name)) _malformed('$field.name');
    if (!validPluginVersion(version)) _malformed('$field.version');
    if (platforms.isEmpty) _malformed('$field.platforms');
    for (final MapEntry(:key, :value) in platforms.entries) {
      if (!pluginPlatforms.contains(key)) _malformed('$field.platforms');
      if (!_checksum.hasMatch(value)) {
        _malformed('$field.platforms.$key.sha256');
      }
    }
  }
  final String name, version;
  final Map<String, String> platforms;

  static PluginEntry _parse(Object? value, int index) {
    final field = 'plugins[$index]';
    if (value is! Map<String, Object?> || value.length != 4) _malformed(field);
    if (value['protocol'] != _protocol) _malformed('$field.protocol');
    final name = value['name'],
        version = value['version'],
        platforms = value['platforms'];
    if (name is! String) _malformed('$field.name');
    if (version is! String) _malformed('$field.version');
    if (platforms is! Map<String, Object?>) _malformed('$field.platforms');
    final hashes = <String, String>{};
    for (final MapEntry(:key, :value) in platforms.entries) {
      if (!pluginPlatforms.contains(key)) _malformed('$field.platforms');
      if (value case {
        'sha256': final String hash,
      } when value is Map<String, Object?> && value.length == 1) {
        hashes[key] = hash;
      } else {
        _malformed('$field.platforms.$key.sha256');
      }
    }
    return PluginEntry(name, version, hashes, field: field);
  }

  Map<String, Object> _json() => {
    'name': name,
    'platforms': {
      for (final platform in pluginPlatforms)
        if (platforms[platform] case final hash?) platform: {'sha256': hash},
    },
    'protocol': _protocol,
    'version': version,
  };
}

final class PluginLockfile {
  factory PluginLockfile(List<PluginEntry> entries) {
    if (entries.length > _maxEntries) _malformed('plugins');
    final keys = <(String, String)>{};
    for (final (index, entry) in entries.indexed) {
      if (!keys.add((entry.name, entry.version))) _malformed('plugins[$index]');
    }
    final sorted = entries.toList()
      ..sort(
        (a, b) => a.name == b.name
            ? a.version.compareTo(b.version)
            : a.name.compareTo(b.name),
      );
    return PluginLockfile._(List.unmodifiable(sorted));
  }
  PluginLockfile._(this.entries);
  final List<PluginEntry> entries;

  PluginEntry? find(String name, String version) {
    for (final entry in entries) {
      if (entry.name == name && entry.version == version) return entry;
    }
    return null;
  }

  Uint8List bytes() {
    final encoded = utf8.encode(
      '${jsonEncode({
        'format': 1,
        'plugins': [for (final entry in entries) entry._json()],
      })}\n',
    );
    if (encoded.length > _maxBytes) _malformed('size');
    return encoded;
  }

  static PluginLockfile parse(Uint8List bytes) {
    if (bytes.length > _maxBytes) _malformed('size');
    final Object? data;
    try {
      data = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      _malformed('JSON');
    }
    if (data is! Map<String, Object?> || data.length != 2) _malformed('root');
    if (data['format'] != 1) _malformed('format');
    final plugins = data['plugins'];
    if (plugins is! List<Object?> || plugins.length > _maxEntries) {
      _malformed('plugins');
    }
    final result = PluginLockfile([
      for (final (i, value) in plugins.indexed) PluginEntry._parse(value, i),
    ]);
    final expected = result.bytes();
    if (bytes.length != expected.length) _malformed('canonical bytes');
    for (var i = 0; i < bytes.length; i++) {
      if (bytes[i] != expected[i]) _malformed('canonical bytes');
    }
    return result;
  }
}

void validateLockfileStat(
  InstallStat stat,
  String path, {
  required int uid,
  int? installMount,
}) {
  if (!stat.isFile || (installMount != null && stat.links != 1)) {
    throw FileSystemException('Unsafe lockfile type or link count', path);
  }
  requireTrusted(stat, path, uid: uid, mount: installMount);
  if (stat.size > _maxBytes) {
    throw FileSystemException('Malformed lockfile at size', path);
  }
}

/// Startup, verify and directory-mode conformance hold no install lock. They
/// validate the opened generation, even if an atomic rename changed its inode
/// after lookup. Only the installer compares identities while holding the lock.
/// Launch checks the pinned executable checksum without opening the lockfile.
PluginLockfile readPluginLockfile(
  String directory, {
  void Function()? beforeOpen,
}) => openPluginDirectory(
  directory,
).use((root) => readLockfileAt(root, beforeOpen: beforeOpen));

PluginLockfile readLockfileAt(
  InstallFd root, {
  bool installing = false,
  void Function()? beforeOpen,
}) {
  final path = '${root.path}/$lockfileName';
  final stat = root.statAt(lockfileName);
  if (stat == null) {
    if (installing) return PluginLockfile([]);
    throw FileSystemException('Missing lockfile', path);
  }
  final mount = installing ? root.stat().mount : null;
  final uid = InstallFs.uid;
  validateLockfileStat(stat, path, uid: uid, installMount: mount);
  beforeOpen?.call();
  return root.open(lockfileName).use((file) {
    final opened = file.stat();
    validateLockfileStat(opened, path, uid: uid, installMount: mount);
    if (installing) requireSameFile(stat, opened, path);
    final bytes = file.read(_maxBytes);
    if (bytes.length != opened.size) {
      throw FileSystemException('Incomplete lockfile', path);
    }
    try {
      return PluginLockfile.parse(bytes);
    } on FileSystemException catch (e) {
      throw FileSystemException(e.message, path);
    }
  });
}
