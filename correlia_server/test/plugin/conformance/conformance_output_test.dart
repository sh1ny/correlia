@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'package:test/test.dart';
import 'conformance_suite.dart';
import 'fixture.dart';
import 'dart:io';
import '../support/plugin_host_death_observer.dart';
import '../support/fixture_marker.dart';

void main() {
  final fixtures = FixtureHarness();
  test('exit_on_stdin_close', () async {
    final r = await fixtures.run('normal', check: Check.lifecycle);
    expect(r.passed, isTrue, reason: r.render());
    expect(r.exitCode, 0);
    expect(r.signalled, isFalse);
    expect(r.pipeEnds, 2);
  });
  test('plugin_ignores_stdin_close', () async {
    final r = await fixtures.run(
      'ignore-stdin',
      check: Check.lifecycle,
      triggers: ConformanceTriggers(
        fire: {
          WaitStage.exit: (s) async {
            await s.stdinClosed.future;
            await fixtures.entered(s);
            expect(s.output.observedExit, isNull);
          },
        },
      ),
    );
    expect(r.render(), contains('no exit after stdin close'));
    expect(r.exitCode, -9);
    expect(r.signalled, isTrue);
    expect(r.pipeEnds, 2);
  });
  test('exit_before_stdin_close', () async {
    final suite = await fixtures.earlyExit();
    final r = await suite.run(
      Check.lifecycle,
      triggers: ConformanceTriggers(beforeStdinClose: fixtures.allowExit),
    );
    expect(r.render(), contains('exit before stdin close'));
    expect(r.exitCode, 0);
  });
  test('output_pipe_held_open_after_the_plugin_exits', () async {
    final suite = fixtures.suite('leak-output-descendant');
    final marker = File('${fixtures.marker}.entered');
    final listener = await ServerSocket.bind(
      InternetAddress(
        '${fixtures.marker}.sock',
        type: InternetAddressType.unix,
      ),
      0,
    );
    addTearDown(listener.close);
    late Socket lease;
    final r = await suite.run(
      Check.lifecycle,
      triggers: ConformanceTriggers(
        beforeStdinClose: (s) async {
          lease = await listener.first;
          addTearDown(lease.destroy);
          await waitForMarker(marker);
        },
        fire: {
          WaitStage.drain: (s) async {
            expect(await s.gate.reaped, 0);
          },
        },
      ),
    );
    expect(r.render(), contains('output not drained after exit: pipe'));
    expect(r.signalled, isFalse);
    expect(r.pipeEnds, 0);
    await releaseLeasedChild(int.parse(marker.readAsStringSync()), lease);
  });
  test('plain_text_written_only_while_delivering', () async {
    final r = await fixtures.run(
      'plain-stderr-on-deliver',
      check: Check.delivery,
    );
    expect(r.render(), contains('delivery: stderr pipe line 1'));
    expect((await fixtures.run('plain-stderr-on-deliver')).passed, isTrue);
  });
  for (final entry in {
    'plain_text_on_stderr': 'plain-stderr-live',
    'plain_text_on_stderr_before_the_handshake': 'plain-stderr',
    'violation_written_just_before_exit': 'plain-stderr-on-exit',
    'violation_before_a_failed_start': 'fake-handshake-violation',
  }.entries) {
    test(entry.key, () async {
      final report = await fixtures.run(entry.value);
      expect(report.render(), contains('stderr pipe line 1'));
      expect(report.pipeEnds, 2);
      expect(report.exitCode, 0);
      if (entry.value == 'fake-handshake-violation') {
        expect(report.render(), contains('start failed'));
      }
    });
  }
  test('forwarded_violation', () async {
    final report = await fixtures.run(
      'forwarded-stderr-live',
      triggers: ConformanceTriggers(
        beforeStdinClose: (s) => s.output.stderrSeen.future,
      ),
    );
    expect(report.render(), contains('forwarded stderr line 1'));
    expect(report.forwardedEnded, isTrue);
  });
  test('forwarded_stdout_and_stderr_told_apart', () async {
    final report = await fixtures.run(
      'forwarded-both-live',
      triggers: ConformanceTriggers(
        beforeStdinClose: (s) async {
          await s.output.stderrSeen.future;
          await s.output.stdoutSeen.future;
        },
      ),
    );
    expect(
      report.render(),
      contains('forwarded stdout: extra stdout after handshake'),
    );
    expect(report.render(), isNot(contains('stderr line')));
    expect(report.forwardedCounts, {
      'stderr': '{"level":"info"}\n'.length,
      'stdout': 'extra\n'.length,
    });
  });
  test('stream_error_and_exit_in_either_order', () async {
    for (final order in [EndOrder.exitFirst, EndOrder.streamFirst]) {
      final report = await fixtures.run(
        'normal',
        triggers: ConformanceTriggers(order: order),
      );
      expect(
        report.ends,
        order == EndOrder.exitFirst ? ['exit', 'stream'] : ['stream', 'exit'],
      );
      expect(report.passed, isTrue, reason: report.render());
    }
  });
  test('plugin_without_forwarded_stdio', () async {
    for (final mode in ['no-stdio', 'stdio-failure']) {
      final report = await fixtures.run(
        mode,
        triggers: ConformanceTriggers(
          beforeStdinClose: (s) => s.output.forwardedDone.future,
        ),
      );
      expect(report.passed, mode == 'no-stdio', reason: report.render());
      if (mode == 'stdio-failure') {
        expect(report.render(), contains('forwarded stream'));
      }
    }
  });
  test('stalled_handshake_after_a_failed_start', () async {
    final report = await fixtures.run(
      'stall-handshake-leased',
      triggers: ConformanceTriggers(
        fire: {
          WaitStage.start: fixtures.entered,
          WaitStage.exit: (s) => s.stdinClosed.future,
        },
      ),
    );
    expect(
      report.render(),
      allOf(contains('start failed'), contains('no exit after stdin close')),
    );
    expect(report.exitCode, -9);
    expect(report.pipeEnds, 2);
    expect(report.signalled, isTrue);
  });
  test('output_past_the_bound', () async {
    final report = await fixtures.run('flood-stderr');
    expect(report.render(), contains('output over bound'));
    expect(report.retainedStderr, 1024 * 1024);
  });
}
