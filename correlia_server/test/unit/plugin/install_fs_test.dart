import 'dart:io';

import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late InstallFd parent;
  setUp(() {
    root = Directory.systemTemp.createTempSync('install-fs-');
    addTearDown(() => root.deleteSync(recursive: true));
    parent = InstallFs.directory(root.path);
    addTearDown(parent.close);
  });

  test('openat refuses symlinks and never overwrites an existing file', () {
    final file = File('${root.path}/f')..writeAsStringSync('original');
    Link('${root.path}/link').createSync('f');
    expect(() => parent.open('link'), throwsA(isA<FileSystemException>()));
    expect(() => parent.create('f'), throwsA(isA<FileSystemException>()));
    expect(file.readAsStringSync(), 'original');
  });

  test('mkdirat and fchmodat restore owner access before opening', () {
    parent.mkdir('d');
    final dir = Directory('${root.path}/d');
    expect(dir.existsSync(), isTrue);
    parent.chmodAt('d', 0);
    expect(dir.statSync().mode & 0x1ff, 0);
    parent.chmodAt('d', 0x1c0);
    final opened = parent.directory('d');
    addTearDown(opened.close);
    expect(opened.stat().mode, 0x1c0);
  });

  test('fchmod applies to the opened file, not its replacement', () {
    final fd = parent.create('file');
    addTearDown(fd.close);
    final saved = File('${root.path}/file').renameSync('${root.path}/saved');
    parent.create('file').close();
    fd.chmod(0x1c0);
    expect(saved.statSync().mode & 0x1ff, 0x1c0);
    expect(parent.statAt('file')!.mode & 0x40, 0);
  });

  test(
    'unlinkat removes a link, not its target, and removes empty directories',
    () {
      parent.mkdir('d');
      Link('${root.path}/link').createSync('d');
      parent.unlink('link');
      expect(parent.statAt('link'), isNull);
      expect(parent.statAt('d')!.isDirectory, isTrue);
      parent.unlink('d', directory: true);
      expect(parent.statAt('d'), isNull);
    },
  );

  test('renameat2 publishes once, preserving both files on conflict', () {
    File('${root.path}/first').writeAsStringSync('old');
    File('${root.path}/next').writeAsStringSync('new');
    parent.rename('first', parent, 'dest');
    expect(
      () => parent.rename('next', parent, 'dest'),
      throwsA(isA<FileSystemException>()),
    );
    expect(File('${root.path}/dest').readAsStringSync(), 'old');
    expect(File('${root.path}/next').readAsStringSync(), 'new');
    parent.rename('next', parent, 'dest', replace: true);
    expect(File('${root.path}/dest').readAsStringSync(), 'new');
  });

  test('linkat publishes the anonymous descriptor only if absent', () {
    final fd = parent.anonymous();
    addTearDown(fd.close);
    expect(fd.stat().links, 0);
    expect(parent.link(fd, 'lock'), isTrue);
    final other = parent.anonymous();
    addTearDown(other.close);
    expect(parent.link(other, 'lock'), isFalse);
    expect(parent.statAt('lock')!.identity, fd.stat().identity);
    expect(other.stat().links, 0);
  });

  test('statx reports mount boundaries, link counts and no-follow type', () {
    final proc = InstallFs.directory('/proc');
    addTearDown(proc.close);
    expect(parent.stat().mount, isNot(proc.stat().mount));
    parent.create('file').close();
    Link('${root.path}/link').createSync('file');
    final file = parent.statAt('file')!;
    expect(file.mount, parent.stat().mount);
    expect(file.links, 1);
    expect(file.uid, InstallFs.uid);
    expect(file.isFile, isTrue);
    expect(parent.statAt('link')!.isLink, isTrue);
  });

  test('flock excludes another open until the holder closes', () {
    final owner = parent.create('lock');
    addTearDown(owner.close);
    owner.lock();
    final other = parent.open('lock');
    addTearDown(other.close);
    expect(other.lock, throwsA(isA<FileSystemException>()));
    owner.close();
    other.lock();
    expect(
      () => parent.open('lock').use((fd) => fd.lock()),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('fsync fails on search-only directories', () {
    final search = InstallFs.directory(root.path, search: true);
    addTearDown(search.close);
    expect(search.sync, throwsA(isA<FileSystemException>()));
    parent.sync();
  });

  test('lseek rewinds the same descriptor after writing', () {
    final fd = parent.create('file');
    addTearDown(fd.close);
    fd.write([3, 5, 7]);
    fd.sync();
    expect(fd.read(10), isEmpty);
    fd.rewind();
    expect(fd.read(10), [3, 5, 7]);
  });

  for (final operation in ['renameat2', 'O_TMPFILE']) {
    for (final errno in [22, 95, 38]) {
      test('$operation errno $errno identifies the unsupported operation', () {
        final error = InstallFs.failure(operation, 'plugin-dir', errno);
        expect(error.message, contains('unsupported'));
        expect(error.message, contains(operation));
        expect(error.path, 'plugin-dir');
      });
    }
  }
}
