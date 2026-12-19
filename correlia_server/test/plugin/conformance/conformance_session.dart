part of 'conformance_suite.dart';

/// One launch with raw clients: OutputPluginConnection caps deadlines and
/// scrubs rejection details. Share the production validators instead. For
/// forwarded output only bytes received by the host count; there is no flush
/// protocol to recover a final write lost when the process exits.
final class ConformanceSession {
  ConformanceSession(this.profile, this.check, this.triggers);
  final ConformanceProfile profile;
  final Check check;
  final ConformanceTriggers triggers;
  late final report = CheckReport(check.name);
  late final scanner = SecretScanner(profile.secrets.values);
  late final output = SessionOutput(report, scanner, triggers.order);
  late final gate = LaunchGate(leasePath: profile.leasePath);
  late final PluginLaunchCore host;
  late final client = v1.PluginServiceClient(host.channel);
  final stdinClosed = Completer<void>();
  Duration get limit => profile.limit;
  bool connected = false;

  /// The connector's last failure can belong to a different stream. Keep each
  /// RPC's first failure and its direction, including failures during shutdown.
  Map<String, FrameFailure> get frameFailuresByPath => host.frameFailuresByPath;
  Future<void>? trigger(WaitStage stage) {
    triggers.onLimit?.call(stage, limit);
    return triggers.fire[stage]?.call(this);
  }

  Future<T> wait<T>(WaitStage stage, Future<T> action) {
    final fired = trigger(stage);
    if (fired == null) return action.timeout(limit);
    return Future.any([
      action.timeout(limit),
      fired.then<T>((_) => throw TimeoutException(stage.name)),
    ]);
  }

  Future<Process> _start(
    String executable,
    List<String> args,
    Map<String, String> environment,
  ) async {
    await triggers.beforeProcess?.call();
    final process = await gate.start(executable, args, environment);
    unawaited(process.exitCode.then(output.exit));
    return process;
  }

  Future<void> _controller() async {
    await triggers.beforeController?.call(this);
    if (output.observedExit != null) {
      report.failures.add('exit before controller shutdown');
      return;
    }
    output.boundary = true;
    try {
      await host.requestControllerShutdownForTest(limit);
    } on GrpcError catch (error) {
      if (!controllerAnswerLost(error)) {
        report.failures.add('controller shutdown refused: ${error.codeName}');
        return;
      }
    }
    try {
      final code = await wait(WaitStage.controllerExit, host.exitCodeForTest!);
      if (code != 0) {
        report.failures.add(
          code < 0
              ? 'crashed after controller shutdown'
              : 'non-zero exit after controller shutdown: $code',
        );
      }
    } on TimeoutException {
      report.failures.add('no exit after controller shutdown');
      await host.killAndReapForTest();
    }
  }

  Future<void> health() async {
    final call = client.checkHealth(
      v1.CheckHealthRequest(),
      options: CallOptions(timeout: limit),
    );
    try {
      final answer = await wait(WaitStage.health, call);
      scanner.answer(answer);
      final violation = validateHealthAnswer(answer);
      if (violation != null) {
        report.failures.add('CheckHealth ${violation.label}');
      }
      if (!answer.serving) report.failures.add('CheckHealth not serving');
    } on TimeoutException {
      await call.cancel();
      report.failures.add('no health answer before the deadline');
    } on GrpcError catch (e) {
      if (e.code != StatusCode.deadlineExceeded) rethrow;
      report.failures.add('no health answer before the deadline');
    }
  }

  Future<v1.DeliveryLimits?> configure() async {
    final valid = check != Check.invalidConfig;
    final request = v1.ConfigureRequest(
      configJson: valid ? profile.valid : profile.invalid,
      secrets: profile.secrets.entries,
      limits: v1.DeliveryLimits(
        maxEventsPerBatch: 64,
        maxBytesPerBatch: Int64(1 << 20),
        maxOutstandingBatches: 4,
      ),
    );
    final answer = await wait(
      WaitStage.call,
      client.configure(request, options: CallOptions(timeout: limit)),
    );
    scanner.answer(answer);
    report.accepted = answer.accepted;
    final violation = validateConfigureAnswer(answer);
    if (violation != null) {
      report.failures.add('Configure ${violation.label}');
      return null;
    }
    if (valid != answer.accepted) {
      report.failures.add(
        valid
            ? 'Configure rejected valid input'
            : 'Configure accepted invalid input',
      );
      return null;
    }
    if (!valid) {
      final key = RegExp(r'^[A-Za-z0-9_.-]{1,128}$');
      if (answer.fieldErrors.isEmpty ||
          answer.fieldErrors.any((field) => !key.hasMatch(field.field_1))) {
        report.failures.add('Configure rejection must name a field');
      }
      return null;
    }
    return answer.limits;
  }

