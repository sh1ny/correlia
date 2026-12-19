@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'package:test/test.dart';
import 'fixture.dart';
import 'dart:io';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_server/src/plugin/install/lockfile.dart';
import 'package:correlia_server/src/plugin/plugin_executable.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:crypto/crypto.dart';
import 'conformance_suite.dart';
import 'private_layout.dart';

void main() {
  final fixtures = FixtureHarness();
  test('plugin_crashes_on_stdin_close', () async {
    final r = await fixtures.run('crash-on-eof', check: Check.lifecycle);
    expect(r.render(), contains('crashed after stdin close'));
    expect(r.signalled, isFalse);
    expect(r.exitCode, -9);
  });
  test('metadata_matches_the_installed_version', () async {
    final layout = await PrivateLayout.install();
    addTearDown(layout.dispose);
    final entry = readPluginLockfile(layout.directory.path).entries.single;
    final binary =
        '${layout.directory.path}/$installedName/${entry.name}/${entry.version}/$hostPlatform/${entry.name}';
    final report = await fixtures
        .custom(binary: binary, name: entry.name, version: entry.version)
        .run(Check.identification);
    expect(report.passed, isTrue, reason: report.render());
    expect(report.version, entry.version);
  });
  test('version_drift', () async {
    final report = await fixtures
        .custom(version: '1.1.0')
        .run(Check.identification);
    expect(report.render(), allOf(contains('1.1.0'), contains('1.0.0')));
    for (final mode in ['source', 'large-metadata', 'bad-schema']) {
      final result = await fixtures.run(mode);
      expect(result.passed, isFalse, reason: mode);
    }
  });
  test('second_line_on_stdout', () async {
    for (final mode in ['extra-stdout', 'forwarded-stdout-live']) {
      final report = await fixtures.run(
        mode,
        triggers: ConformanceTriggers(
          beforeStdinClose: mode == 'extra-stdout'
              ? null
              : (s) => s.output.stdoutSeen.future,
        ),
      );
      expect(report.render(), contains('extra stdout after handshake'));
    }
  });
  test('wrong_cookie', () async {
    final report = await fixtures.run('normal', check: Check.wrongCookie);
    expect(report.passed, isTrue, reason: report.render());
    expect(report.exitCode, 1);
    expect(report.pipeEnds, 2);
  });
  test('wrong_cookie_plugin_exits_at_once', () async {
    final report = await fixtures
        .custom(binary: '/bin/false')
        .run(Check.wrongCookie);
    expect(report.passed, isTrue);
    expect(report.signalled, isFalse);
    expect(report.pipeEnds, 2);
  });
  test('executable_that_cannot_be_run', () async {
    final dir = createPrivateTree();
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/bad')
      ..writeAsStringSync('#!/missing/interpreter\n');
    expect((await Process.run('chmod', ['700', file.path])).exitCode, 0);
    final path = await verifyPluginExecutable(
      dir.path,
      'bad',
      sha256.convert(file.readAsBytesSync()).toString(),
    );
    final report = await fixtures.custom(binary: path).run(Check.wrongCookie);
    expect(report.render(), contains('launch failed'));
  });
  for (final (id, mode, rule) in [
    ('partial_line_on_stdout', 'partial-stdout-exit', '3 stdout bytes'),
    (
      'plugin_crashes_on_the_wrong_cookie',
      'crash-on-cookie',
      'crashed on wrong cookie',
    ),
    (
      'plugin_ignores_the_cookie',
      'ignore-cookie',
      'handshake despite wrong cookie',
    ),
    (
      'plugin_closes_stdout_and_stays_alive',
      'close-stdout-stay',
      'no exit on wrong cookie',
    ),
  ]) {
    test(id, () async {
      final report = await fixtures.run(
        mode,
        check: Check.wrongCookie,
        triggers: ConformanceTriggers(
          fire: {if (mode.endsWith('-stay')) WaitStage.exit: fixtures.entered},
        ),
      );
      expect(report.render(), contains(rule));
      expect(report.signalled, mode.endsWith('-stay'));
      expect(report.pipeEnds, 2);
      if (mode == 'ignore-cookie') expect(report.exitCode, 0);
    });
  }
  test('plugin_stays_alive_with_stdout_open', () async {
    for (final mode in ['silent-stay', 'partial-stdout-stay']) {
      final report = await fixtures.run(
        mode,
        check: Check.wrongCookie,
        triggers: ConformanceTriggers(fire: {WaitStage.exit: fixtures.entered}),
      );
      expect(
        report.render(),
        contains(
          mode == 'silent-stay' ? 'no exit on wrong cookie' : '3 stdout bytes',
        ),
      );
      expect(report.exitCode, -9);
      expect(report.signalled, isTrue);
    }
  });
  test('conforming_plugin_passes', () async {
    final reports = await fixtures.suite().runAll();
    expect(
      reports.map((r) => r.name),
      containsAll([
        'identification',
        'wrongCookie',
        'validConfig',
        'invalidConfig',
        'health',
        'delivery',
        'lifecycle',
        'controller',
      ]),
    );
    for (final report in reports) {
      expect(report.passed, isTrue, reason: report.render());
    }
  });
  test('non_conforming_plugin_fails_the_named_check', () async {
    final reports = await fixtures.suite('missing').runAll();
    expect(reports.where((r) => !r.passed).map((r) => r.render()), [
      contains('delivery: Deliver wrong result count'),
    ]);
  });
}
