import 'entry_check.dart';
import 'layout.dart';
import 'lockfile.dart';

/// Hashing never runs in startup publication. This report and launch check
/// descriptors asynchronously so a large or unused file cannot delay intake.
final class ChecksumReport {
  const ChecksumReport(this.lockfile, this.stopping, {this.onRead});
  final PluginLockfile lockfile;
  final bool Function() stopping;
  final Future<void> Function(String)? onRead;

  Future<void> run(String directory, void Function(String) log) async {
    final platform = hostPlatform;
    for (final entry in lockfile.entries) {
      if (stopping()) break;
      final digest = entry.platforms[platform];
      if (digest == null) continue;
      final result = await checkPluginEntry(
        directory,
        entry.name,
        entry.version,
        platform,
        digest,
        onRead: onRead == null ? null : () => onRead!(entry.name),
      );
      if (result != EntryResult.ok) {
        log(
          'plugin lockfile entry rejected plugin=${entry.name} version=${entry.version} platform=$platform result=${result.name}',
        );
      }
    }
  }
}
