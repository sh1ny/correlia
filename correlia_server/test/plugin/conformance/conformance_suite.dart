import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:correlia_server/src/plugin/answer_rules.dart';
import 'package:correlia_server/src/plugin/install/lockfile.dart';
import 'package:correlia_server/src/plugin/bounded_channel.dart';
import 'package:correlia_server/src/plugin/openssl_engine.dart';
import 'package:correlia_server/src/plugin/plugin_host.dart';
import 'package:correlia_server/src/plugin/plugin_rpc_connection.dart';
import 'package:correlia_server/src/plugin_generated/correlia/plugin/v1/plugin.pbgrpc.dart'
    as v1;
import 'package:grpc/grpc.dart';
import 'package:fixnum/fixnum.dart';
import 'package:test/test.dart';

import '../support/launch_gate.dart';
import '../support/natsdev.dart';
import 'controller_result.dart';
import 'secret_scanner.dart';

part 'conformance_session.dart';
part 'session_output.dart';
part 'wrong_cookie.dart';
part 'delivery.dart';

const stdioPath = '/plugin.GRPCStdio/StreamStdio';
const conformanceTimeout = Timeout(Duration(minutes: 10));

enum Check {
  identification,
  wrongCookie,
  validConfig,
  invalidConfig,
  health,
  delivery,
  lifecycle,
  controller,
}

enum WaitStage {
  start,
  call,
  health,
  answer,
  halfClose,
  exit,
  controllerExit,
  drain,
}

enum EndOrder { natural, exitFirst, streamFirst }

typedef SessionHook = Future<void> Function(ConformanceSession);

/// Test deadlines are fired only on the marker or event proving the child has
/// reached the stage under test. Never infer that state from elapsed time.
final class ConformanceTriggers {
  const ConformanceTriggers({
    this.fire = const {},
    this.beforeStdinClose,
    this.beforeController,
    this.beforeProcess,
    this.onDeliver,
    this.beforeConnected,
    this.onStartFailure,
    this.order = EndOrder.natural,
    this.onLimit,
  });
  final Map<WaitStage, SessionHook> fire;
  final SessionHook? beforeStdinClose, beforeController;
  final void Function(ConformanceSession)? onDeliver;
  final Future<void> Function()? beforeProcess, beforeConnected;
  final void Function()? onStartFailure;
  final EndOrder order;
  final void Function(WaitStage, Duration)? onLimit;
}

/// A plugin and its test inputs. CI deadlines are hang guards; no check
/// measures elapsed time. Each check starts a separate authenticated session.
final class ConformanceProfile {
  const ConformanceProfile({
    required this.executable,
    required this.name,
    required this.version,
    required this.valid,
    required this.invalid,
    required this.secrets,
    required this.events,
    required this.mustReject,
    this.arguments = const [],
    this.leasePath,
    this.limit = const Duration(minutes: 2),
    this.setup,
    this.teardown,
  });
  final String executable, name, version, mustReject;
  final String? leasePath;
  final List<String> arguments;
  final List<int> valid, invalid;
  final Map<String, List<int>> secrets;
  final List<v1.Event> events;
  final Duration limit;
  final Future<void> Function()? setup, teardown;
}

Future<T> withConformanceBroker<T>(
  Future<T> Function(NatsTestServer) run, {
  required Duration limit,
  LaunchGate? setupGate,
  NatsDeadline? deadline,
  String? token,
  String? setupToken,
}) async {
  final server = await NatsTestServer.start(
    token: token,
    readyLimit: limit,
    stopLimit: limit,
    deadline: deadline,
  );
  try {
    await server.createStream(
      token: setupToken ?? token,
      setupLimit: limit,
      gate: setupGate,
    );
    return await run(server);
  } finally {
    await server.close();
  }
}

final class CheckReport {
  CheckReport(this.name);
  final String name;
  final failures = <String>{};
  final ends = <String>[];
  final forwardedCounts = <String, int>{};
  int? exitCode;
  String? version;
  bool? accepted;
  final sequences = <int>[];
  bool completed = false;
  int pipeEnds = 0, retainedStderr = 0;
  bool signalled = false, forwardedEnded = false;
  bool get passed => failures.isEmpty;
  String render() =>
      passed ? '$name: pass' : failures.map((f) => '$name: $f').join('\n');
}

final class ConformanceSuite {
  const ConformanceSuite(this.profile);
  final ConformanceProfile profile;
  Future<CheckReport> run(
    Check check, {
    ConformanceTriggers triggers = const ConformanceTriggers(),
  }) => ConformanceSession(profile, check, triggers).run();
  Future<List<CheckReport>> runAll() async {
    try {
      await profile.setup?.call();
      return [for (final check in Check.values) await run(check)];
    } finally {
      await profile.teardown?.call();
    }
  }
}

void defineConformanceSuite(ConformanceProfile profile) {
  final suite = ConformanceSuite(profile);
  if (profile.setup != null) setUpAll(profile.setup!);
  if (profile.teardown != null) tearDownAll(profile.teardown!);
  for (final check in Check.values) {
    test(
      check.name,
      () async {
        final report = await suite.run(check);
        expect(report.passed, isTrue, reason: report.render());
      },
      timeout: conformanceTimeout,
      tags: ['plugin'],
    );
  }
}
