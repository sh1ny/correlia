@Tags(['plugin'])
@Timeout(Duration(minutes: 10))
library;

import 'package:test/test.dart';
import 'conformance_suite.dart';
import 'fixture.dart';
import 'package:correlia_server/src/plugin_generated/correlia/plugin/v1/plugin.pb.dart'
    as v1;

void main() {
  final fixtures = FixtureHarness();
  test('secret_echoed_in_a_rejection', () async {
    const canary = 'sec3_fixture_private_canary';
    final report = await fixtures
        .custom(
          invalid: '{"echo_configure_secret":true}'.codeUnits,
          token: canary,
        )
        .run(Check.invalidConfig);
    expect(
      report.render(),
      allOf(contains('field error 1'), isNot(contains(canary))),
    );
  });
  test('secret_in_an_overwritten_answer_field', () async {
    for (final call in ['CheckHealth', 'Configure']) {
      List<int> encode(String value) => call == 'CheckHealth'
          ? v1.CheckHealthResponse(reason: value).writeToBuffer()
          : v1.ConfigureResponse(
              configurationInfo: {'stream': value}.entries,
            ).writeToBuffer();
      final report = await fixtures.run(
        'normal',
        triggers: ConformanceTriggers(
          beforeStdinClose: (s) async {
            s.scanner.encoded('/test/$call', [
              ...encode('fixture-secret'),
              ...encode('clean'),
            ]);
          },
        ),
      );
      expect(
        report.render(),
        allOf(
          contains('$call encoded answer'),
          isNot(contains('fixture-secret')),
        ),
      );
    }
  });
  test('secret_in_the_handshake_line', () async {
    final report = await fixtures.run('secret-handshake');
    expect(
      report.render(),
      allOf(
        contains('secret in handshake line'),
        isNot(contains('fixture-secret')),
      ),
    );
  });
  test('secret_in_accepted_information_or_a_log_line', () async {
    for (final (mode, rule) in [
      ('secret-in-info', 'configuration information key stream'),
      ('secret-in-log', 'stderr pipe line 1'),
    ]) {
      final report = await fixtures.run(mode, check: Check.validConfig);
      expect(
        report.render(),
        allOf(contains('secret in $rule'), isNot(contains('fixture-secret'))),
      );
      expect(report.accepted, isTrue);
    }
  });
}
