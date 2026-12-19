import 'dart:io';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_server/src/plugin/install/install_lock.dart';
import 'package:correlia_server/src/plugin/install/install_usage.dart';
import 'package:correlia_server/src/plugin/install/preflight.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:test/test.dart';
import 'fixture.dart';

void main() {
  late Directory parent;
  late InstallFd root;
  late InstallLock lock;
  late File input, exe;
  setUp(() {
    parent = privateRoot();
    root = openPluginDirectory(directory('${parent.path}/plugins').path);
    addTearDown(root.close);
    lock = InstallLock.acquire(root, const InstallFs());
    addTearDown(lock.close);
    input = file('${parent.path}/source', 'data');
    var dir = Directory(root.path);
    for (final name in ['_installed', 'demo', '1.0.0', 'linux_amd64']) {
      dir = directory('${dir.path}/$name');
    }
    exe = file('${dir.path}/demo', 'data', 0x1ed);
  });
  InstallPlan plan() => InstallPlan.prepare(
    root,
    const InstallFs(),
    lock,
    'demo',
    '1.0.0',
    {'linux_amd64': input.path},
  );
  test('adoption reads but does not chmod or publish', () {
    final p = plan();
    addTearDown(p.close);
    expect(p.existing.keys, ['linux_amd64']);
    expect(p.outcome, InstallOutcome.installed);
    expect(exe.statSync().mode & 0xfff, 0x1ed);
    expect(File('${root.path}/$lockfileName').existsSync(), isFalse);
  });
  test(
    'wrong bytes, exposed destinations and unreadable files refuse unchanged',
    () {
      for (final mode in [0x40, 0x1f8]) {
        chmod(exe, mode);
        expect(plan, throwsA(isA<FileSystemException>()));
        expect(exe.statSync().mode & 0xfff, mode);
      }
      chmod(exe, 0x1c0);
      exe.writeAsStringSync('other');
      expect(plan, throwsA(isA<FileSystemException>()));
      expect(exe.readAsStringSync(), 'other');
    },
  );
  test('source alias wins before link-count or mode repair', () {
    input.deleteSync();
    command('ln', [exe.path, input.path]);
    expect(plan, throwsA(isA<InstallUsage>()));
    expect(exe.statSync().mode & 0xfff, 0x1ed);
  });
}
