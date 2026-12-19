@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'package:test/test.dart';
import '../support/install_namespace.dart';

void main() {
  test('directory_mode_with_a_bind_mounted_executable', () async {
    final harness = await InstallNamespace.create(
      probeName: 'directory_mode_probe',
    );
    addTearDown(harness.dispose);
    final control = await harness.run('directory');
    expect(control.exitCode, 0, reason: '${control.stderr}');
    expect(
      control.stdout,
      contains('selected /plugins/_installed/output-nats/'),
    );
    final result = await harness.run('directory', mounted: true);
    expect(result.exitCode, 1);
    expect(
      result.stderr,
      allOf(
        contains('mount'),
        contains('/plugins/_installed/output-nats/1.0.0/linux_'),
      ),
    );
    expect(result.stdout, isNot(contains('selected')));
  });
}
