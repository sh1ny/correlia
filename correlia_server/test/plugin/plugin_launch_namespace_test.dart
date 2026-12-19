@Tags(['plugin'])
@Timeout(Duration(minutes: 5))
library;

import 'package:test/test.dart';
import 'support/install_namespace.dart';

void main() {
  late InstallNamespace harness;
  setUpAll(() async {
    harness = await InstallNamespace.create(probeName: 'launch_probe');
  });
  tearDownAll(() => harness.dispose());
  for (final (scenario, kind) in [
    ('flat_link_through_a_bind_mount_of_a_staging_directory', 'flat'),
    (
      'versioned_platform_directory_bind_mounted_from_a_staging_directory',
      'versioned',
    ),
  ]) {
    test(scenario, () async {
      for (final mounted in [false, true]) {
        final result = await harness.run(kind, mounted: mounted);
        expect(result.exitCode, 0, reason: '${result.stderr}${result.stdout}');
        expect(
          result.stdout,
          contains(
            mounted ? 'rejected before recovery' : 'serving after recovery',
          ),
        );
      }
    });
  }
}
