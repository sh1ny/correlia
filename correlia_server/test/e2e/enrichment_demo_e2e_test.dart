@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import '../support/demo_checkout.dart';

void main() {
  late Directory checkout;
  setUpAll(() async {
    checkout = await demoCheckout();
  });
  Map<String, String> environment() => {
    'MISE_TRUSTED_CONFIG_PATHS': checkout.parent.path,
  };
  test(
    'mise check verifies all eight delivered observations and releases its run',
    () async {
      final installedAsset = File(
        p.join(checkout.path, 'web', 'app', 'assets', 'assets', 'config.json'),
      );
      final originalAsset =
          '{"serverUrl":"http://untouched.invalid"}'.codeUnits;
      installedAsset
        ..createSync(recursive: true)
        ..writeAsBytesSync(originalAsset);
      final files = Directory.systemTemp.createTempSync('demo-command-');
      addTearDown(() => files.deleteSync(recursive: true));
      final output = File(p.join(files.path, 'demo.log'));
      final process = await Process.start(
        '/bin/sh',
        [
          '-c',
          r'log=$1; shift; exec "$@" </dev/null >"$log" 2>&1',
          'sh',
          output.path,
          'mise',
          'run',
          'demo:enrichment',
          '--check',
        ],
        workingDirectory: checkout.parent.path,
        environment: environment(),
      );
      final int status;
      try {
        status = await process.exitCode.timeout(const Duration(minutes: 8));
      } on TimeoutException {
        process.kill(ProcessSignal.sigkill);
        await process.exitCode;
        rethrow;
      }
      final log = output.readAsStringSync();
      expect(status, 0, reason: log);
      expect(
        log,
        matches(RegExp(r'^Console: http://localhost:\d+/$', multiLine: true)),
      );
      for (final (kind, error, outcome) in [
        ('Raw', 'unmapped_field', 'committed to JetStream'),
        ('Delivery', 'http_permanent', 'committed; JetStream unchanged'),
      ]) {
        final listed = RegExp(
          '^$kind dead letter ([a-f0-9-]{36}) #(\\d+): $error\\s*\$',
          multiLine: true,
        ).firstMatch(log);
        expect(listed, isNotNull, reason: '$kind dead letter not reported');
        final verified = '$kind replay ${listed![1]} #${listed[2]}: $outcome.';
        expect(log.indexOf(verified), greaterThan(listed.end));
      }
      final signedIn = log.indexOf(
        'Signed in the demo operator with an emailed code.',
      );
      final attributed = log.indexOf(
        'Both replays are recorded for the signed-in operator.',
      );
      expect(signedIn, greaterThanOrEqualTo(0), reason: log);
      expect(attributed, greaterThan(log.indexOf('Delivery replay')));
      expect(log, isNot(contains('First admin setup token')));
      expect(log, isNot(matches(RegExp(r'(?<![\w.#-])\d{6}(?![\w-])'))));
      expect(
        log.contains(RegExp(r'c2Fz[\w-]{20}|(?<![\w-])[\w-]{43}(?![\w-])')),
        isFalse,
        reason: 'the demo printed a session or the setup token',
      );
      final pass = log.indexOf(
        'Verified all eight delivered observations. The live console is clear.',
      );
      final released = log.indexOf('Released demo run');
      expect(released, greaterThanOrEqualTo(0), reason: log);
      expect(pass, greaterThan(released), reason: 'pass must follow cleanup');
      final id = RegExp(
        r'^Demo run ([a-f0-9]{12})$',
        multiLine: true,
      ).firstMatch(log)!.group(1)!;
      expect(
        Directory(p.join(checkout.path, '.serverpod', 'demo', id)).existsSync(),
        isFalse,
      );
      expect(
        File(
          p.join(checkout.path, '.serverpod', 'demo-locks', '$id.lock'),
        ).existsSync(),
        isTrue,
      );
      expect(
        installedAsset.existsSync() ? installedAsset.readAsBytesSync() : null,
        originalAsset,
        reason: 'the default console runtime asset belongs to the checkout',
      );
    },
    timeout: const Timeout(Duration(minutes: 9)),
  );
  for (final (scenario, title) in [
    ('startup-ctrl-c', 'foreground Ctrl-C during startup stops owned children'),
    ('signed-in-checks', 'demo checks sign in without leaking proof'),
    ('ready-ctrl-c', 'foreground Ctrl-C after Enter stops owned children'),
    ('check-sigint', 'SIGINT before --check verification fails after cleanup'),
    (
      'check-sigterm',
      'SIGTERM before --check verification fails after cleanup',
    ),
    (
      'fixed-collision',
      'interactive fixed port collision does not touch the listener',
    ),
    (
      'parent-killed',
      'killed demo parent leaves a stopped server and broker for the next sweep',
    ),
    (
      'broker-loss-on-enter',
      'Unexpected broker exit wakes the interactive demo',
    ),
    (
      'server-loss-on-enter',
      'Unexpected Serverpod exit wakes the interactive demo',
    ),
    (
      'server-loss-at-completion',
      'Serverpod loss before intentional stop prevents the check-mode pass',
    ),
    (
      'broker-loss-at-completion',
      'Broker loss before intentional stop prevents the check-mode pass',
    ),
    (
      'refused-sign-in',
      'a refused sign-in fails the check without proof or recovery',
    ),
    ('concurrent-checks', 'concurrent mise checks use independent stacks'),
  ]) {
    test(title, () async {
      final files = Directory.systemTemp.createTempSync('demo-terminal-');
      addTearDown(() => files.deleteSync(recursive: true));
      final log = File(p.join(files.path, 'terminal.log'));
      final process = await Process.start(
        '/bin/sh',
        [
          '-c',
          r'log=$1; shift; exec "$@" </dev/null >"$log" 2>&1',
          'sh',
          log.path,
          '/usr/bin/python3',
          'test/support/enrichment_demo_process.py',
          scenario,
        ],
        workingDirectory: checkout.path,
        environment: environment(),
      );
      final int status;
      try {
        status = await process.exitCode.timeout(const Duration(minutes: 9));
      } on TimeoutException {
        process.kill(ProcessSignal.sigkill);
        await process.exitCode;
        rethrow;
      }
      expect(status, 0, reason: log.readAsStringSync());
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}
