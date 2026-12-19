@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:io';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_server/src/plugin/install/lockfile.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'private_layout.dart';

void main() {
  test(
    'concurrent installs pin different bytes under the same VERSION',
    () async {
      final source = createPrivateTree();
      addTearDown(() => source.deleteSync(recursive: true));
      final binary = File('${source.path}/output-nats');
      final roots = <String>{};
      final layouts = <PrivateLayout>[];
      for (final bytes in ['first', 'second']) {
        binary.writeAsStringSync(bytes);
        final layout = await PrivateLayout.install(source: source);
        layouts.add(layout);
        addTearDown(layout.dispose);
        for (final dir in [layout.directory, layout.source]) {
          expect(dir.statSync().mode & 0xfff, 0x1c0);
          expect(roots.add(dir.path), isTrue);
        }
        final entry = readPluginLockfile(layout.directory.path).entries.single;
        expect(entry.name, 'output-nats');
        expect(
          entry.version,
          File('../plugins/output-nats/VERSION').readAsStringSync().trim(),
        );
        expect(
          entry.platforms[hostPlatform],
          sha256.convert(bytes.codeUnits).toString(),
        );
      }
      for (final layout in layouts) {
        await layout.dispose();
      }
      expect(
        roots.map(Directory.new).where((dir) => dir.existsSync()),
        isEmpty,
      );
    },
  );
  test('removes layout and source after a refused install', () async {
    final source = createPrivateTree();
    addTearDown(() => source.deleteSync(recursive: true));
    File('${source.path}/output-nats').createSync();
    final dirs = <Directory>[];
    await expectLater(
      PrivateLayout.install(
        source: source,
        onCreated: (dir) {
          dirs.add(dir);
          if (dirs.length == 2) {
            File('${dirs.first.path}/output-nats').deleteSync();
          }
        },
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(dirs, hasLength(2));
    expect(dirs.where((dir) => dir.existsSync()), isEmpty);
  });
}
