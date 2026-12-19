import 'dart:io';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:test/test.dart';
import 'fixture.dart';
import 'install_fixture.dart';

void main() {
  test(
    'canonical publication closes and syncs before replacing the old generation',
    () {
      final f = InstallFixture();
      f.publish();
      final bytes = f.manifest.readAsBytesSync();
      var verified = false;
      expect(
        f.install(
          name: 'second',
          observe: (op, path) {
            if (op == 'lockfileSynced') {
              expect(f.manifest.readAsBytesSync(), bytes);
              expect(mode(File(path)), 0x180);
              expect(File(path).readAsStringSync(), contains('second'));
              verified = true;
            }
          },
        ),
        'installed',
      );
      expect(verified, isTrue);
      expect(f.catalog.entries.map((e) => e.name), ['output-nats', 'second']);
      expect(f.manifest.readAsBytesSync(), f.catalog.bytes());
    },
  );
  test('no lockfile write on unchanged or repaired outcomes', () {
    final f = InstallFixture();
    f.publish();
    void watch(String op, String path) {
      if (op == 'beforeLockRename') fail('unexpected replacement');
    }

    expect(f.install(observe: watch), 'unchanged');
    chmod(f.exe(), 0x180);
    expect(f.install(observe: watch), 'repaired');
  });
  test('refused lockfile rename preserves earlier generation', () {
    final f = InstallFixture();
    f.publish();
    final before = f.manifest.readAsBytesSync();
    expect(
      () => f.install(
        name: 'second',
        observe: (op, path) {
          if (op == 'beforeLockRename') {
            throw InstallFs.failure('renameat2', path, 5);
          }
        },
      ),
      refused(f.manifest.path, 'renameat2'),
    );
    expect(f.manifest.readAsBytesSync(), before);
    expect(f.install(name: 'second'), 'installed');
  });
}
