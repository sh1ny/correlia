import 'dart:io';

import 'package:correlia_server/src/plugin/install/entry_check.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_server/src/plugin/install/lockfile.dart';

typedef InstalledEntry = ({String name, String version, String executable});

/// Resolve the lockfile pin and verify every component before any process starts.
Future<InstalledEntry> selectEntry(
  String directory,
  String name,
  String version,
) async {
  final entry = readPluginLockfile(directory).find(name, version);
  final digest = entry?.platforms[hostPlatform];
  if (entry == null || digest == null) {
    throw FileSystemException(
      'missing $name $version $hostPlatform',
      directory,
    );
  }
  try {
    final executable = await checkedPluginPath(
      directory,
      name,
      version,
      hostPlatform,
      digest,
    );
    return (name: entry.name, version: entry.version, executable: executable);
  } on PluginChecksumMismatch catch (error) {
    throw FileSystemException('mismatch $name $version', error.path);
  } on FileSystemException catch (error) {
    final result = error.osError?.errorCode == 2 ? 'missing' : 'unsafe';
    throw FileSystemException(
      '$result $name $version: ${error.message}',
      error.path,
    );
  }
}
