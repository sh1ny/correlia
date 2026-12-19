@Tags(['plugin'])
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:crypto/crypto.dart';
import 'package:correlia_server/src/plugin/plugin_executable.dart';

import 'support/plugin_fixture_suite.dart';

void main() {
  test('dispose removes both roots after a successful fixture build', () async {
    final suite = PluginFixtureSuite.create();
    addTearDown(suite.dispose);
    final build = await suite.build();
    final scratch = suite.scratchDirectory;
    final root = suite.binaryRoot;
    expect(root.statSync().mode & 0xfff, 0x1c0);
    expect(root.parent.path, Platform.environment['HOME']);
    expect(scratch.parent.path, Directory.systemTemp.path);
    final fixture = build.binaries[PluginFixtureBinary.supervisionFixture]!;
    expect(fixture.parent.path, '${root.path}/bin');
    expect(fixture.parent.statSync().mode & 0xfff, 0x1c0);
    final digest = await sha256.bind(fixture.openRead()).first;
    expect(
      await verifyPluginExecutable(
        fixture.parent.path,
        fixture.uri.pathSegments.last,
        digest.toString(),
      ),
      fixture.path,
    );
    for (final binary in build.binaries.values) {
      expect(binary.statSync().mode & 0xfff, 0x1c0);
    }
    await suite.dispose();
    expect([root.existsSync(), scratch.existsSync()], [false, false]);
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('a failed fixture build releases both roots before returning', () async {
    final suite = PluginFixtureSuite.create();
    addTearDown(suite.dispose);
    final scratch = suite.scratchDirectory;
    final root = suite.binaryRoot;
    File('${root.path}/bin').createSync();
    await expectLater(suite.build(), throwsA(isA<FileSystemException>()));
    expect([root.existsSync(), scratch.existsSync()], [false, false]);
  });
}
