@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'package:test/test.dart';
import 'conformance_suite.dart';
import 'fixture.dart';
import 'dart:io';

void main() {
  final fixtures = FixtureHarness();
  test('exit_on_controller_shutdown', () async {
    final r = await fixtures.run('normal', check: Check.controller);
    expect(r.passed, isTrue, reason: r.render());
    expect(r.exitCode, 0);
    expect(r.signalled, isFalse);
    expect(r.pipeEnds, 2);
  });
  test('exit_before_the_controller_request', () async {
    final suite = await fixtures.earlyExit();
    final r = await suite.run(
      Check.controller,
      triggers: ConformanceTriggers(beforeController: fixtures.allowExit),
    );
    expect(r.render(), contains('exit before controller shutdown'));
    expect(r.exitCode, 0);
    expect(File('${fixtures.marker}.count').existsSync(), isFalse);
  });
  test('controller_missing', () async {
    final r = await fixtures.run(
      'controller-unimplemented',
      check: Check.controller,
    );
    expect(r.render(), contains('controller shutdown refused: UNIMPLEMENTED'));
    expect(r.exitCode, 0);
    expect(r.signalled, isFalse);
    expect(File('${fixtures.marker}.count').readAsLinesSync(), ['shutdown']);
  });
  test('controller_shutdown_ends_the_forwarded_stream_first_or_last', () async {
    for (final order in [EndOrder.streamFirst, EndOrder.exitFirst]) {
      final r = await fixtures.run(
        'normal',
        check: Check.controller,
        triggers: ConformanceTriggers(order: order),
      );
      expect(
        r.ends,
        order == EndOrder.streamFirst ? ['stream', 'exit'] : ['exit', 'stream'],
      );
      expect(r.passed, isTrue, reason: r.render());
    }
  });
  test('controller_ignored', () async {
    final r = await fixtures.run(
      'controller-ignored',
      check: Check.controller,
      triggers: ConformanceTriggers(
        fire: {
          WaitStage.controllerExit: (s) async {
            expect(s.stdinClosed.isCompleted, isFalse);
            expect(s.output.observedExit, isNull);
          },
        },
      ),
    );
    expect(r.render(), contains('no exit after controller shutdown'));
    expect(r.exitCode, -9);
    expect(r.signalled, isTrue);
    expect(File('${fixtures.marker}.count').readAsLinesSync(), ['shutdown']);
  });
}
