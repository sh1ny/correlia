import 'dart:io';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:test/test.dart';
import '../../correlia_server/tool/demo/run_directory.dart';

void main() {
  final helper = File('../correlia_server/tool/demo/demo_os.py').absolute;
  late Directory checkout;
  setUp(() {
    checkout = createPrivateTree();
  });
  tearDown(() => checkout.deleteSync(recursive: true));
  Future<DemoRun> reserve() async {
    final run = await DemoRun.reserve(checkout, helper: helper);
    addTearDown(run.release);
    return run;
  }

  test('group_writable_runtime_directory_beside_a_retained_run', () async {
    final old = await reserve();
    await old.release();
    final runtime = Directory('${checkout.path}/.serverpod');
    expect((await Process.run('chmod', ['0770', runtime.path])).exitCode, 0);
    Map<String, Object> snapshot() => {
      for (final entry in runtime.listSync(recursive: true))
        entry.path: (
          entry.statSync().modified,
          entry.statSync().size,
          entry.statSync().mode,
        ),
    };
    final before = snapshot();
    expect(before, contains(old.lockFile.path));
    expect(before, contains(old.directory.path));
    for (final action in [
      reserve,
      () => DemoRun.sweep(checkout, helper: helper),
    ]) {
      await expectLater(
        action(),
        throwsA(
          predicate(
            (e) =>
                e.toString().contains(runtime.path) &&
                e.toString().contains('remove group and other write bits'),
          ),
        ),
      );
      expect(snapshot(), before);
    }
  });
  test('demo_plugins_removed_with_their_run', () async {
    final run = await reserve();
    final plugins = Directory('${run.directory.path}/plugins');
    expect(plugins.statSync().mode & 0xfff, 0x1c0);
    final binary = File('${plugins.path}/output-nats')
      ..writeAsStringSync('private');
    final active = await DemoRun.sweep(checkout, helper: helper);
    expect(active.retained, contains(run.id));
    expect(binary.existsSync(), isTrue);
    await run.release();
    final released = await DemoRun.sweep(checkout, helper: helper);
    expect(released.removed, contains(run.id));
    expect(binary.existsSync(), isFalse);
  });
}
