import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import 'plugin_fixture_suite.dart';

/// Runs installation checks in an isolated filesystem and PID namespace.
final class InstallNamespace {
  InstallNamespace._(this._suite, this._probe, this._fixture, this._digest);

  final PluginFixtureSuite _suite;
  final String _probe, _fixture, _digest;

  /// Builds the probe and plugin once for the suite, outside the namespace.
  static Future<InstallNamespace> create({
    String probeName = 'namespace_probe',
  }) async {
    final suite = PluginFixtureSuite.create();
    try {
      final probe = '${suite.binaryRoot.path}/probe';
      final result = await Process.run(Platform.resolvedExecutable, [
        'compile',
        'exe',
        'test/plugin/support/$probeName.dart',
        '-o',
        probe,
      ]);
      if (result.exitCode != 0) fail('${result.stdout}${result.stderr}');
      final build = await suite.build();
      final fixture = build.binaries[PluginFixtureBinary.outputProduction]!;
      final digest = await sha256.bind(fixture.openRead()).first;
      return InstallNamespace._(suite, probe, fixture.path, digest.toString());
    } on Object {
      await suite.dispose();
      rethrow;
    }
  }

  /// Runs one case with a fresh root that dies with its PID namespace.
  Future<ProcessResult> run(String scenario, {bool mounted = false}) async {
    final mount = await _suite.scratchDirectory.createTemp('root-');
    try {
      return await Process.run('/usr/bin/unshare', [
        '--user',
        '--map-root-user',
        '--mount',
        '--pid',
        '--fork',
        '--kill-child',
        '--',
        '/bin/bash',
        'test/plugin/support/install_namespace.sh',
        mount.path,
        _probe,
        _fixture,
        _digest,
        scenario,
        if (mounted) 'mounted',
      ]);
    } finally {
      await mount.delete();
    }
  }

  /// Requires the unmounted operation to succeed before testing the refusal.
  Future<void> checkMount(
    String scenario,
    String component,
    String rule,
  ) async {
    final control = await run(scenario);
    expect(control.exitCode, 0, reason: '${control.stdout}${control.stderr}');
    final result = await run(scenario, mounted: true);
    expect(result.exitCode, isNot(0));
    expect(result.stderr, allOf(contains(component), contains(rule)));
  }

  Future<void> dispose() => _suite.dispose();
}
