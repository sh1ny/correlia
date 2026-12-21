import 'dart:io';

import 'package:args/args.dart';

import 'entry_check.dart';
import 'install_fs.dart';
import 'install_usage.dart';
import 'installer.dart';
import 'layout.dart';
import 'lockfile.dart';

Future<int> runPluginCommand(
  List<String> args,
  Map<String, String> environment,
  StringSink out,
  StringSink err, {
  void Function(PluginLockfile)? onVerify,
}) async {
  final parser = ArgParser();
  parser.addCommand('verify').addOption('dir');
  parser.addCommand('install')
    ..addOption('dir')
    ..addOption('name', mandatory: true)
    ..addOption('version', mandatory: true)
    ..addMultiOption('platform', splitCommas: false);
  try {
    final options = parser.parse(args).command;
    if (options == null || options.rest.isNotEmpty) {
      throw const InstallUsage('Expected install or verify and its options');
    }
    final directory =
        options.option('dir') ?? environment['CORRELIA_PLUGIN_DIR'];
    if (directory == null || directory.isEmpty) {
      throw const InstallUsage('Specify --dir or CORRELIA_PLUGIN_DIR');
    }
    if (options.name == 'verify') {
      return await _verify(directory, out, onVerify);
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

Future<int> _verify(
  String directory,
  StringSink out,
  void Function(PluginLockfile)? onVerify,
) async {
  final catalog = readPluginLockfile(directory);
  onVerify?.call(catalog);
  var failures = 0;
  for (final entry in catalog.entries) {
    final digest = entry.platforms[hostPlatform];
    if (digest == null) continue;
    final result = await checkPluginEntry(
      directory,
      entry.name,
      entry.version,
      hostPlatform,
      digest,
    );
    out.writeln('${result.name} ${entry.name} ${entry.version} $hostPlatform');
    if (result != EntryResult.ok) failures++;
  }
  final root = openPluginDirectory(directory);
  try {
    if (root.statAt(installedName) == null) return failures == 0 ? 0 : 1;
    final mount = root.stat().mount;
    final installed = openLayoutDirectory(root, installedName, mount);
    try {
      await for (final name in _directories(installed)) {
        final plugin = openLayoutDirectory(installed, name, mount);
        try {
          await for (final version in _directories(plugin)) {
            if (catalog.find(name, version) == null) {
              out.writeln('unreferenced $name $version');
              if (out is IOSink) await out.flush();
            }
          }
        } finally {
          plugin.close();
        }
      }
    } finally {
      installed.close();
    }
  } finally {
    root.close();
  }
  return failures == 0 ? 0 : 1;
}

// Do not accumulate unreferenced versions: interrupted installs can leave
// arbitrarily many, and they do not count towards the lockfile's entry limit.
Stream<String> _directories(InstallFd parent) async* {
  await for (final child in Directory(
    parent.procPath,
  ).list(followLinks: false)) {
    if (child is Directory) {
      yield child.path.substring(child.path.lastIndexOf('/') + 1);
    }
  }
}
