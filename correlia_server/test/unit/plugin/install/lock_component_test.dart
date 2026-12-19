import 'dart:ffi';
import 'package:correlia_server/src/os/linux_libc.dart';
import 'dart:io';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_server/src/plugin/install/install_lock.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:test/test.dart';
import 'fixture.dart';

void main() {
  test('release does not wait for a forked process to exec', () {
    // dup holds the same open file description as a child between fork and exec.
    final dup = libc.lookupFunction<Int Function(Int), int Function(int)>(
      'dup',
    );
    final close = libc.lookupFunction<Int Function(Int), int Function(int)>(
      'close',
    );
    final root = privateRoot();
    openPluginDirectory(root.path).use((dir) {
      final fs = InstallFs(
        observe: (op, path) {
          if (op == 'lockPrepared') {
            final inherited = dup(int.parse(path.split('/').last));
            expect(inherited, isNonNegative);
            addTearDown(() => close(inherited));
          }
        },
      );
      InstallLock.acquire(dir, fs).close();
      final next = InstallLock.acquire(dir, const InstallFs());
      expect(next.identity, dir.statAt(installLockName)!.identity);
      next.close();
    });
  });
  test('walk refuses a writable parent before creating a lock', () {
    final parent = privateRoot();
    final child = directory('${parent.path}/private');
    chmod(parent, 0x1f8);
    expect(
      () => openPluginDirectory(child.path),
      throwsA(
        isA<FileSystemException>().having((e) => e.path, 'path', parent.path),
      ),
    );
    expect(child.listSync(), isEmpty);
  });
  test('anonymous lock published once, nonblocking and not truncated', () {
    final root = privateRoot();
    var named = false;
    openPluginDirectory(root.path).use((dir) {
      final fs = InstallFs(
        observe: (op, path) {
          if (op == 'lockPrepared') {
            expect(root.listSync(), isEmpty);
          }
          if (op == 'lockPublished') {
            named = true;
            expect(File(path).statSync().mode & 0xfff, 0x180);
          }
        },
      );
      final lock = InstallLock.acquire(dir, fs);
      expect(named, isTrue);
      try {
        expect(
          () => InstallLock.acquire(dir, const InstallFs()),
          throwsA(
            isA<FileSystemException>().having(
              (e) => e.message,
              'lock',
              contains('held'),
            ),
          ),
        );
      } finally {
        lock.close();
      }
      final path = File('${root.path}/.correlia-plugins.lock')
        ..writeAsStringSync('keep');
      chmod(path, 0x100);
      InstallLock.acquire(dir, const InstallFs()).close();
      expect(path.readAsStringSync(), 'keep');
      expect(path.statSync().mode & 0xfff, 0x100);
    });
  });
  test('unsupported anonymous creation has no named fallback', () {
    final root = privateRoot();
    final fs = InstallFs(
      observe: (op, path) {
        if (op == 'O_TMPFILE') throw InstallFs.failure(op, path, 95);
      },
    );
    expect(
      () => openPluginDirectory(
        root.path,
      ).use((dir) => InstallLock.acquire(dir, fs)),
      throwsA(
        isA<FileSystemException>().having(
          (e) => e.message,
          'error',
          contains('O_TMPFILE unsupported'),
        ),
      ),
    );
    expect(root.listSync(), isEmpty);
  });
  test('symlink refused without opening the lock', () {
    final root = privateRoot();
    Link(
      '${root.path}/.correlia-plugins.lock',
    ).createSync(file('${root.path}/target').path);
    final fs = InstallFs(
      observe: (op, _) {
        if (op == 'openLock') fail('opened link');
      },
    );
    expect(
      () => openPluginDirectory(
        root.path,
      ).use((dir) => InstallLock.acquire(dir, fs)),
      throwsA(isA<FileSystemException>()),
    );
  });
}
