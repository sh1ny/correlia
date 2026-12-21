@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'package:test/test.dart';
import 'conformance_suite.dart';
import 'fixture.dart';
import 'dart:async';
import 'package:correlia_server/src/plugin/bounded_channel.dart';

void main() {
  final fixtures = FixtureHarness();
  test('oversized_request_frame', () async {
    final report = await fixtures
        .custom(valid: List.filled(pluginGrpcMessageLimit + 1, 65))
        .run(Check.validConfig);
    expect(
      report.render(),
      allOf(
        contains('profile error: Configure request'),
        isNot(contains('64 KiB')),
      ),
    );
  });
  test('malformed_or_unknown_forwarded_message', () async {
    for (final bytes in [
      [8],
      [8, 0],
      [8, 3],
    ]) {
      final report = await fixtures.run(
        'normal',
        triggers: ConformanceTriggers(
          beforeStdinClose: (s) async {
            s.output.forwarded(bytes, null);
          },
        ),
      );
      expect(report.render(), contains('forwarded stream'));
      expect(
        report.render(),
        contains(
          bytes.length == 1
              ? 'malformed forwarded stdio message'
              : 'unknown forwarded stdio channel',
        ),
      );
      expect(report.forwardedCounts, isEmpty);
    }
  });
  test('truncated_frame_before_a_transport_error', () async {
    for (final damaged in [true, false]) {
      final report = await fixtures.run(
        'normal',
        triggers: ConformanceTriggers(
          beforeStdinClose: (s) async {
            if (damaged) {
              s.frameFailuresByPath[stdioPath] = (
                direction: FrameDirection.answer,
                reason: 'truncated gRPC frame',
              );
            }
          },
        ),
      );
      expect(report.passed, !damaged);
      if (damaged) {
        expect(report.render(), contains('forwarded stream: truncated frame'));
      }
    }
  });
  test('connection_completed_after_the_start_deadline', () async {
    for (final after in [true, false]) {
      final arrived = Completer<void>(), release = Completer<void>();
      final report = await fixtures.run(
        'forwarded-stderr-live',
        triggers: ConformanceTriggers(
          fire: {WaitStage.start: (_) => arrived.future},
          beforeConnected: () async {
            arrived.complete();
            if (!after) scheduleMicrotask(release.complete);
            await release.future;
          },
          beforeStdinClose: (s) async {
            if (after) release.complete();
            await s.output.stderrSeen.future;
          },
        ),
      );
      expect(
        report.render(),
        allOf(contains('start failed'), contains('forwarded stderr line 1')),
      );
      expect(report.forwardedEnded, isTrue);
      expect(report.exitCode, 0);
    }
  });
  test('process_start_after_its_deadline', () async {
    final arrived = Completer<void>(), release = Completer<void>();
    final report = await fixtures.run(
      'normal',
      triggers: ConformanceTriggers(
        fire: {WaitStage.start: (_) => arrived.future},
        beforeProcess: () {
          arrived.complete();
          return release.future;
        },
        onStartFailure: release.complete,
      ),
    );
    expect(report.render(), contains('start failed'));
    expect(report.exitCode, -9);
    expect(report.pipeEnds, 2);
  });
  test('profile guards reach the launch and broker waits', () async {
    final seen = <Duration>[];
    final suite = fixtures.suite();
    await suite.run(
      Check.identification,
      triggers: ConformanceTriggers(onLimit: (_, v) => seen.add(v)),
    );
    await withConformanceBroker(
      (server) async {
        expect(server.url.port, isPositive);
      },
      limit: suite.profile.limit,
      deadline: (stage, duration) {
        seen.add(duration);
        return Completer<void>().future;
      },
    );
    expect(seen.length, greaterThanOrEqualTo(6));
    expect(seen, everyElement(const Duration(minutes: 2)));
  });
}
