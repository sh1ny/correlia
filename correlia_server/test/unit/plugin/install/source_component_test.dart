import 'dart:io';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_server/src/plugin/install/install_lock.dart';
import 'package:correlia_server/src/plugin/install/install_source.dart';
import 'package:correlia_server/src/plugin/install/install_usage.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'fixture.dart';

void main() {
  const fs = InstallFs();
  late Directory parent;
  late InstallFd root;
  late InstallLock lock;
  late File input;
  setUp(() {
    parent = privateRoot();
    root = openPluginDirectory(directory('${parent.path}/plugins').path);
    addTearDown(root.close);
    lock = InstallLock.acquire(root, fs);
    addTearDown(lock.close);
    input = file('${parent.path}/input');
  });
  InstallSource open(String path) =>
      InstallSource.open(fs, root, lock, 'linux_amd64', path);
  test('source descriptor pins original bytes through a rename', () {
    final source = open(input.path);
    addTearDown(source.file.close);
    final hash = sha256.convert(input.readAsBytesSync()).toString();
    file('${parent.path}/new', 'new').renameSync(input.path);
    expect(source.digest(), hash);
  });
  test('source resolver visits every link parent and stops at 40', () {
    var target = 'input';
    for (var i = 1; i <= 41; i++) {
      final link = Link('${parent.path}/s$i')..createSync(target);
      target = 's$i';
      if (i == 40) {
        final src = open(link.path);
        addTearDown(src.file.close);
        expect(
          src.digest(),
          sha256.convert(input.readAsBytesSync()).toString(),
        );
      }
      if (i == 41) {
        expect(
          () => open(link.path),
          throwsA(
            isA<InstallUsage>().having(
              (e) => e.toString(),
              'usage',
              contains('too many symbolic links'),
            ),
          ),
        );
      }
    }
    final dir = directory('${parent.path}/exposed');
    Link('${dir.path}/jump').createSync(input.path);
    chmod(dir, 0x1f8);
    expect(() => open('${dir.path}/jump'), throwsA(isA<InstallUsage>()));
  });
  test('rejects managed paths, nonfiles and lock identities', () {
    final manifest = file('${root.path}/$lockfileName');
    final link = '${parent.path}/hard';
    command('ln', [manifest.path, link]);
    for (final path in [
      link,
      manifest.path,
      '${root.path}/$installLockName',
      parent.path,
      for (final name in [
        '_installed',
        '._correlia-plugins.install-0123456789abcdef',
      ])
        file('${directory('${root.path}/$name').path}/in').path,
    ]) {
      expect(() => open(path), throwsA(isA<InstallUsage>()), reason: path);
    }
  });
}
