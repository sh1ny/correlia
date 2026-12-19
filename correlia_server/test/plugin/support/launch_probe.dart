import 'dart:convert';
import 'dart:io';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_server/src/plugin/install/installer.dart';
import 'package:correlia_server/src/plugin/plugin_executable.dart';
import 'package:correlia_server/src/plugin/plugin_supervisor.dart';
import 'package:correlia_server/src/plugin/output_plugin_connection.dart';
import 'install_mount_cases.dart' show bind, check, stage, root;

Future<void> main(List<String> args) async {
  final flat = args[1] == 'flat', mounted = args.length == 3;
  final target = flat
      ? '$root/plain'
      : '$root/_installed/output-nats/1.0.0/$hostPlatform';
  Directory(target).createSync(recursive: true);
  Directory(stage).createSync();
  final source = File('$root/fixture');
  source.copySync('$target/output-nats');
  source.copySync('$stage/output-nats');
  if (mounted) bind(stage, target);
  if (flat) Link('$root/output-nats').createSync('$target/output-nats');
  var entered = false;
  final supervisor = PluginSupervisor(
    runMode: 'test',
    pluginDirectory: root,
    openSession: () => throw StateError('unexpected db'),
    resolveSecret: (_, _) => throw StateError('unexpected secret'),
    hostInstanceId: 'namespace',
    log: stderr.writeln,
    afterVerify: () async {
      entered = true;
      const PluginInstaller().install(root, 'extra', '1.0.0', {
        hostPlatform: source.path,
      });
    },
  );
  try {
    final path = await supervisor.verifyLaunch(
      'output-nats',
      args.first,
      version: flat ? null : '1.0.0',
    );
    check(
      !mounted && entered && !Directory(stage).existsSync(),
      'unexpected verification',
    );
    const guard = Duration(minutes: 2);
    final connection = await OutputPluginConnection.start(
      executable: path,
      configJson: utf8.encode('{"subject":"alerts"}'),
      secrets: {'token': utf8.encode('fixture-secret')},
      timeout: guard,
      deadlines: PluginDeadlines.forRunMode(
        'test',
        start: guard,
        health: guard,
        override: (start: guard, health: guard),
      ),
    );
    try {
      check((await connection.health(timeout: guard)).serving, 'not serving');
      stdout.writeln('serving after recovery');
    } finally {
      await connection.stop();
    }
  } on PluginExecutableRejected catch (e) {
    check(
      mounted &&
          !entered &&
          Directory(stage).existsSync() &&
          e.reason.contains('mount') &&
          e.reason.contains(target) &&
          !e.reason.contains(args.first),
      e.reason,
    );
    stdout.writeln('rejected before recovery');
  }
}
