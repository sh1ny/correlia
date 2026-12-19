import 'dart:io';

/// Creates a unique owner-only directory outside the checkout for plugin tests.
///
/// Tests never check or change checkout modes. Only live commands and evidence
/// runs may. Every plugin path subject to the parent check belongs in a private
/// tree under the user's home, or under a [base] inside such a tree. Set group
/// write only inside the test tree and change umasks only in child processes.
///
/// A failed [setup] removes the directory. Otherwise the caller owns cleanup.
Directory createPrivateTree({
  Directory? base,
  void Function(Directory)? setup,
}) {
  final parent = base ?? Directory(Platform.environment['HOME']!);
  _checkParents(parent);
  final created = Process.runSync('/usr/bin/mktemp', [
    '-d',
    '--',
    '${parent.path}/.correlia-test-XXXXXXXXXXXXXXXX',
  ]);
  if (created.exitCode != 0) {
    throw FileSystemException('Cannot create private tree', parent.path);
  }
  final root = Directory((created.stdout as String).trimRight());
  try {
    final mode = Process.runSync('/usr/bin/chmod', ['700', '--', root.path]);
    if (mode.exitCode != 0 || root.statSync().mode & 0xfff != 0x1c0) {
      throw FileSystemException('Cannot set private mode', root.path);
    }
    setup?.call(root);
    return root;
  } on Object {
    root.deleteSync(recursive: true);
    rethrow;
  }
}

void _checkParents(Directory parent) {
  if (!parent.isAbsolute) {
    throw FileSystemException('Expected an absolute base', parent.path);
  }
  final chain = <String>[];
  for (var dir = parent; ; dir = dir.parent) {
    chain.add(dir.path);
    if (dir.path == '/') break;
  }
  final uid = File('/proc/self/status')
      .readAsLinesSync()
      .firstWhere((line) => line.startsWith('Uid:'))
      .split('\t')[2];
  // GNU stat does not follow a final symlink. Walk each prefix before using
  // the next one, including search-only ancestors.
  for (final path in chain.reversed) {
    final info = Process.runSync('/usr/bin/stat', ['-c', '%u %f', '--', path]);
    if (info.exitCode != 0) {
      throw FileSystemException('Cannot stat parent', path);
    }
    final [owner, hexMode] = (info.stdout as String).trim().split(' ');
    final mode = int.parse(hexMode, radix: 16);
    if ((owner != '0' && owner != uid) || mode & 0xf012 != 0x4000) {
      throw FileSystemException('Unsafe parent', path);
    }
  }
}

/// Runs a development server with a private snapshot of the flat build.
///
/// A concurrent build can replace a file between verification and launch. The
/// server must pin and start only its own copy, even when the build is empty:
/// historical work could otherwise find a binary built after startup. An
/// explicit directory passes through unchanged and stays caller-owned.
Future<T> withDevelopmentPlugins<T>(
  Directory server,
  Map<String, String> environment,
  Future<T> Function(String) run,
) async {
  if (environment['CORRELIA_PLUGIN_DIR'] case final String explicit) {
    return run(explicit);
  }
  _checkParents(server);
  var parent = server;
  for (final name in ['.serverpod', 'run-plugins']) {
    parent = Directory('${parent.path}/$name');
    if (FileSystemEntity.typeSync(parent.path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      final created = Process.runSync('/usr/bin/mkdir', [
        '-m',
        '700',
        '--',
        parent.path,
      ]);
      if (created.exitCode != 0 && !parent.existsSync()) {
        throw FileSystemException('Cannot create private parent', parent.path);
      }
    }
    _checkParents(parent);
  }
  final copy = createPrivateTree(base: parent);
  try {
    final source = Directory('${server.parent.path}/build/plugins');
    if (source.existsSync()) {
      await for (final entity in source.list(followLinks: false)) {
        if (entity is! File || entity.uri.pathSegments.last.startsWith('.')) {
          continue;
        }
        final dest = File('${copy.path}/${entity.uri.pathSegments.last}');
        await entity.openRead().pipe(dest.openWrite());
        if ((await Process.run('/usr/bin/chmod', [
              '700',
              '--',
              dest.path,
            ])).exitCode !=
            0) {
          throw FileSystemException('Cannot set executable mode', dest.path);
        }
      }
    }
    return await run(copy.path);
  } finally {
    copy.deleteSync(recursive: true);
  }
}
