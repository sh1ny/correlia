import 'dart:async';
import 'dart:io';

import 'package:correlia_server/src/plugin/output_plugin_connection.dart';
import 'package:correlia_server/src/plugin/plugin_executable.dart';
import 'package:correlia_server/src/plugin/plugin_supervisor.dart';
import 'package:correlia_server/src/plugin/supervision_policy.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

const _guard = Duration(minutes: 2);
PluginSupervisor _supervisor(
  String mode, {
  String path = '',
  PluginStartTrigger? trigger,
  Future<void> Function()? afterVerify,
}) => PluginSupervisor(
  runMode: mode,
  startupTriggerForTest: trigger,
  openSession: () => throw StateError('unexpected session'),
  resolveSecret: (_, _) => throw StateError('unexpected secret'),
  pluginDirectory: path,
  hostInstanceId: 'local',
  log: (_) {},
  durations: const SupervisionDurations(
    startTimeout: _guard,
    healthDeadline: _guard,
  ),
  connectionDeadlinesForTest: (start: _guard, health: _guard),
  afterVerify: afterVerify,
);

void main() {
  test('test startup and readiness share the remaining launch budget', () {
    final deadlines = _supervisor('test').deadlines;
    expect(deadlines.start, _guard);
    expect(deadlines.health, _guard);
    expect(
      deadlines.readiness(const Duration(seconds: 45)),
      const Duration(seconds: 75),
    );
    expect(
      () => deadlines.readiness(_guard),
      throwsA(
        predicate<Object>((e) => e.toString().contains('plugin_start_timeout')),
      ),
    );
  });

  test(
    'production still caps startup and health when given test overrides',
    () {
      final deadlines = _supervisor('production').deadlines;
      expect(deadlines.start, const Duration(seconds: 10));
      expect(deadlines.health, const Duration(seconds: 2));
      expect(
        deadlines.readiness(const Duration(seconds: 9)),
        const Duration(seconds: 1),
      );
    },
  );

  test('a fired test trigger cannot time out a production start', () async {
    final trigger = PluginStartTrigger()..fire();
    final deadlines = _supervisor('production', trigger: trigger).deadlines;
    final start = Completer<String>();
    final waiting = deadlines.waitFor(start.future, StartupStage.handshake);
    start.complete('ready');
    expect(await waiting, 'ready');
  });

  test('the test barrier runs only after a successful digest check', () async {
    final root = createPrivateTree();
    addTearDown(() => root.deleteSync(recursive: true));
    final file = File('${root.path}/fixture')..writeAsBytesSync([12, 34]);
    expect(Process.runSync('chmod', ['700', file.path]).exitCode, 0);
    final digest = sha256.convert([12, 34]).toString();
    final entered = Completer<void>();
    final release = Completer<void>();
    final supervisor = _supervisor(
      'test',
      path: root.path,
      afterVerify: () {
        entered.complete();
        return release.future;
      },
    );
    await expectLater(
      supervisor.verifyLaunch('fixture', '0' * 64),
      throwsA(isA<PluginExecutableRejected>()),
    );
    expect(entered.isCompleted, isFalse);
    var finished = false;
    final launch = supervisor
        .verifyLaunch('fixture', digest)
        .whenComplete(() => finished = true);
    await entered.future;
    expect(finished, isFalse);
    release.complete();
    expect(await launch, file.path);
    final production = _supervisor(
      'production',
      path: root.path,
      afterVerify: () => fail('test hook in production'),
    );
    expect(await production.verifyLaunch('fixture', digest), file.path);
  });
}
