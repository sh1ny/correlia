import 'dart:io';

import 'package:test/test.dart';

import 'install_fixture.dart';
import 'fixture.dart';

void main() {
  late InstallFixture f;
  setUp(() => f = InstallFixture());
  final events = <(String, String)>[];
  void log(String op, String path) => events.add((op, path));
  setUp(events.clear);
  void durable({bool published = true}) {
    final barrier = published
        ? events.indexWhere((e) => e.$1 == 'beforeLockRename')
        : events.length;
    expect(barrier, greaterThan(0));
    for (final path in [
      f.path,
      '${f.path}/_installed',
      '${f.path}/_installed/output-nats',
      f.version,
      f.exe().parent.path,
      f.exe().path,
    ]) {
      expect(events.take(barrier), contains(('synced', path)));
    }
    if (published) expect(events.skip(barrier), contains(('synced', f.path)));
  }

  test('first_install_syncs_before_publishing', () {
    expect(f.install(observe: log), 'installed');
    durable();
    expect(
      events.takeWhile((e) => e.$1 != 'beforeLockRename'),
      containsAll([
        ('synced', f.exe(arm).path),
        ('synced', f.exe(arm).parent.path),
      ]),
    );
  });
  test('staged_executable_synced_before_it_is_visible', () {
    var checked = false;
    f.install(
      observe: (op, path) {
        log(op, path);
        if (op == 'publish' && !checked) {
          expect(f.exe().existsSync(), isFalse);
          final stage = f.stages.single;
          for (final entry in [
            stage,
            ...(stage as Directory).listSync(recursive: true),
          ]) {
            expect(mode(entry), 0x1c0);
            expect(events, contains(('synced', entry.path)));
          }
          checked = true;
        }
      },
    );
    expect(checked, isTrue);
  });
  test('mode_only_repair_is_durable', () {
    f.publish();
    chmod(f.exe(), 0x180);
    expect(f.install(observe: log), 'repaired');
    expect(
      events,
      containsAllInOrder([('fchmod', f.exe().path), ('synced', f.exe().path)]),
    );
  });
  test('interrupted_between_a_mode_change_and_its_sync', () {
    f.install(sources: {amd: f.a.path});
    chmod(f.exe(), 0x180);
    expect(f.child('0022', stop: 'modeChanged').exitCode, 77);
    expect(mode(f.exe()), 0x1c0);
    expect(f.install(sources: {amd: f.a.path}, observe: log), 'unchanged');
    durable(published: false);
  });
  for (final (id, point) in [
    ('interrupted_before_the_directory_sync', 'published'),
    ('interrupted_after_the_lockfile_rename', 'lockRenamed'),
  ]) {
    test(id, () {
      expect(f.child('0022', stop: point).exitCode, 77);
      final published = point == 'published';
      expect(
        f.install(sources: {amd: f.a.path}, observe: log),
        published ? 'installed' : 'unchanged',
      );
      durable(published: published);
    });
  }
}
