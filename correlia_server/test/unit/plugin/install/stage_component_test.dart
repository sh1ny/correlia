import 'dart:io';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_server/src/plugin/install/install_lock.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_server/src/plugin/install/preflight.dart';
import 'package:correlia_server/src/plugin/install/staging.dart';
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
    input = file('${parent.path}/source', '#!/bin/sh\nexit 0\n');
    exe = File('${root.path}/_installed/demo/1.0.0/linux_amd64/demo');
  });
  InstallStaging prepare(InstallFs fs) {
    final plan = InstallPlan.prepare(root, fs, lock, 'demo', '1.0.0', {
      'linux_amd64': input.path,
    });
    addTearDown(plan.close);
    final stage = InstallStaging.create(plan);
    addTearDown(stage.close);
    return stage;
  }

  test('staged bytes rechecked before any publication', () {
    final stage = prepare(const InstallFs());
    input.writeAsStringSync('#!/bin/sh\nexit 1\n');
    expect(stage.stage, throwsA(isA<FileSystemException>()));
    expect(exe.existsSync(), isFalse);
  });
  test('first visible inode executes immediately', () async {
    // The test runner forks other suites' subprocesses concurrently. Such a
    // fork can inherit our writable staging fd until exec, even with CLOEXEC.
    // Run the writer and its immediate exec probe alone, as in the actual CLI.
    final other = directory('${parent.path}/standalone');
    final result = await Process.run(Platform.resolvedExecutable, [
      'test/unit/plugin/install/publish_probe.dart',
      other.path,
      input.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, 'published: 0\n');
  });
  test('new and repaired executable modes sync', () {
    final syncs = <String>[];
    final fs = InstallFs(
      observe: (op, path) {
        if (op == 'synced') syncs.add(path);
      },
    );
    prepare(fs)
      ..stage()
      ..publish();
    expect(syncs, contains(exe.path));
    chmod(exe, 0x180);
    syncs.clear();
    prepare(fs)
      ..stage()
      ..publish();
    expect(syncs, contains(exe.path));
    expect(exe.statSync().mode & 0xfff, 0x1c0);
  });
  test('publication refuses an occupant that appeared after preflight', () {
    final stage = prepare(const InstallFs())..stage();
    exe.parent.createSync(recursive: true);
    file(exe.path, 'winner');
    expect(stage.publish, throwsA(isA<FileSystemException>()));
    expect(exe.readAsStringSync(), 'winner');
  });
  test('unsupported rename never retries with replacement', () {
    final stage = prepare(
      InstallFs(
        observe: (op, path) {
          if (op == 'publish') throw InstallFs.failure('renameat2', path, 38);
        },
      ),
    )..stage();
    expect(
      stage.publish,
      throwsA(
        isA<FileSystemException>().having(
          (e) => e.message,
          'diagnostic',
          contains('renameat2 unsupported'),
        ),
      ),
    );
    expect(exe.existsSync(), isFalse);
  });
}
