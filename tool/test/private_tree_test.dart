import 'dart:io';

import 'package:test/test.dart';

void main() {
  for (final mask in ['0022', '0002']) {
    test('private directories isolate tests under umask $mask', () async {
      final child = await Process.run('/bin/sh', [
        '-ec',
        r'umask "$1"; exec "$2" test/fixtures/private_tree_cases.dart',
        'private-tree',
        mask,
        Platform.resolvedExecutable,
      ]);
      expect(child.exitCode, 0, reason: '${child.stderr}');
      expect(child.stdout, '700 700 unsafe false\n');
    });
  }
}
