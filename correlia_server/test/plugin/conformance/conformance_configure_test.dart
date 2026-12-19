@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'package:test/test.dart';
import 'conformance_suite.dart';
import 'fixture.dart';
import 'package:correlia_server/src/plugin/bounded_channel.dart';

void main() {
  final fixtures = FixtureHarness();
  test('valid_and_invalid_config', () async {
    for (final check in [Check.validConfig, Check.invalidConfig]) {
      final report = await fixtures.run('normal', check: check);
      expect(report.passed, isTrue, reason: report.render());
      expect(report.accepted, check == Check.validConfig);
    }
  });
  test('invalid_configure_answers', () async {
    for (final (mode, rule) in [
      ('accept-class', 'accepted with error class'),
      ('accept-fields', 'accepted with field errors'),
      ('reject-info', 'rejected with configuration information'),
      ('reject-invalid-class', 'invalid error class'),
      ('info-count', 'more than 8 information entries'),
      ('info-key', 'invalid information key'),
      ('info-long-key', 'invalid information key'),
      ('info-value', 'information value exceeds 256 UTF-8 bytes'),
      ('info-oversized', '64 KiB'),
    ]) {
      final report = await fixtures.run(mode, check: Check.validConfig);
      expect(report.render(), contains('Configure $rule'), reason: mode);
    }
  });
  test('oversized_forwarded_frame_while_configuring', () async {
    final report = await fixtures.run(
      'normal',
      check: Check.validConfig,
      triggers: ConformanceTriggers(
        beforeStdinClose: (s) async {
          s.frameFailuresByPath[stdioPath] = (
            direction: FrameDirection.answer,
            reason: 'gRPC message exceeds 2097152 bytes',
          );
        },
      ),
    );
    expect(
      report.render(),
      allOf(
        contains('forwarded stream: gRPC message exceeds'),
        isNot(contains('64 KiB')),
      ),
    );
  });
}
