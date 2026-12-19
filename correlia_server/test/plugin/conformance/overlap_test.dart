@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:io';
import 'package:correlia_server/src/plugin/install/command.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:test/test.dart';
import 'conformance_suite.dart';
import 'fixture.dart';
import 'installed_entry.dart';
import 'private_layout.dart';

void main() {
  final fixtures = FixtureHarness();
  test(
    'a second install under the same VERSION cannot replace a checked session',
    () async {
      final source = createPrivateTree();
      addTearDown(() => source.deleteSync(recursive: true));
      final binary = await File(
        '../build/plugins/output-nats',
      ).copy('${source.path}/output-nats');
      final first = await PrivateLayout.install(source: source);
      addTearDown(first.dispose);
      final entered = Completer<void>(), release = Completer<void>();
      final initial = await selectEntry(
        first.directory.path,
        'output-nats',
        outputNatsVersion(),
      );
      final running = fixtures
          .custom(
            binary: initial.executable,
            name: initial.name,
            version: initial.version,
          )
          .run(
            Check.identification,
            triggers: ConformanceTriggers(
              beforeProcess: () {
                entered.complete();
                return release.future;
              },
            ),
          );
      await entered.future;
      try {
        await File(fixtures.executable).copy(binary.path);
        final second = await PrivateLayout.install(source: source);
        addTearDown(second.dispose);
        final other = await selectEntry(
          second.directory.path,
          'output-nats',
          initial.version,
        );
        expect(other.executable, isNot(initial.executable));
        final report = await fixtures
            .custom(binary: other.executable)
            .run(Check.identification);
        expect(report.render(), contains('invalid version'));
        for (final layout in [first, second]) {
          final errors = StringBuffer();
          expect(
            await runPluginCommand(
              ['verify', '--dir', layout.directory.path],
              {},
              StringBuffer(),
              errors,
            ),
            0,
            reason: errors.toString(),
          );
        }
      } finally {
        release.complete();
      }
      final report = await running;
      expect(report.passed, isTrue, reason: report.render());
      expect(report.version, initial.version);
    },
  );
}
