import 'dart:io';

import 'package:correlia_server/src/plugin/install/entry_check.dart';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import 'fixture.dart';

void main() {
  late Directory root, parent;
  late File binary;
  late String digest;
  const platform = 'linux_amd64';
  setUp(() {
    parent = privateRoot();
    root = directory('${parent.path}/plugins');
    var dir = root;
    for (final name in ['_installed', 'demo', '1.0.0', platform]) {
      dir = directory('${dir.path}/$name');
    }
    binary = file('${dir.path}/demo', 'x' * 150000);
    digest = sha256.convert(binary.readAsBytesSync()).toString();
  });
  Future<EntryResult> check({Future<void> Function()? onRead}) =>
      checkPluginEntry(
        root.path,
        'demo',
        '1.0.0',
        platform,
        digest,
        onRead: onRead,
      );
  test(
    'streams the checked descriptor through EOF, never a later occupant',
    () async {
      var reads = 0;
      expect(
        await check(
          onRead: () async {
            if (++reads == 1) {
              file('${root.path}/next').renameSync(binary.path);
            }
          },
        ),
        EntryResult.ok,
      );
      expect(reads, greaterThan(1));
      expect(await check(), EntryResult.mismatch);
      binary.deleteSync();
      expect(await check(), EntryResult.missing);
    },
  );
  test(
    'rejects permissions at each level, sticky parent, links and oversized executable',
    () async {
      for (
        var dir = binary.parent;
        dir.path.startsWith(parent.path);
        dir = dir.parent
      ) {
        chmod(dir, dir.path == parent.path ? 0x3ff : 0x1f8);
        expect(await check(), EntryResult.unsafe, reason: dir.path);
        chmod(dir, 0x1c0);
      }
      for (final mode in [0x180, 0x1c2, 0x1d0]) {
        chmod(binary, mode);
        expect(await check(), EntryResult.unsafe);
      }
      chmod(binary, 0x1c0);
      command('truncate', ['-s', '${256 * 1024 * 1024 + 1}', binary.path]);
      expect(
        await check(onRead: () async => fail('read past size guard')),
        EntryResult.unsafe,
      );
      final other = binary.renameSync('${root.path}/other');
      Link(binary.path).createSync(other.path);
      expect(await check(), EntryResult.unsafe);
    },
  );
  test('foreign directory owner and different mount id are both unsafe', () {
    final stat = InstallFs.directory(root.path).use((fd) => fd.stat());
    expect(
      () => validateLayoutDirectory(
        stat,
        root.path,
        uid: stat.uid + 1,
        mount: stat.mount,
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(
      () => validateLayoutDirectory(
        stat,
        root.path,
        uid: stat.uid,
        mount: stat.mount + 1,
      ),
      throwsA(isA<FileSystemException>()),
    );
  });
}
