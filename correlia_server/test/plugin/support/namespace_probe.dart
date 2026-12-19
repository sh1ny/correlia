import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_server/src/plugin/output_plugin_connection.dart';
import 'package:correlia_server/src/plugin/plugin_executable.dart';

Future<void> main(List<String> args) async {
  final root = InstallFs.directory('/').use((fd) => fd.stat());
  final plugins = InstallFs.directory('/plugins').use((fd) => fd.stat());
  final owner = root.uid == InstallFs.uid && plugins.uid == InstallFs.uid;
  stdout.writeln(
    'owner=$owner root=${root.mode.toRadixString(8)} plugins=${plugins.mode.toRadixString(8)}',
  );
  if (!owner || root.mode != 0x1ed || plugins.mode != 0x1c0) {
    throw StateError('Unexpected namespace permissions');
  }
  switch (args) {
    case [final digest, 'launch']:
      final executable = await verifyPluginExecutable(
        '/plugins',
        'fixture',
        digest,
      );
      const guard = Duration(minutes: 2);
      final plugin = await OutputPluginConnection.start(
        executable: executable,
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
        final health = await plugin.health(timeout: guard);
        stdout.writeln(
          '${plugin.metadata.name} ${plugin.metadata.version} serving=${health.serving}',
        );
        if (!health.serving) exitCode = 1;
      } finally {
        await plugin.stop();
      }
    default:
      throw ArgumentError('Unknown namespace operation');
  }
}
