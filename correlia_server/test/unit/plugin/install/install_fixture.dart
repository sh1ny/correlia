import 'dart:io';

import 'package:correlia_server/src/plugin/install/install_usage.dart';
import 'package:correlia_server/src/plugin/install/installer.dart';
import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_server/src/plugin/install/lockfile.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import 'fixture.dart';

const amd = 'linux_amd64', arm = 'linux_arm64';
const stagePrefix = '._correlia-plugins.install-';
const lockName = '.correlia-plugins.lock';
typedef Observe = void Function(String operation, String path);

final class InstallFixture {
  final parent = privateRoot();
  late final root = directory('${parent.path}/plugins');
  late final a = file('${parent.path}/a', 'aaa');
  late final b = file('${parent.path}/b', 'bbb');
  String get path => root.path;
  File get lock => File('$path/$lockName');
  File get manifest => File('$path/_correlia-plugins.lock.json');
  PluginLockfile get catalog => readPluginLockfile(path);
  String get version => '$path/_installed/output-nats/1.0.0';
  File exe([String platform = amd]) => File('$version/$platform/output-nats');
  Map<String, String> get both => {amd: a.path, arm: b.path};
  Directory leftover() => directory('$path/${stagePrefix}abcdefghijklmnop');
  Iterable<FileSystemEntity> get stages =>
      root.listSync().where((e) => e.path.startsWith('$path/$stagePrefix'));
  List<String> options({
    Map<String, String>? sources,
    String name = 'output-nats',
    String version = '1.0.0',
  }) => [
    'install',
    '--dir',
    path,
    '--name',
    name,
    '--version',
    version,
    for (final e in (sources ?? both).entries) ...[
      '--platform',
      '${e.key}=${e.value}',
    ],
  ];
  String install({
    Map<String, String>? sources,
    String name = 'output-nats',
    String version = '1.0.0',
    Observe? observe,
    InstallFs? fs,
  }) => PluginInstaller(
    fs: fs ?? InstallFs(observe: observe),
  ).install(path, name, version, sources ?? both).name;
  ProcessResult child(String mask, {String stop = '', String inspect = ''}) =>
      Process.runSync('/bin/sh', [
        '-c',
        r'umask "$1"; shift; exec "$@"',
        'child',
        mask,
        Platform.resolvedExecutable,
        'test/unit/plugin/install/install_child.dart',
        path,
        a.path,
        stop,
        inspect,
      ]);
  void publish() => expect(install(), 'installed');
  void onlyLock() => expect(root.listSync().map((e) => e.path), [lock.path]);
  void intact() {
    for (final e in both.entries) {
      expect(exe(e.key).readAsBytesSync(), File(e.value).readAsBytesSync());
      expect(mode(exe(e.key)), 0x1c0);
    }
  }
}

int mode(FileSystemEntity entity) => entity.statSync().mode & 0xfff;
String hash(File file) => sha256.convert(file.readAsBytesSync()).toString();
Matcher refused(String path, [String reason = '']) => throwsA(
  isA<FileSystemException>().having(
    (e) => e.toString(),
    'diagnostic',
    allOf(contains(path), contains(reason)),
  ),
);
Matcher usage(String path, [String reason = '']) => throwsA(
  isA<InstallUsage>().having(
    (e) => e.toString(),
    'diagnostic',
    allOf(contains('--platform'), contains(path), contains(reason)),
  ),
);
