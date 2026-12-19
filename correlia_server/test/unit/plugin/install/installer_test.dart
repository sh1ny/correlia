import 'dart:io';

import 'package:test/test.dart';

import 'install_fixture.dart';
import 'fixture.dart';

void main() {
  late InstallFixture f;
  setUp(() => f = InstallFixture());
  test('two_versions_and_a_format_2_file_side_by_side', () {
    final old = file('${f.path}/output-nats', 'flat');
    f.publish();
    f.install(version: '1.1.0');
    expect(old.readAsStringSync(), 'flat');
    expect(f.catalog.entries.map((e) => e.version), ['1.0.0', '1.1.0']);
    for (final v in ['1.0.0', '1.1.0']) {
      expect(
        File(
          '${f.path}/_installed/output-nats/$v/$amd/output-nats',
        ).readAsStringSync(),
        'aaa',
      );
    }
  });
  test('first_install', () {
    f.publish();
    f.intact();
    expect(f.catalog.entries.single.platforms, {
      amd: hash(f.a),
      arm: hash(f.b),
    });
    expect(mode(f.manifest), 0x180);
    expect(f.stages, isEmpty);
  });
  test('same_version_with_different_bytes_or_platforms', () {
    f.publish();
    final bytes = f.manifest.readAsBytesSync();
    for (final sources in [
      {amd: f.b.path, arm: f.b.path},
      {amd: f.a.path},
    ]) {
      expect(
        () => f.install(sources: sources),
        refused('output-nats', '1.0.0'),
      );
      f.intact();
      expect(f.manifest.readAsBytesSync(), bytes);
    }
    f.install(version: '2.0.0', sources: {amd: f.a.path});
    expect(() => f.install(version: '2.0.0'), refused('output-nats', '2.0.0'));
  });
  test('install_the_same_entry_again', () {
    f.publish();
    final stamp = f.manifest.lastModifiedSync();
    expect(f.install(), 'unchanged');
    f.intact();
    expect(f.manifest.lastModifiedSync(), stamp);
  });
  test('repair_a_damaged_install', () {
    f.publish();
    final bytes = f.manifest.readAsBytesSync();
    f.exe().deleteSync();
    chmod(f.exe(arm), 0x180);
    expect(f.install(), 'repaired');
    f.intact();
    expect(f.manifest.readAsBytesSync(), bytes);
  });
  for (final (testName, adopt) in [
    ('installed_executable_with_other_bytes', false),
    ('leftover_file_at_a_new_entry_s_path', true),
  ]) {
    test(testName, () {
      f.publish();
      if (adopt) f.manifest.deleteSync();
      final before = adopt ? null : f.manifest.readAsStringSync();
      f.exe().writeAsStringSync('wrong');
      expect(() => f.install(), refused(f.exe().path, 'remove'));
      expect(f.exe().readAsStringSync(), 'wrong');
      expect(
        f.manifest.existsSync() ? f.manifest.readAsStringSync() : null,
        before,
      );
    });
  }
  test('matching_leftover_file_at_a_new_entry_s_path', () {
    f.publish();
    f.manifest.deleteSync();
    chmod(f.exe(), 0x1ed);
    f.publish();
    f.intact();
    expect(f.catalog.entries.single.platforms[amd], hash(f.a));
  });
  test('installed_executable_hard_linked_outside_the_layout', () {
    f.publish();
    chmod(f.exe(), 0x180);
    final outside = File('${f.parent.path}/outside');
    command('ln', [f.exe().path, outside.path]);
    expect(() => f.install(), refused(f.exe().path));
    for (final file in [f.exe(), outside]) {
      expect(mode(file), 0x180);
      expect(hash(file), hash(f.a));
    }
  });
  test('installed_executable_without_owner_read', () {
    f.publish();
    chmod(f.exe(), 0x40);
    expect(() => f.install(), refused(f.exe().path, 'restore owner read'));
    expect(mode(f.exe()), 0x40);
    chmod(f.exe(), 0x180);
    expect(hash(f.exe()), hash(f.a));
  });
  test('group_writable_installed_executable', () async {
    f.publish();
    chmod(f.exe(), 0x1f8);
    final child = await Process.start('/bin/sh', [
      '-c',
      r'exec 3>>"$1"; echo ready; read line',
      'writer',
      f.exe().path,
    ]);
    try {
      await child.stdout.first.timeout(const Duration(minutes: 2));
      expect(() => f.install(), refused(f.exe().path, 'stop'));
      expect(mode(f.exe()), 0x1f8);
      expect(hash(f.exe()), hash(f.a));
    } finally {
      await child.stdin.close();
      await child.exitCode;
    }
  });
}
