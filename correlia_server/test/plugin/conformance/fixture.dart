import 'dart:io';
import 'package:correlia_server/src/plugin_generated/correlia/plugin/v1/plugin.pb.dart'
    as v1;
import 'package:test/test.dart';
import '../support/fixture_marker.dart';
import '../support/plugin_fixture_suite.dart';
import 'conformance_suite.dart';

final class FixtureHarness {
  FixtureHarness() {
    setUpAll(() async {
      _suite = PluginFixtureSuite.create();
      executable = (await _suite.build())
          .binaries[PluginFixtureBinary.outputProduction]!
          .path;
    });
    tearDownAll(() => _suite.dispose());
  }
  late PluginFixtureSuite _suite;
  late String executable;
  var _next = 0;
  late String marker;
  ConformanceSuite suite([String mode = 'normal']) => custom(mode: mode);
  ConformanceSuite custom({
    String mode = 'normal',
    List<int>? valid,
    List<int>? invalid,
    String token = 'fixture-secret',
    String? binary,
    String version = '1.0.0',
    String name = 'fixture',
  }) {
    marker = '${_suite.scratchDirectory.path}/m${_next++}';
    final leased =
        mode.endsWith('-stay') ||
        mode == 'ignore-stdin' ||
        mode == 'stall-handshake-leased';
    final lease = leased ? '$marker.sock' : null;
    return ConformanceSuite(
      ConformanceProfile(
        executable: binary ?? executable,
        name: name,
        version: version,
        arguments: binary != null
            ? const []
            : [
                '--report-version',
                '1.0.0',
                '--mode',
                mode,
                '--marker',
                marker,
                '--health-marker',
                '$marker.entered',
                if (lease != null) ...['--lease', lease],
              ],
        leasePath: lease,
        valid: valid ?? '{"subject":"alerts"}'.codeUnits,
        invalid: invalid ?? '{"unknown":true}'.codeUnits,
        secrets: {'token': token.codeUnits},
        events: [
          for (final id in ['first', 'second', 'reject'])
            v1.Event(eventId: id, payload: 'bytes-$id'.codeUnits),
        ],
        mustReject: 'reject',
      ),
    );
  }

  Future<ConformanceSuite> earlyExit() async {
    final test = suite('exit-after-health');
    expect((await Process.run('mkfifo', [marker])).exitCode, 0);
    return test;
  }

  Future<void> allowExit(ConformanceSession s) async {
    await File(marker).writeAsBytes([1]);
    expect(await s.gate.reaped, 0);
  }

  Future<void> entered(ConformanceSession s) async {
    if (s.profile.leasePath != null) await s.gate.accepted;
    await waitForMarker(File('$marker.entered'));
  }

  Future<CheckReport> run(
    String mode, {
    Check check = Check.identification,
    ConformanceTriggers triggers = const ConformanceTriggers(),
  }) => suite(mode).run(check, triggers: triggers);
}
