import 'dart:io';

import 'package:args/command_runner.dart';

import 'doctor.dart';
import 'generated_command.dart';
import 'pins.dart';
import 'proto_command.dart';
import 'setup.dart';
import 'test_command.dart';
import 'toolchain.dart';

/// Builds the `tool` command runner for the repository at [repoRoot].
CommandRunner<int> buildRunner({
  required Directory repoRoot,
  required StringSink out,
  required StringSink err,
}) {
  return CommandRunner<int>('tool', 'Correlia workspace tooling.')
    ..addCommand(
      DoctorCommand(
        resolver: ProcessToolResolver(repoRoot),
        pins: Pins.load(repoRoot).versions,
        out: out,
        err: err,
      ),
    )
    ..addCommand(
      SetupCommand(
        passwordsFile: File(
          '${repoRoot.path}/correlia_server/config/passwords.yaml',
        ),
        generatePassword: generateSecurePassword,
        out: out,
        err: err,
        pause: setupPause(Platform.environment['CORRELIA_TOOL_SETUP_PAUSE']),
      ),
    )
    ..addCommand(
      GeneratedCommand(
        repoRoot: repoRoot,
        launch: runProcess,
        dartExecutable: Platform.resolvedExecutable,
        out: out,
        err: err,
      ),
    )
    ..addCommand(
      TestCommand(
        packageDirectory: Directory('${repoRoot.path}/correlia_server'),
        launch: launchDartTest,
        buildPlugins: () => launchPluginBuild(repoRoot),
        err: err,
      ),
    )
    ..addCommand(
      ProtoCommand(
        repoRoot: repoRoot,
        dartExecutable: Platform.resolvedExecutable,
        launch: runBoundedProcess,
        out: out,
        err: err,
        write: true,
      ),
    )
    ..addCommand(
      ProtoCommand(
        repoRoot: repoRoot,
        dartExecutable: Platform.resolvedExecutable,
        launch: runBoundedProcess,
        out: out,
        err: err,
        write: false,
      ),
    );
}

/// The pause of `tool setup` a test asks for with
/// `CORRELIA_TOOL_SETUP_PAUSE=<point>`: at that point setup prints
/// `setup paused: <point>` and waits until its standard input closes.
Future<void> Function(String point)? setupPause(String? at) => at == null
    ? null
    : (point) async {
        if (point != at) return;
        stdout.writeln('setup paused: $point');
        await stdout.flush();
        await stdin.drain<void>();
      };
