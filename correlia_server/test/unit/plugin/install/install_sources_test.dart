import 'dart:io';

import 'package:test/test.dart';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'install_fixture.dart';
import 'fixture.dart';

void main() {
  late InstallFixture f;
  setUp(() => f = InstallFixture());
  test('source_link_in_a_directory_others_can_write', () {
    final dir = directory('${f.parent.path}/shared');
    final link = Link('${dir.path}/link')..createSync(f.a.path);
    chmod(dir, 0x1f8);
    expect(
      () => f.install(
        sources: {amd: link.path},
        observe: (op, _) {
          if (op == 'openSource') fail('opened target');
        },
      ),
      usage(dir.path),
    );
    f.onlyLock();
  });
  test('source_path_with_a_link_cycle', () {
    final a = Link('${f.parent.path}/one')..createSync('two');
    Link('${f.parent.path}/two').createSync('one');
    expect(
      () => f.install(sources: {amd: a.path}),
      usage(a.path, 'too many symbolic links'),
    );
    f.publish();
  });
  for (final (id, n) in [
    ('source_through_forty_links', 40),
    ('source_through_forty_one_links', 41),
  ]) {
    test(id, () {
      var target = f.a.path;
      for (var i = 0; i < n; i++) {
        final link = Link('${f.parent.path}/link$i')..createSync(target);
        target = link.path;
      }
      if (n == 40) {
        expect(f.install(sources: {amd: target}), 'installed');
        expect(hash(f.exe()), hash(f.a));
      } else {
        expect(
          () => f.install(sources: {amd: target}),
          usage(target, 'too many symbolic links'),
        );
        f.onlyLock();
        f.publish();
      }
    });
  }
  for (final id in [
    'unsafe_source_on_a_first_install',
    'source_in_a_directory_others_can_write',
  ]) {
    test(id, () {
      final dir = directory('${f.parent.path}/shared');
      final src = file('${dir.path}/src');
      chmod(dir, 0x1f8);
      expect(
        () => f.install(
          sources: {amd: src.path},
          observe: (op, _) {
            if (op == 'openSource') fail('unsafe source opened');
          },
        ),
        usage(src.path, dir.path),
      );
      f.onlyLock();
    });
  }
  test('source_inside_a_staging_directory', () {
    final stage = f.leftover();
    final src = file('${stage.path}/input');
    final alias = Link('${f.parent.path}/link')..createSync(src.path);
    for (final path in [src.path, alias.path]) {
      expect(() => f.install(sources: {amd: path}), usage(path));
      expect(src.readAsStringSync(), 'fixture');
    }
  });
  test('source_hard_linked_to_the_lock_file', () {
    file(f.lock.path, 'bytes', 0x180);
    final src = '${f.parent.path}/hard';
    command('ln', [f.lock.path, src]);
    expect(
      () => f.install(
        sources: {amd: src},
        observe: (op, _) {
          if (op == 'openSource') fail('opened lock as source');
        },
      ),
      refused(f.lock.path),
    );
    for (final file in [f.lock, File(src)]) {
      expect(file.readAsStringSync(), 'bytes');
      expect(mode(file), 0x180);
    }
  });
  test('source_with_the_lock_file_s_identity', () {
    final fs = InstallFs(
      identity: (path, actual) => path == f.a.path
          ? InstallFs.directory(f.path).use((d) => d.statAt(lockName)!.identity)
          : actual,
      observe: (op, _) {
        if (op == 'openSource') fail('opened lock alias');
      },
    );
    expect(() => f.install(fs: fs), usage(f.a.path));
    f.onlyLock();
  });
}
