@Tags(['plugin'])
library;

import 'package:test/test.dart';
import '../support/install_namespace.dart';

void main() {
  for (final component in [true, false]) {
    group(component ? 'components' : 'install', () {
      late InstallNamespace harness;
      setUpAll(() async {
        harness = await InstallNamespace.create(
          probeName: component ? 'install_component_probe' : 'install_probe',
        );
      });
      tearDownAll(() => harness.dispose());
      void mounted(String name, String path, String rule) =>
          test(name, () => harness.checkMount(name, path, rule));
      mounted(
        'bind_mount_inside_a_leftover_staging_directory',
        '/bad',
        'mount',
      );
      mounted(
        'inaccessible_bind_mount_inside_a_leftover_staging_directory',
        '/bad',
        'mount',
      );
      mounted(
        'source_reached_through_a_bind_mount_of_a_leftover_staging_directory',
        '--platform',
        'alias',
      );
      mounted(
        'source_alias_inside_an_inaccessible_leftover_staging_directory',
        '--platform',
        'alias',
      );
      mounted('platform_directory_on_another_mount', 'linux_arm64', 'mount');
      mounted(
        'installed_executable_bind_mounted_from_another_file',
        'linux_amd64/demo',
        'mount',
      );
      mounted(
        'lockfile_bind_mounted_from_another_file',
        '_correlia-plugins.lock.json',
        'mount',
      );
      mounted(
        'source_reached_through_a_bind_mount_of_an_installed_executable',
        '--platform',
        'alias',
      );
      mounted(
        'two_platform_directories_that_are_one_directory',
        'linux_arm64',
        'linux_amd64',
      );
      mounted(
        'lock_file_bind_mounted_onto_an_executable',
        '.correlia-plugins.lock',
        'mount',
      );
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}
