import 'dart:io';

import 'package:correlia_server/src/plugin/install/command.dart';

Future<void> main(List<String> args) async {
  exitCode = await runPluginCommand(args, Platform.environment, stdout, stderr);
}
