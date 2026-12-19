import 'dart:io';

import 'package:args/args.dart';

import 'install_usage.dart';
import 'installer.dart';

Future<int> runPluginCommand(
  List<String> args,
  Map<String, String> environment,
  StringSink out,
  StringSink err,
) async {
  final parser = ArgParser();
  parser.addCommand('install')
    ..addOption('dir')
    ..addOption('name', mandatory: true)
    ..addOption('version', mandatory: true)
    ..addMultiOption('platform', splitCommas: false);
  try {
    final options = parser.parse(args).command;
    if (options == null || options.rest.isNotEmpty) {
      throw const InstallUsage('Expected install and its options');
    }
    final directory =
        options.option('dir') ?? environment['CORRELIA_PLUGIN_DIR'];
    if (directory == null || directory.isEmpty) {
      throw const InstallUsage('Specify --dir or CORRELIA_PLUGIN_DIR');
    }
    final name = options.option('name')!;
    final version = options.option('version')!;
    final sources = <String, String>{};
    for (final value in options.multiOption('platform')) {
      final split = value.indexOf('=');
      if (split <= 0 || sources.containsKey(value.substring(0, split))) {
        throw const InstallUsage(
          'Expected one --platform <platform>=<file> per platform',
        );
      }
      sources[value.substring(0, split)] = value.substring(split + 1);
    }
    final outcome = const PluginInstaller().install(
      directory,
      name,
      version,
      sources,
    );
    out.writeln('${outcome.name} $name $version');
    return 0;
  } on InstallUsage catch (e) {
    err.writeln(e.message);
    return 64;
  } on FormatException catch (e) {
    err.writeln(e.message);
    return 64;
  } on FileSystemException catch (e) {
    err.writeln(e);
    return 1;
  }
}
