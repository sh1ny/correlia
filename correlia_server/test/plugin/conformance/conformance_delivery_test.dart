@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'package:test/test.dart';
import 'conformance_suite.dart';
import 'fixture.dart';
import 'dart:io';
import 'package:correlia_server/src/plugin/bounded_channel.dart';

void main() {
  final fixtures = FixtureHarness();
  Future<CheckReport> deliver(String mode, {WaitStage? fire}) => fixtures.run(
    mode,
    check: Check.delivery,
    triggers: ConformanceTriggers(
      fire: {?fire: fixtures.entered},
    ),
  );
  test('mixed_batch', () async {
    for (final mode in ['normal', 'mixed']) {
      final r = await deliver(mode);
      expect(r.passed, isTrue, reason: r.render());
      expect(r.sequences, [1, 2]);
      expect(r.completed, isTrue);
    }
  });
  test('plugin_rejects_the_whole_batch', () async {
    expect(
      (await deliver('reject-all')).render(),
      contains('unexpected rejection first'),
    );
  });
  test('health_reason_over_the_bound', () async {
    expect(
      (await fixtures.run('long-health-reason', check: Check.health)).render(),
      contains('256 UTF-8 bytes'),
    );
  });
  test('profile_batch_larger_than_the_negotiated_limits', () async {
    final r = await deliver('small-limits');
    expect(r.failures.single, contains('profile error: max_events_per_batch'));
    expect(File('${fixtures.marker}.entered').existsSync(), isFalse);
  });
  test('health_call_left_unanswered', () async {
    final r = await fixtures.run(
      'stall-health',
      check: Check.health,
      triggers: ConformanceTriggers(fire: {WaitStage.health: fixtures.entered}),
    );
    expect(r.render(), contains('no health answer before the deadline'));
    expect(r.exitCode, 0);
  });
  test('outcome_with_an_invalid_class', () async {
    expect(
      (await deliver('deliver-invalid-class')).render(),
      contains('invalid error class for reject'),
    );
  });
  test('secret in a result is named only by position', () async {
    final result = await deliver('secret-event-id');
    expect(
      result.render(),
      allOf(contains('secret in result 1'), isNot(contains('fixture-secret'))),
    );
  });
  test('deliver_call_not_completed', () async {
    final r = await deliver('keep-deliver-open', fire: WaitStage.halfClose);
    expect(r.render(), contains('no Deliver completion after half-close'));
    expect(r.exitCode, 0);
  });
  test('answers_held_until_the_stream_ends', () async {
    final r = await deliver('answer-on-eof', fire: WaitStage.answer);
    expect(r.render(), contains('no answer while the stream is open'));
    expect(r.completed, isTrue);
  });
  test('deliver_completed_with_a_batch_unanswered', () async {
    expect(
      (await deliver('end-without-answer')).render(),
      contains('Deliver completed before half-close: unanswered 1'),
    );
  });
  test('deliver_completed_after_one_answer', () async {
    expect(
      (await deliver('end-after-answer')).render(),
      contains('Deliver completed before half-close'),
    );
  });
  test('broken_batch_answers', () async {
    for (final (mode, rule) in [
      ('missing', 'wrong result count'),
      ('unknown', 'unknown event id'),
      ('duplicate', 'repeated event id'),
      ('repeated-sequence', 'repeated sequence'),
    ]) {
      final r = await deliver(mode);
      expect(r.render(), contains(rule), reason: mode);
    }
  });
  test('malformed_frame_on_another_call', () async {
    for (final reason in [
      'compressed or invalid gRPC frame',
      'truncated gRPC frame',
    ]) {
      final r = await fixtures.run(
        'normal',
        check: Check.delivery,
        triggers: ConformanceTriggers(
          onDeliver: (s) {
            s.frameFailuresByPath['/correlia.plugin.v1.OutputService/Deliver'] =
                (direction: FrameDirection.answer, reason: reason);
          },
        ),
      );
      expect(
        r.render(),
        allOf(
          contains('Deliver: ${reason.split(' ').first}'),
          isNot(contains('64 KiB')),
        ),
      );
    }
  });
  test('frame_failures_on_two_streams', () async {
    for (final reverse in [true, false]) {
      final r = await fixtures.run(
        'normal',
        check: Check.delivery,
        triggers: ConformanceTriggers(
          onDeliver: (s) {
            final paths = [
              '/correlia.plugin.v1.OutputService/Deliver',
              stdioPath,
            ];
            for (final path in reverse ? paths.reversed : paths) {
              s.frameFailuresByPath[path] = (
                direction: FrameDirection.answer,
                reason: path == stdioPath
                    ? 'truncated gRPC frame'
                    : 'compressed or invalid gRPC frame',
              );
            }
          },
        ),
      );
      expect(
        r.render(),
        allOf(
          contains('Deliver: compressed'),
          contains('forwarded stream: truncated'),
        ),
      );
    }
  });
}
