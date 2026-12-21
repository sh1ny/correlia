import 'dart:io';

import 'package:correlia_tool/correlia_tool.dart';

void main() {
  final root = createPrivateTree();
  try {
    final other = createPrivateTree();
    final result = <String>[];
    try {
      for (final tree in [root, other]) {
        final name = tree.uri.pathSegments.reversed.elementAt(1);
        result.add((tree.statSync().mode & 0xfff).toRadixString(8));
        if (tree.parent.path != Platform.environment['HOME'] ||
            !RegExp(r'^\.correlia-test-[a-zA-Z0-9]{16}$').hasMatch(name) ||
            tree.statSync().mode & 0xfff != 0x1c0 ||
            root.path == other.path) {
          throw StateError('Not a unique owner-only directory: $tree');
        }
      }
    } finally {
      other.deleteSync(recursive: true);
    }
    final exposed = Directory('${root.path}/unsafe')..createSync();
    final nested = Directory('${exposed.path}/private')..createSync();
    if (Process.runSync('chmod', ['770', exposed.path]).exitCode != 0) {
      throw StateError('Could not set up unsafe ancestor');
    }
    try {
      createPrivateTree(base: nested);
      throw StateError('Accepted group-writable ancestor');
    } on FileSystemException catch (error) {
      if (error.path != exposed.path || nested.listSync().isNotEmpty) rethrow;
      result.add(Directory(error.path!).uri.pathSegments.reversed.elementAt(1));
    }
    late Directory failed;
    final marker = StateError('setup');
    try {
      createPrivateTree(
        base: root,
        setup: (dir) {
          failed = dir;
          File('${dir.path}/data').createSync();
          throw marker;
        },
      );
    } on StateError catch (error) {
      if (error != marker || failed.existsSync()) rethrow;
    }
    if (failed.existsSync()) throw StateError('leaked setup files');
    result.add(failed.existsSync().toString());
    stdout.writeln(result.join(' '));
  } finally {
    root.deleteSync(recursive: true);
  }
}