  Future<CheckReport> run() async {
    final identity = mintPluginIdentity();
    host = PluginLaunchCore.forConformanceTesting(
      PluginHostConfig(
        executable: profile.executable,
        arguments: profile.arguments,
        timeout: limit,
        identity: PluginClientIdentity(
          certificatePem: identity.certificatePem,
          privateKeyPem: identity.privateKeyPem,
        ),
      ),
      PluginHostTestControls(
        processStarter: _start,
        forceStop: gate.forceStop,
        startDeadline: trigger(WaitStage.start),
        beforeConnected: triggers.beforeConnected,
        outputObserver: output.pipe,
        stdioObserver: output.forwarded,
        onEncodedAnswer: scanner.encoded,
      ),
    );
    try {
      if (check == Check.wrongCookie) {
        await _wrongCookie();
        return report;
      }
      await host.start();
      connected = true;
      switch (check) {
        case Check.wrongCookie:
          throw StateError('raw cookie launch');
        case Check.lifecycle || Check.health || Check.controller:
          if (await configure() != null) {
            await health();
            if (check == Check.controller && report.failures.isEmpty) {
              await _controller();
            }
          }
        case Check.delivery:
          final limits = await configure();
          if (limits != null) await _Delivery(this).exercise(limits);
        case Check.validConfig || Check.invalidConfig:
          await configure();
        case Check.identification:
          final answer = await wait(
            WaitStage.call,
            client.getMetadata(
              v1.GetMetadataRequest(),
              options: CallOptions(timeout: limit),
            ),
          );
          scanner.answer(answer);
          final violation = validateMetadataAnswer(answer);
          if (violation != null) {
            report.failures.add('GetMetadata ${violation.label}');
            break;
          }
          if (answer.name != profile.name) {
            report.failures.add('GetMetadata wrong name');
          }
          String safe(String value) =>
              validPluginVersion(value) && !scanner.contains(value)
              ? value
              : 'invalid version';
          report.version = safe(answer.version);
          if (answer.version != profile.version) {
            report.failures.add(
              'GetMetadata expected ${safe(profile.version)}, reported ${report.version}',
            );
          }
          try {
            if (jsonDecode(utf8.decode(answer.configSchemaJson)) is! Map) {
              throw const FormatException();
            }
          } on FormatException {
            report.failures.add('GetMetadata schema is not a JSON object');
          }
      }
    } on PluginStartupException catch (e) {
      report.failures.add(
        e.cause is StateError &&
                (e.cause as StateError).message == 'kill handle not established'
            ? 'kill handle not established'
            : 'start failed',
      );
      triggers.onStartFailure?.call();
    } on GrpcError catch (e) {
      report.failures.add('RPC failed: ${e.codeName}');
    } on TimeoutException {
      report.failures.add('call deadline');
    } finally {
      await finish();
    }
    return report;
  }

  /// Deliver must half-close and drain before stdin closes, or a duplicate
  /// answer can be lost. Classify stream errors against the stdin close or
  /// controller dispatch, never the order of stream and exit notifications.
  /// A malformed frame fails even after that boundary.
  Future<void> finish() async {
    try {
      await host.lateCleanupForTest;
      if (host.exitCodeForTest == null) return;
      await triggers.beforeStdinClose?.call(this);
      final lifecycle = check == Check.lifecycle;
      if (lifecycle && output.observedExit != null) {
        report.failures.add('exit before stdin close');
      }
      output.boundary = true;
      await host.closeStdinForTest();
      stdinClosed.complete();
      try {
        await wait(WaitStage.exit, host.exitCodeForTest!);
      } on TimeoutException {
        report.failures.add('no exit after stdin close');
        await host.killAndReapForTest();
      }
      final code = await gate.reaped;
      if (lifecycle && !gate.signalled && code != 0) {
        report.failures.add(
          code < 0
              ? 'crashed after stdin close'
              : 'non-zero exit after stdin close: $code',
        );
      }
      if (host.lateConnectionForTest case final late?) {
        try {
          await late;
          connected = true;
        } on Object {
          /* The failed attempt has no stream. */
        }
      }
      try {
        await wait(
          WaitStage.drain,
          Future.wait([
            host.drainForTest(limit),
            if (connected) output.forwardedDone.future,
            output.exitDone.future,
          ]),
        );
      } on TimeoutException {
        report.failures.add(
          'output not drained after exit: ${report.pipeEnds == 2 ? 'forwarded stream' : 'pipe'}',
        );
      }
    } finally {
      report.signalled = gate.signalled;
      for (final entry in frameFailuresByPath.entries) {
        final path = entry.key == stdioPath
            ? 'forwarded stream'
            : entry.key.split('/').last;
        final reason = entry.value.reason.replaceAll(
          'truncated gRPC frame',
          'truncated frame',
        );
        if (entry.value.direction == FrameDirection.request) {
          report.failures.add('profile error: $path request: $reason');
        } else if ((path == 'Configure' || path == 'GetMetadata') &&
            reason.startsWith('gRPC message exceeds')) {
          report.failures.add('$path 64 KiB answer bound');
        } else {
          report.failures.add('$path: $reason');
        }
      }
      await host.releaseWithoutShutdownForTest();
      output.judge();
      report.failures.addAll(scanner.findings);
      if (scanner.contains(report.render())) {
        report.failures
          ..clear()
          ..add('secret in report');
      }
    }
  }
}
