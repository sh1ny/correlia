import 'dart:io';

import 'package:test/test.dart';

import 'install_fixture.dart';
import 'fixture.dart';

void main() {
  late InstallFixture f;
  setUp(() => f = InstallFixture());
  test('staging_under_a_permissive_creation_mask', () {
    final child = f.child('0000', inspect: 'staged');
    expect(child.exitCode, 0, reason: '${child.stderr}');
    final lines = (child.stdout as String)
        .split('\n')
        .where((l) => l.contains(stagePrefix));
    expect(lines, hasLength(7));
    for (final line in lines) {
      expect(line, startsWith('448 ${f.path}/$stagePrefix'));
    }
    expect(
      lines.last,
      endsWith('/_installed/output-nats/1.0.0/$amd/output-nats'),
    );
  });
  test('source_changed_without_changing_its_length', () {
    expect(
      () => f.install(
        observe: (op, path) {
          if (op == 'hashed') f.a.writeAsStringSync('xyz');
        },
      ),
      refused(f.a.path, '--platform'),
    );
    f.onlyLock();
  });
  test('source_grows_after_the_preflight', () {
    const limit = 256 * 1024 * 1024;
    command('truncate', ['-s', '$limit', f.a.path]);
    var copied = 0;
    expect(
      () => f.install(
        observe: (op, path) {
          if (op == 'hashed') f.a.writeAsStringSync('x', mode: FileMode.append);
          if (op == 'copyChunk') copied = File(path).lengthSync();
        },
      ),
      refused(f.a.path, '--platform'),
    );
    expect(copied, limit);
    f.onlyLock();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
