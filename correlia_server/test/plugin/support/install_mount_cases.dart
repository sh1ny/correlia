import 'dart:io';
import 'package:correlia_server/src/plugin/install/install_usage.dart';

const root = '/plugins',
    lock = '$root/.correlia-plugins.lock',
    manifest = '$root/_correlia-plugins.lock.json';
const version = '$root/_installed/demo/1.0.0',
    amd = '$version/linux_amd64',
    arm = '$version/linux_arm64',
    exe = '$amd/demo';
const stage = '$root/._correlia-plugins.install-0123456789abcdef';
void command(String name, List<String> args) {
  final result = Process.runSync('/usr/bin/$name', args);
  if (result.exitCode != 0) throw StateError('$name: ${result.stderr}');
}

void chmod(String path, String mode) => command('chmod', [mode, path]);
void bind(String from, String to) => command('mount', ['--bind', from, to]);
void check(bool valid, String reason) {
  if (!valid) throw StateError(reason);
}

void write(String path, [String text = 'abc']) {
  File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(text);
  chmod(path, '700');
}

void scenario(
  List<String> args,
  void Function(String name, Map<String, String> sources) run,
) {
  final mounted = args.length == 3;
  final name = args[1];
  final sources = {'linux_amd64': '/source'};
  write('/source');
  void Function() verify;
  switch (name) {
    case 'lock_file_bind_mounted_onto_an_executable':
      write(exe);
      write(lock, '');
      chmod(lock, '600');
      if (mounted) bind(exe, lock);
      verify = () {
        check(
          File(exe).readAsStringSync() == 'abc' &&
              File(exe).statSync().mode & 0xfff == 0x1c0,
          'executable changed',
        );
      };
    case 'two_platform_directories_that_are_one_directory':
    case 'platform_directory_on_another_mount':
      sources['linux_arm64'] = '/source';
      Directory(amd).createSync(recursive: true);
      Directory(arm).createSync();
      Directory('/empty').createSync();
      if (mounted) bind(name.startsWith('two_') ? amd : '/empty', arm);
      verify = () {
        check(
          !File(exe).existsSync() && !File('$arm/demo').existsSync(),
          'published',
        );
      };
    case 'installed_executable_bind_mounted_from_another_file':
      write(exe);
      write('/outside');
      chmod('/outside', '600');
      if (mounted) bind('/outside', exe);
      verify = () {
        check(
          File('/outside').statSync().mode & 0xfff == 0x180,
          'outside chmod',
        );
      };
    case 'lockfile_bind_mounted_from_another_file':
      const text = '{"format":1,"plugins":[]}\n';
      write(manifest, text);
      write('/other', text);
      if (mounted) bind('/other', manifest);
      verify = () {
        check(
          File(manifest).readAsStringSync() == text &&
              !Directory('$root/_installed').existsSync(),
          'published',
        );
      };
    case 'source_reached_through_a_bind_mount_of_an_installed_executable':
      write(exe);
      chmod(exe, '600');
      if (mounted) bind(exe, '/source');
      verify = () {
        check(File(exe).statSync().mode & 0xfff == 0x180, 'changed alias');
      };
    case 'bind_mount_inside_a_leftover_staging_directory':
    case 'inaccessible_bind_mount_inside_a_leftover_staging_directory':
      final hidden = name.startsWith('inaccessible');
      const outside = '/outside';
      write('$stage/keep');
      Directory('$stage/bad').createSync();
      final target = hidden ? outside : '$root/_installed/old/1.0.0';
      write('$target/data');
      if (hidden) chmod(target, '000');
      if (mounted) bind(target, '$stage/bad');
      verify = () {
        check(File('$stage/keep').existsSync(), 'staging removed');
        if (hidden) {
          check(
            Directory(outside).statSync().mode & 0xfff == 0,
            'changed outside mode',
          );
        } else {
          check(
            File('$target/data').readAsStringSync() == 'abc',
            'deleted layout',
          );
        }
      };
    case 'source_reached_through_a_bind_mount_of_a_leftover_staging_directory':
    case 'source_alias_inside_an_inaccessible_leftover_staging_directory':
      final hidden = name.startsWith('source_alias');
      write('$stage/data');
      write('/outside/data');
      sources['linux_amd64'] = '/outside/data';
      if (mounted) {
        if (hidden) {
          bind('$stage/data', '/outside/data');
        } else {
          bind(stage, '/outside');
        }
      }
      if (hidden) chmod(stage, '000');
      verify = () {
        check(
          File('$stage/data').readAsStringSync() == 'abc' &&
              File('/outside/data').readAsStringSync() == 'abc',
          'source gone',
        );
      };
    default:
      throw StateError(name);
  }
  try {
    run(name, sources);
  } on FileSystemException catch (e) {
    if (!mounted) rethrow;
    verify();
    stderr.writeln(e);
    exitCode = 1;
    return;
  } on InstallUsage catch (e) {
    if (!mounted) rethrow;
    verify();
    stderr.writeln(e);
    exitCode = 64;
    return;
  }
  if (mounted) throw StateError('operation did not refuse');
}
