import 'dart:io';
import 'package:correlia_server/src/plugin/install/command.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:test/test.dart';
import 'fixture.dart';
import 'install_fixture.dart';

void main() {
  late InstallFixture f;
  setUp(() {
    f = InstallFixture()..publish();
  });
  Future<String> verify(int code) async {
    final out = StringBuffer(), err = StringBuffer();
    final result = await runPluginCommand(
      ['verify', '--dir', f.path],
      {},
      out,
      err,
    );
    expect(result, code, reason: '$out $err');
    return '$out$err';
  }

  final other = hostPlatform == amd ? arm : amd;
  test('every_entry_passes', () async {
    f.install(name: 'extra');
    f.install(name: 'elsewhere', sources: {other: f.a.path});
    f.exe(other).deleteSync();
    expect((await verify(0)).split('\n'), [
      'ok extra 1.0.0 $hostPlatform',
      'ok output-nats 1.0.0 $hostPlatform',
      '',
    ]);
  });
  test('tampered_binary', () async {
    final file = f.exe(hostPlatform);
    final old = hash(file);
    file.writeAsStringSync('changed');
    final output = await verify(1);
    expect(output, 'mismatch output-nats 1.0.0 $hostPlatform\n');
    expect(output, isNot(contains(old)));
    expect(output, isNot(contains(hash(file))));
  });
  test('linked_version_directory', () async {
    final saved = Directory(f.version).renameSync('${f.parent.path}/saved');
    Link(f.version).createSync(saved.path);
    expect(await verify(1), 'unsafe output-nats 1.0.0 $hostPlatform\n');
  });
  test('missing_executable', () async {
    f.exe(hostPlatform).deleteSync();
    expect(await verify(1), 'missing output-nats 1.0.0 $hostPlatform\n');
  });
  test('unreferenced_version_directory', () async {
    final leftover = directory('${Directory(f.version).parent.path}/0.9.0');
    final untouched = file('${leftover.path}/file', 'data');
    expect(
      await verify(0),
      'ok output-nats 1.0.0 $hostPlatform\nunreferenced output-nats 0.9.0\n',
    );
    expect(untouched.readAsStringSync(), 'data');
  });
  test('malformed_lockfile', () async {
    f.manifest.writeAsStringSync('{}');
    for (final missing in [false, true]) {
      if (missing) f.manifest.deleteSync();
      final result = await verify(1);
      expect(result, contains(lockfileName));
      expect(result, isNot(contains('output-nats')));
    }
  });
}
