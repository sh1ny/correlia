@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:convert';
import 'dart:io';
import 'package:correlia_server/src/plugin/install/installer.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:test/test.dart';
import '../support/launch_gate.dart';
import 'conformance_suite.dart';
import 'output_nats.dart';
import 'private_layout.dart';

void main() {
  late PrivateLayout layout;
  setUpAll(() async {
    layout = await PrivateLayout.install();
  });
  tearDownAll(() => layout.dispose());
  test('output_nats_in_ci', () async {
    final reports = await runInstalled(
      layout.directory.path,
      'output-nats',
      outputNatsVersion(),
      firstParty: true,
    );
    expect(
      reports.map((r) => r.name),
      orderedEquals(Check.values.map((c) => c.name)),
    );
    for (final report in reports) {
      expect(report.passed, isTrue, reason: report.render());
    }
    expect(reports.singleWhere((r) => r.name == 'delivery').sequences, [1, 2]);
    expect(
      reports.singleWhere((r) => r.name == 'invalidConfig').accepted,
      isFalse,
    );
  });
  test('stream_setup_with_a_wrong_token', () async {
    final seen = <Check>[];
    final setup = LaunchGate();
    const bad = 'wrong-private-long-token';
    await expectLater(
      runInstalled(
        layout.directory.path,
        'output-nats',
        outputNatsVersion(),
        firstParty: true,
        onCheck: seen.add,
        setupToken: bad,
        setupGate: setup,
      ),
      throwsA(
        predicate(
          (e) =>
              e.toString().contains('stream setup') &&
              !e.toString().contains(bad) &&
              !e.toString().contains(brokerToken),
        ),
      ),
    );
    expect(setup.status, 1);
    expect(seen, isEmpty);
  });
  test('first_party_stale_version_rejected', () async {
    final root = createPrivateTree();
    addTearDown(() => root.deleteSync(recursive: true));
    final stale = File('${root.path}/VERSION')..writeAsStringSync('9.9.9\n');
    final original = File(
      '../plugins/output-nats/VERSION',
    ).resolveSymbolicLinksSync();
    final overlay = File('${root.path}/overlay.json')
      ..writeAsStringSync(
        jsonEncode({
          'Replace': {original: stale.path},
        }),
      );
    final executable = '${root.path}/output-nats';
    final build = await Process.run('mise', [
      'exec',
      '--',
      'go',
      '-C',
      '../plugins',
      'build',
      '-mod=readonly',
      '-overlay',
      overlay.path,
      '-o',
      executable,
      './output-nats',
    ]);
    expect(build.exitCode, 0, reason: '${build.stderr}');
    expect((await Process.run('chmod', ['700', executable])).exitCode, 0);
    final installed = createPrivateTree();
    addTearDown(() => installed.deleteSync(recursive: true));
    const PluginInstaller().install(installed.path, 'output-nats', '9.9.9', {
      hostPlatform: executable,
    });
    final control = await runInstalled(installed.path, 'output-nats', '9.9.9');
    for (final report in control) {
      expect(report.passed, isTrue, reason: report.render());
    }
    final seen = <Check>[];
    await expectLater(
      runInstalled(
        installed.path,
        'output-nats',
        '9.9.9',
        firstParty: true,
        onCheck: seen.add,
      ),
      throwsA(
        isA<FileSystemException>().having(
          (e) => e.message,
          'reason',
          contains('VERSION'),
        ),
      ),
    );
    expect(seen, isEmpty);
  });
}
