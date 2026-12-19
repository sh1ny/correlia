/// Design D6: the api and all processes make the embedded data root and its
/// `run/` directory mode 0700 before the cluster starts.
library;

import 'dart:io';

import 'package:correlia_server/src/access/embedded_socket.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// The permission bits of [path], as octal text.
String _mode(String path) =>
    (FileStat.statSync(path).mode & 0x1ff).toRadixString(8);

Future<void> _chmod(String mode, String path) async {
  final result = await Process.run('chmod', [mode, path]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
}

void main() {
  late Directory scratch;

  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('data-root-');
    addTearDown(() => scratch.delete(recursive: true));
  });

  test('a missing root and run directory are created mode 0700', () {
    final root = p.join(scratch.path, 'project', 'embedded');
    expect(
      secureDataRoot('embedded/pgdata', serverDir: p.dirname(root)),
      isNull,
    );
    expect(_mode(root), '700');
    expect(_mode(p.join(root, 'run')), '700');
    expect(Directory(p.join(root, 'pgdata')).existsSync(), isFalse);
  });

  test('an existing root and run directory lose group and other write '
      'and keep their other bits', () async {
    final root = p.join(scratch.path, 'embedded');
    final run = p.join(root, 'run');
    final pgdata = p.join(root, 'pgdata');
    for (final dir in [run, pgdata]) {
      Directory(dir).createSync(recursive: true);
    }
    await _chmod('775', root);
    await _chmod('777', run);
    await _chmod('777', pgdata);
    await _chmod('777', scratch.path);

    expect(secureDataRoot(pgdata), isNull);

    expect(_mode(root), '755');
    expect(_mode(run), '755');
    // Only the root and run/ change.
    expect(_mode(pgdata), '777');
    expect(_mode(scratch.path), '777');
  });

  test('a run entry that is not a directory is named and left alone', () {
    final root = p.join(scratch.path, 'embedded');
    Directory(root).createSync();
    final target = Directory(p.join(scratch.path, 'elsewhere'))..createSync();
    Link(p.join(root, 'run')).createSync(target.path);

    expect(
      secureDataRoot(p.join(root, 'pgdata')),
      '${p.join(root, 'run')} is not a directory',
    );
    expect(Link(p.join(root, 'run')).existsSync(), isTrue);
  });
}
