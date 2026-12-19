import 'dart:io';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_server/src/plugin/install/install_usage.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:test/test.dart';
import 'fixture.dart';

void main() {
  test(
    'validate all trees before unlinking, including a missing owner mode',
    () {
      final parent = privateRoot();
      final one = directory('${parent.path}/${stagingPrefix}1234567890123456');
      final other = directory(
        '${parent.path}/${stagingPrefix}6543210987654321',
      );
      final child = directory('${other.path}/child');
      final kept = file('${one.path}/keep');
      final src = file('${child.path}/src');
      final id = InstallFs.directory(
        child.path,
      ).use((d) => d.statAt('src')!.identity);
      chmod(child, 0);
      chmod(other, 0);
      openPluginDirectory(parent.path).use((dir) {
        expect(
          () => const InstallFs().cleanStaging(dir, {id: '--platform src'}),
          throwsA(isA<InstallUsage>()),
        );
        expect(kept.existsSync(), isTrue);
        expect(src.readAsStringSync(), 'fixture');
        expect(child.statSync().mode & 0x1c0, 0x1c0);
        const InstallFs().cleanStaging(dir, {});
        expect(parent.listSync(), isEmpty);
      });
    },
  );
  test('exposed tree refuses before restoring an inner mode', () {
    final root = privateRoot();
    final dir = directory('${root.path}/$stagingPrefix${'a' * 16}');
    final child = directory('${dir.path}/hidden');
    chmod(child, 0);
    chmod(dir, 0x1ff);
    expect(
      () => openPluginDirectory(
        root.path,
      ).use((fd) => const InstallFs().cleanStaging(fd, {})),
      throwsA(isA<FileSystemException>()),
    );
    expect(child.statSync().mode & 0xfff, 0);
    chmod(child, 0x1c0);
  });
}
