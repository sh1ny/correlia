@Tags(['plugin'])
library;

import 'package:test/test.dart';

import '../support/install_namespace.dart';

void main() {
  test(
    'private namespace verifies, launches and checks the real fixture',
    () async {
      final harness = await InstallNamespace.create();
      addTearDown(harness.dispose);
      final control = await harness.run('launch');
      expect(control.exitCode, 0, reason: '${control.stdout}${control.stderr}');
      expect(control.stdout, contains('owner=true root=755 plugins=700'));
      expect(control.stdout, contains('fixture 1.0 serving=true'));
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
