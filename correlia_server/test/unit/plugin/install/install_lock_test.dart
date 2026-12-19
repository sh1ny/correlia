import 'dart:io';

import 'package:test/test.dart';
import 'dart:async';
import 'dart:convert';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'install_fixture.dart';
import 'fixture.dart';

void main() {
  late InstallFixture f;
  setUp(() => f = InstallFixture());
  test('unsafe_parent_with_no_lock_file_yet', () {
    final path = f.path;
    chmod(f.parent, 0x1f8);
    expect(() => f.install(), refused(f.parent.path));
    expect(Directory(path).listSync(), isEmpty);
  });
  test('linked_lock_file', () {
    Link(f.lock.path).createSync(f.a.path);
    expect(() => f.install(), refused(f.lock.path));
    expect(f.a.readAsStringSync(), 'aaa');
  });
  test('lock_file_hard_linked_to_an_executable', () {
    f.publish();
    f.lock.deleteSync();
    command('ln', [f.exe().path, f.lock.path]);
    expect(() => f.install(), refused(f.lock.path));
    f.intact();
  });
  test('lock_file_writable_by_its_group', () {
    file(f.lock.path, 'data', 0x1b0);
    expect(() => f.install(), refused(f.lock.path));
    expect(mode(f.lock), 0x1b0);
    expect(f.lock.readAsStringSync(), 'data');
  });
  test('lock_file_created_under_a_restrictive_creation_mask', () {
    for (final mask in ['0177', '0777']) {
      final test = InstallFixture();
      final child = test.child(mask);
      expect(child.exitCode, 0, reason: '${child.stderr}');
      expect(mode(test.lock), 0x180);
      expect(mode(test.exe()), 0x1c0);
      expect(test.install(sources: {amd: test.a.path}), 'unchanged');
    }
  });
  test('lock_creation_interrupted', () {
    expect(f.child('0777', stop: 'lockPrepared').exitCode, 77);
    expect(f.root.listSync(), isEmpty);
    f.publish();
    expect(mode(f.lock), 0x180);
  });
  test('staging_directory_creation_interrupted', () {
    expect(f.child('0777', stop: 'stageCreated').exitCode, 77);
    expect(mode(f.stages.single), 0);
    f.publish();
    expect(f.stages, isEmpty);
  });
  test('lock_file_created_owner_only', () {
    final child = f.child('0000', inspect: 'lockPublished');
    expect(child.exitCode, 0, reason: '${child.stderr}');
    expect(child.stdout, contains('384 ${f.lock.path}'));
  });
  test('lock_file_created_under_a_default_acl', () {
    final uid = InstallFs.uid == 0 ? 1 : 0;
    final result = Process.runSync('python3', [
      '-c',
      r'''import os,struct,sys
entries=[(1,7,-1),(2,6,int(sys.argv[2])),(4,0,-1),(16,6,-1),(32,0,-1)]
os.setxattr(sys.argv[1],'system.posix_acl_default',struct.pack('<I',2)+b''.join(struct.pack('<HHi',*e) for e in entries))''',
      f.path,
      '$uid',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    var checked = false;
    f.install(
      observe: (op, path) {
        if (op == 'lockPublished') {
          checked = true;
          expect(mode(f.lock), 0x180);
          final acl = Process.runSync('python3', [
            '-c',
            r'''import os,struct,sys
data=os.getxattr(sys.argv[1],'system.posix_acl_access')
print(next(mode for tag,mode,uid in struct.iter_unpack('<HHi',data[4:]) if tag==16))''',
            f.lock.path,
          ]);
          expect(acl.stdout, '0\n', reason: '${acl.stderr}');
        }
      },
    );
    expect(checked, isTrue);
  });
  test('source_named_like_a_lock_creation_file', () {
    final src = file('${f.path}/._correlia-plugins.lockinit-abcdefghijklmnop');
    expect(f.install(sources: {amd: src.path}), 'installed');
    expect(src.readAsStringSync(), 'fixture');
  });
  for (final (testName, point) in [
    ('two_installs_at_once', 'locked'),
    ('lock_held_while_sources_are_read', 'hashed'),
  ]) {
    test(testName, () {
      var blocked = false;
      expect(
        f.install(
          observe: (op, path) {
            if (op == point) {
              expect(() => f.install(), refused(f.lock.path, 'held'));
              f.onlyLock();
              blocked = true;
            }
          },
        ),
        'installed',
      );
      expect(blocked, isTrue);
      f.intact();
    });
  }
  for (final name in [
    'two_first_installs_create_the_lock_at_once',
    'second_creator_finds_the_lock_held',
  ]) {
    test(name, () async {
      const guard = Duration(minutes: 2);
      Future<(Process, StreamIterator<String>, Future<String>)> start() async {
        final child = await Process.start(Platform.resolvedExecutable, [
          'test/unit/plugin/install/install_child.dart',
          f.path,
          f.a.path,
          '',
          'race',
        ]);
        final errors = child.stderr.transform(utf8.decoder).join();
        final out = StreamIterator(
          child.stdout.transform(utf8.decoder).transform(const LineSplitter()),
        );
        addTearDown(() async {
          await child.stdin.close();
          await child.exitCode.timeout(guard);
          await out.cancel();
        });
        return (child, out, errors);
      }

      final first = await start(), second = await start();
      for (final point in ['lockPrepared', 'lockPublished']) {
        for (final child in [first, second]) {
          if (point == 'lockPublished') child.$1.stdin.writeln('link');
          expect(await child.$2.moveNext().timeout(guard), isTrue);
          expect(child.$2.current, point);
        }
        if (point == 'lockPrepared') expect(f.root.listSync(), isEmpty);
      }
      f.onlyLock();
      expect(mode(f.lock), 0x180);
      expect(
        InstallFs.directory(f.path).use((root) => root.statAt(lockName)!.links),
        1,
      );
      first.$1.stdin.writeln('take');
      expect(await first.$2.moveNext().timeout(guard), isTrue);
      expect(first.$2.current, 'locked');
      second.$1.stdin.writeln('try');
      expect(await second.$1.exitCode.timeout(guard), 1);
      expect(await second.$3, contains('held'));
      f.onlyLock();
      first.$1.stdin.writeln('finish');
      expect(await first.$1.exitCode.timeout(guard), 0);
      expect(hash(f.exe()), hash(f.a));
    }, timeout: const Timeout(Duration(minutes: 8)));
  }
}
