import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_server/src/plugin/install/install_usage.dart';
import 'package:correlia_server/src/plugin/install/lockfile.dart';
import 'package:test/test.dart';

import 'fixture.dart';
import 'install_fixture.dart' show InstallFixture, amd, arm, hash;

final a = 'a' * 64, b = 'b' * 64;
String entry({
  String name = 'output-nats',
  String version = '1.0.0',
  String? platforms,
}) =>
    '{"name":"$name","platforms":${platforms ?? '{"linux_amd64":{"sha256":"$a"},"linux_arm64":{"sha256":"$b"}}'},"protocol":"correlia.plugin.v1","version":"$version"}';
String canonical(String entries) => '{"format":1,"plugins":[$entries]}\n';

void main() {
  test('pre_release_version', () {
    final f = InstallFixture();
    expect(f.install(version: '1.1.0-rc.1'), 'installed');
    expect(f.catalog.entries.single.version, '1.1.0-rc.1');
  });
  test('version_outside_the_grammar', () {
    final f = InstallFixture();
    for (final ver in [
      'v1.0',
      '01.0.0',
      '1.0.0-01',
      '1.0.0-..',
      '1.0.0+build',
    ]) {
      expect(
        () => f.install(version: ver),
        throwsA(
          isA<InstallUsage>().having(
            (e) => e.toString(),
            'usage',
            contains('--version'),
          ),
        ),
      );
      expect(f.root.listSync(), isEmpty);
    }
  });
  test('install_writes_canonical_bytes', () {
    final f = InstallFixture();
    f.install(sources: {arm: f.b.path, amd: f.a.path});
    expect(
      f.manifest.readAsStringSync(),
      canonical(entry()).replaceFirst(a, hash(f.a)).replaceFirst(b, hash(f.b)),
    );
  });
  late Directory root;
  late String path;
  setUp(() {
    root = privateRoot();
    path = '${root.path}/_correlia-plugins.lock.json';
  });
  final valid = canonical(entry());
  final refusal = isA<FileSystemException>().having(
    (e) => e.path,
    'path',
    endsWith('/_correlia-plugins.lock.json'),
  );
  test('malformed_lockfile', () {
    final many = List.generate(
      257,
      (i) => entry(name: 'p$i', platforms: '{"linux_arm64":{"sha256":"$a"}}'),
    );
    for (final (text, field) in [
      (canonical('${entry()},${entry()}'), 'plugins[1]'),
      (
        valid.replaceFirst('"protocol"', '"unexpected":"PRIVATE","protocol"'),
        'plugins[0]',
      ),
      (valid.replaceFirst(a, 'PRIVATE'), 'platforms.linux_amd64.sha256'),
      (valid.replaceFirst(b, 'B' * 64), 'platforms.linux_arm64.sha256'),
      (valid.replaceFirst('linux_amd64', 'PRIVATE'), 'platforms'),
      (canonical(entry(platforms: '{}')), 'platforms'),
      (valid.replaceFirst('correlia.plugin.v1', 'PRIVATE'), 'protocol'),
      (valid.replaceFirst('"format":1', '"format":true'), 'format'),
      (canonical(many.join(',')), 'plugins'),
    ]) {
      file(path, text);
      expect(
        () => readPluginLockfile(root.path),
        throwsA(
          refusal.having(
            (e) => e.message,
            'error',
            allOf(contains(field), isNot(contains('PRIVATE'))),
          ),
        ),
      );
    }
  });
  test('non_canonical_file', () {
    for (final text in [
      valid.trim(),
      ' $valid',
      valid.replaceFirst('"format":1', '"format":1,"format":1'),
      valid.replaceFirst('"format":1,', '').replaceFirst(']}', '],"format":1}'),
      canonical('${entry(name: 'z')},${entry()}'),
      '$valid${' ' * 65536}',
      '\ufeff$valid',
    ]) {
      file(path, text);
      expect(() => readPluginLockfile(root.path), throwsA(refusal));
    }
    File(path).writeAsBytesSync([0xff]);
    expect(() => readPluginLockfile(root.path), throwsA(refusal));
  });
  test(
    'name and SemVer grammar use the entire string and bound its length',
    () {
      for (final name in ['valid_1.x-y', 'a' * 64, '0']) {
        expect(validPluginName(name), isTrue);
      }
      for (final name in [
        '.',
        '_installed',
        'Upper',
        'a/b',
        'a' * 65,
        'a\n',
        '',
      ]) {
        expect(validPluginName(name), isFalse);
      }
      for (final version in [
        '0.0.0',
        '10.2.3-00a.0.00-',
        '1.1.0-rc.1',
        '1.2.3-${'a' * 58}',
      ]) {
        expect(validPluginVersion(version), isTrue);
      }
      for (final version in [
        'v1.0',
        '01.0.0',
        '1.0.0-01',
        '1.0.0-..',
        '1.0.0+build',
        '1.2.3-${'a' * 59}',
        '1.2.3\n',
      ]) {
        expect(validPluginVersion(version), isFalse);
        file(path, canonical(entry(version: version)));
        expect(() => readPluginLockfile(root.path), throwsA(refusal));
      }
    },
  );
  test(
    'writer sorts by name, version text and platform; reader retains both hashes',
    () {
      final entries = [
        for (final (name, version) in [
          ('z', '1.0.0'),
          ('a', '2.0.0'),
          ('a', '10.0.0'),
        ])
          PluginEntry(name, version, {'linux_arm64': b, 'linux_amd64': a}),
      ];
      final expected = canonical(
        entries.reversed
            .map((e) => entry(name: e.name, version: e.version))
            .join(','),
      );
      expect(PluginLockfile(entries).bytes(), utf8.encode(expected));
      file(path, expected);
      expect(readPluginLockfile(root.path).find('a', '2.0.0')!.platforms, {
        'linux_amd64': a,
        'linux_arm64': b,
      });
    },
  );
  test('unsafe_lockfile', () {
    var attempted = false;
    void unsafe() {
      expect(
        () => readPluginLockfile(root.path, beforeOpen: () => attempted = true),
        throwsA(refusal),
      );
      expect(attempted, isFalse);
      File(path).deleteSync();
    }

    file(path, valid, 0x1b0);
    unsafe();
    command('mkfifo', [path]);
    unsafe();
    Link(path).createSync(file('${root.path}/target', valid).path);
    unsafe();
    file(path, valid);
    final stat = InstallFs.directory(
      root.path,
    ).use((dir) => dir.statAt('_correlia-plugins.lock.json')!);
    expect(
      () => validateLockfileStat(stat, path, uid: stat.uid + 1),
      throwsA(refusal),
    );
    expect(
      () => readPluginLockfile(
        root.path,
        beforeOpen: () => chmod(File(path), 0x1b0),
      ),
      throwsA(refusal),
    );
  });
  test('lockfile_replaced_between_lookup_and_open', () {
    file(path, valid);
    expect(readPluginLockfile(root.path).entries.single.version, '1.0.0');
    final next = file('${root.path}/next', canonical(entry(version: '2.0.0')));
    final replaced = readPluginLockfile(
      root.path,
      beforeOpen: () => next.renameSync(path),
    );
    expect(replaced.entries.single.version, '2.0.0');
    expect(replaced.entries.single.platforms, {
      'linux_amd64': a,
      'linux_arm64': b,
    });
  });
}
