import 'dart:convert';
import 'dart:io';

/// Copies the tracked inputs needed to build and test in a disposable checkout.
///
/// [scratch] must be a fresh private tree. The copy includes neither untracked
/// files nor the developer's credentials, build products or documentation.
Future<Directory> copyTrackedBuildInputs(
  Directory scratch, {
  bool demo = false,
}) async {
  final root = Directory.current.parent;
  final files = await Process.run(
    'git',
    [
      'ls-files',
      '-z',
      '--cached',
      '--',
      'mise.toml',
      'pubspec.yaml',
      'pubspec.lock',
      ':(glob)**/pubspec.yaml',
      'tool/bin/',
      'tool/lib/',
      'tool/natsdev/',
      'plugins/',
      'correlia_client/lib/',
      'correlia_server/lib/',
      'correlia_server/bin/',
      'correlia_server/config/',
      'correlia_server/schema/',
      'correlia_server/migrations/',
      'correlia_server/test/plugin/',
      'correlia_server/test/support/',
      if (demo) ...[
        'correlia_server/tool/demo/',
        'correlia_server/tool/simulate.dart',
        'correlia_server/tool/simulate_cli.dart',
        'correlia_server/web/',
        'correlia_flutter/',
      ],
      ':!*.md',
      ':!**/docs/**',
      ':!**/README*',
      ':!**/LICENSE*',
    ],
    workingDirectory: root.path,
    stdoutEncoding: utf8,
  );
  if (files.exitCode != 0) {
    throw StateError('Cannot list build inputs: ${files.stderr}');
  }
  final copy = Directory('${scratch.path}/repo')..createSync();
  final dirs = {copy.path};
  for (final relative in (files.stdout as String).split('\x00')) {
    if (relative.isEmpty) continue;
    final target = File('${copy.path}/$relative');
    if (dirs.add(target.parent.path)) {
      target.parent.createSync(recursive: true);
      for (
        var dir = target.parent.parent;
        dir.path != copy.path;
        dir = dir.parent
      ) {
        if (!dirs.add(dir.path)) break;
      }
    }
    await File('${root.path}/$relative').copy(target.path);
  }
  final result = await Process.run('chmod', ['700', '--', ...dirs]);
  if (result.exitCode != 0) {
    throw FileSystemException('Cannot set private directory modes', copy.path);
  }
  return copy;
}
