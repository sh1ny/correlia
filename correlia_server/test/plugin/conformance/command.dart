import 'dart:io';
import 'output_nats.dart';
import 'private_layout.dart';

Future<void> main(List<String> arguments) async {
  PrivateLayout? owned;
  try {
    final String root, name, version;
    switch (arguments) {
      case []:
        owned = await PrivateLayout.install();
        root = owned.directory.path;
        name = 'output-nats';
        version = outputNatsVersion();
        stdout.writeln('Private layout: $root');
      case [
        '--dir',
        final path,
        '--name',
        final plugin,
        '--version',
        final pin,
      ]:
        root = path;
        name = plugin;
        version = pin;
      default:
        stderr.writeln(
          'Usage: mise run plugin:conformance [-- --dir ABSOLUTE_PATH --name NAME --version VERSION]',
        );
        exitCode = 64;
        return;
    }
    for (final report in await runInstalled(
      root,
      name,
      version,
      firstParty: owned != null,
    )) {
      stdout.writeln(report.render());
      if (!report.passed) exitCode = 1;
    }
  } on Exception catch (error) {
    stderr.writeln('Conformance setup failed: $error');
    exitCode = 1;
  } finally {
    await owned?.dispose();
  }
}
