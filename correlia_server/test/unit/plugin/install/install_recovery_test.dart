import 'dart:io';

import 'package:test/test.dart';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'install_fixture.dart';
import 'fixture.dart';

void main() {
  late InstallFixture f;
  setUp(() => f = InstallFixture());
  test('destination_owned_by_another_user', () {
    f.publish();
    final bytes = f.manifest.readAsBytesSync();
    final bad = f.exe(arm).parent.path;
    expect(
      () =>
          f.install(fs: InstallFs(owner: (p, uid) => p == bad ? uid + 1 : uid)),
      refused(bad),
    );
    f.intact();
    expect(f.manifest.readAsBytesSync(), bytes);
  });
  test('second_platform_s_destination_unsafe', () {
    f.publish();
    final bytes = f.manifest.readAsBytesSync();
    for (final p in [amd, arm]) {
      f.exe(p).deleteSync();
    }
    chmod(f.exe(arm).parent, 0x1f8);
    expect(() => f.install(), refused(f.exe(arm).parent.path));
    expect(f.exe().existsSync(), isFalse);
    expect(f.manifest.readAsBytesSync(), bytes);
  });
  test('symbolic_link_in_the_destination', () {
    final layout = directory('${f.path}/_installed');
    final outside = directory('${f.parent.path}/outside');
    final link = Link('${layout.path}/output-nats')..createSync(outside.path);
    expect(() => f.install(), refused(link.path));
    expect(outside.listSync(), isEmpty);
  });
  for (final (id, point) in [
    ('install_interrupted_before_the_lockfile_is_replaced', 'beforeLockRename'),
    ('install_interrupted_with_a_new_lockfile_staged', 'lockfileSynced'),
    ('interrupted_while_publishing_an_executable', 'published'),
  ]) {
    test(id, () {
      f.install(name: 'old');
      final old = f.manifest.readAsBytesSync();
      expect(f.child('0022', stop: point).exitCode, 77);
      expect(f.stages, isNotEmpty);
      expect(f.manifest.readAsBytesSync(), old);
      final inode = InstallFs.directory(f.exe().parent.path).use((d) {
        final stat = d.statAt('output-nats')!;
        expect(stat.links, 1);
        return stat.identity;
      });
      final name = point == 'lockfileSynced' ? 'different' : 'output-nats';
      expect(f.install(name: name, sources: {amd: f.a.path}), 'installed');
      expect(f.stages, isEmpty);
      expect(
        f.catalog.entries.map((e) => e.name),
        unorderedEquals(['old', name]),
      );
      expect(
        InstallFs.directory(
          f.exe().parent.path,
        ).use((d) => d.statAt('output-nats')!.identity),
        inode,
      );
    });
  }
  test('plugin_directory_sync_fails_after_the_lockfile_rename', () {
    var renamed = false;
    expect(
      () => f.install(
        observe: (op, path) {
          if (op == 'lockRenamed') renamed = true;
          if (op == 'fsync' && renamed && path == f.path) {
            throw FileSystemException('fsync', path);
          }
        },
      ),
      refused(f.path, 'fsync'),
    );
    expect(f.catalog.entries.single.name, 'output-nats');
    f.intact();
    expect(f.install(), 'unchanged');
  });
  test('mode_repair_fails_part_way', () {
    f.publish();
    for (final p in [amd, arm]) {
      chmod(f.exe(p), 0x180);
    }
    expect(
      () => f.install(
        observe: (op, path) {
          if (op == 'fchmod' && path == f.exe(arm).path) {
            throw FileSystemException(op, path);
          }
        },
      ),
      refused(f.exe(arm).path, 'fchmod'),
    );
    expect(mode(f.exe()), 0x1c0);
    expect(mode(f.exe(arm)), 0x180);
    expect(f.install(), 'repaired');
    f.intact();
  });
  test('exposed_leftover_staging_directory', () {
    final stage = f.leftover();
    final inside = directory('${stage.path}/inside');
    chmod(inside, 0);
    chmod(stage, 0x1ff);
    expect(() => f.install(), refused(stage.path));
    expect(mode(inside), 0);
    chmod(inside, 0x1c0);
  });
  test('unsafe_layout_with_a_leftover_staging_directory', () {
    f.publish();
    final stage = f.leftover();
    chmod(Directory(f.version), 0x1f8);
    expect(() => f.install(), refused(f.version));
    expect(stage.existsSync(), isTrue);
  });
  test('owner_bits_restored_before_a_refusal', () {
    final stage = f.leftover();
    final inner = directory('${stage.path}/hidden');
    final src = file('${inner.path}/file');
    final outside = '${f.parent.path}/source';
    command('ln', [src.path, outside]);
    chmod(inner, 0);
    expect(() => f.install(sources: {amd: outside}), usage(outside));
    expect(mode(inner), 0x1c0);
    expect(src.readAsStringSync(), 'fixture');
    expect(f.manifest.existsSync(), isFalse);
  });
  test('staging_root_left_without_owner_permissions', () {
    final stage = f.leftover();
    file('${stage.path}/old');
    chmod(stage, 0);
    f.publish();
    expect(stage.existsSync(), isFalse);
  });
  test('link_to_an_outside_directory_in_a_leftover_staging_tree', () {
    final stage = f.leftover();
    final target = directory('${f.parent.path}/outside');
    final data = file('${target.path}/value');
    Link('${stage.path}/alias').createSync(target.path);
    f.publish();
    expect(stage.existsSync(), isFalse);
    expect(data.readAsStringSync(), 'fixture');
    expect(mode(target), 0x1c0);
  });
}
