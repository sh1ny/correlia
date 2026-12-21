@Timeout(Duration(minutes: 10))
library;

import 'dart:io';
import 'package:test/test.dart';
import 'fixture.dart';
import 'install_fixture.dart';

void main() {
  late String exe;
  late InstallFixture f;
  setUpAll(() async {
    final path = privateRoot().path;
    exe = '$path/bundle/bin/correlia_plugins';
    final built = await Process.run(Platform.resolvedExecutable, [
      'build',
      'cli',
      '--target=bin/correlia_plugins.dart',
      '--output=$path',
    ]);
    expect(built.exitCode, 0, reason: '${built.stdout}${built.stderr}');
  });
  setUp(() => f = InstallFixture());
  ProcessResult run(List<String> args) =>
      Process.runSync(exe, args, environment: {'CORRELIA_PLUGIN_DIR': f.path});
  test('verify reads the environment and fails after tampering', () {
    f.publish();
    expect(run(['verify']).exitCode, 0);
    for (final target in f.both.keys) {
      f.exe(target).writeAsStringSync('changed');
    }
    final result = run(['verify']);
    expect(result.exitCode, 1);
    expect(result.stdout, contains('mismatch output-nats 1.0.0'));
  });
  test('first install and immutable conflict', () {
    final ok = run(f.options());
    expect(ok.exitCode, 0, reason: '${ok.stderr}');
    expect(ok.stdout, contains('installed'));
    f.intact();
    f.a.writeAsStringSync('changed');
    final refused = run(f.options());
    expect(refused.exitCode, 1);
    expect(refused.stderr, contains('output-nats'));
    expect(refused.stderr, isNot(contains(hash(f.a))));
  });
  test('invalid version is usage and creates nothing', () {
    final bad = run(f.options(version: '1.0.0+build'));
    expect(bad.exitCode, 64);
    expect(bad.stderr, contains('--version'));
    expect(f.root.listSync(), isEmpty);
  });
  test('operational failure names the unsafe directory', () {
    chmod(f.root, 0x1f8);
    final bad = run(f.options());
    expect(bad.exitCode, 1);
    expect(bad.stderr, contains(f.path));
  });
  test('install uses CORRELIA_PLUGIN_DIR', () {
    final result = run(f.options()..removeRange(1, 3));
    expect(result.exitCode, 0, reason: '${result.stderr}');
    f.intact();
  });
}
