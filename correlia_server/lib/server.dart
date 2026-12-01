import 'dart:async';
import 'dart:io';

import 'src/generated/serverpod.dart';
import 'src/runtime/demo_lifecycle.dart';
import 'src/runtime/process_options.dart';
import 'src/runtime/console_subsystem.dart';
import 'src/runtime/registry.dart';
import 'src/runtime/role_runtime.dart';
import 'src/runtime/serverpod_adapter.dart';
import 'src/runtime/startup_state.dart';
import 'src/runtime/subsystem.dart';
import 'src/schema/schema_steps.dart' show defaultSchemaLockTimeout;
import 'src/runtime/test_mode_switches.dart';
import 'src/runtime/test_stop_hooks.dart';

/// How long to wait for the root lock when the harness gave no deadline.
const Duration _defaultRootLockTimeout = Duration(seconds: 60);

/// The Correlia entry point.
///
/// Exit codes: 2 for a rejected command line, 1 for a failed start, a failed
/// root lock or a failed shutdown, and 0 for a clean shutdown.
///
/// With `CORRELIA_EXIT_ON_STDIN_CLOSE=1`, EOF is recorded before startup may
/// advance. A real child's `Recorded stdin EOF` acknowledgement precedes
/// release of any startup gate in the harness.
///
/// The private development launcher can supply [demo] to own its config and
/// observe shutdown. Ordinary startup does not opt into those hooks.
Future<void> run(List<String> args, {DemoLifecycle? demo}) async {
  final environment = Platform.environment;
  final options = switch (ProcessOptions.parse(
    args,
    environment: environment,
  )) {
    final ProcessOptionsError error => _exitWith(error.message, error.exitCode),
    final ProcessOptions options => options,
  };
  if (demo != null &&
      (options.runMode != 'development' ||
          environment['CORRELIA_EXIT_ON_STDIN_CLOSE'] != '1')) {
    _exitWith(
      'Private demo startup requires development mode with an stdin lease.',
      ExitCodes.usage,
    );
  }
  void log(String line) => stderr.writeln('[correlia] $line');
  log('Run mode: ${options.runMode}; process role: ${options.role.name}');

  final stdinEof = environment['CORRELIA_EXIT_ON_STDIN_CLOSE'] == '1'
      ? Completer<void>()
      : null;
  if (stdinEof != null) {
    stdin.listen(
      (_) {},
      onDone: () {
        stdinEof.complete();
        log('Recorded stdin EOF');
      },
    );
  }

  final switches = TestModeSwitches.fromEnvironment(
    options.runMode,
    environment,
  );
  if (switches.rootLock case final String lockPath) {
    log('Waiting for root lock $lockPath');
    try {
      await acquireRootLock(
        lockPath,
        switches.rootLockTimeout ?? _defaultRootLockTimeout,
      );
    } on RootLockTimeout catch (e) {
      _exitWith('$e', ExitCodes.failure);
    }
    log('Acquired root lock $lockPath');
  }

  final startup = StartupState();
  late final Serverpod pod;
  pod = Serverpod(
    options.serverpodArgs,
    serverDirectory: demo?.serverDirectory,
    experimentalFeatures: demo == null
        ? null
        : ExperimentalFeatures(diagnosticEventHandlers: [demo.diagnostics]),
    // Machine bearers are checked only by the operator endpoint. They must
    // never establish a Serverpod user session.
    authenticationHandler: (_, _) async => null,
    healthConfig: HealthConfig(
      additionalStartupIndicators: [CorreliaStartupIndicator(startup)],
      additionalReadinessIndicators: [
        if (options.role != ProcessRole.worker)
          CorreliaStorageIndicator(() async {
            final session = await pod.createSession(enableLogging: false);
            try {
              final rows = await session.db.unsafeQuery(
                'SELECT correlia_disk_pressure()',
                timeoutInSeconds: 2,
              );
              return rows.single[0]! as bool;
            } finally {
              await session.close();
            }
          }),
      ],
    ),
  );

  final subsystemGate = _testStartGate(
    switches.subsystemStartGate,
    'subsystem',
    switches.failStartGate,
    log,
  );

  final runtime = RoleRuntime(
    role: options.role,
    registry: [
      ...buildSubsystemRegistry(
        pod: pod,
        role: options.role,
        runMode: options.runMode,
        environment: environment,
        startup: startup,
        log: log,
      ),
      if (subsystemGate != null) _TestStartGate(subsystemGate),
      ConsoleSubsystem.forRunMode(options.runMode, environment, log: log),
      if (switches.stopProbe || switches.stopGate != null)
        _testStopHooks(switches, pod, log),
    ],
    port: ServerpodAdapter(
      pod,
      startInGuardedZone: demo == null,
      schemaLockTimeout: switches.schemaLockTimeout ?? defaultSchemaLockTimeout,
      partitionCutoverTimeoutSeconds: options.partitionCutoverTimeoutSeconds,
      startGateForTest: _testStartGate(
        switches.portStartGate,
        'port',
        switches.failStartGate,
        log,
      ),
    ),
    startup: startup,
    log: log,
  );

  var status = 0;
  final start = await runtime.start(
    stopRequested: stdinEof == null ? null : () => stdinEof.isCompleted,
  );
  switch (start) {
    case Started():
      if (stdinEof == null) return;
      await stdinEof.future;
    case StartCancelled():
      break;
    case final StartFailed failed:
      stderr.writeln(failed.message);
      stderr.writeln(failed.stackTrace);
      status = failed.exitCode;
  }
  if (demo != null) {
    try {
      await demo.beforeShutdown(start);
    } on Object catch (error) {
      log('Could not witness private demo shutdown: $error');
      status = ExitCodes.failure;
    }
  }
  Object? shutdownError;
  try {
    await pod.shutdown(exitProcess: false);
  } catch (error) {
    shutdownError = error;
    stderr.writeln(
      status == 0
          ? 'Shutdown failed: $error'
          : 'Shutdown after failed start also failed: $error',
    );
    status = ExitCodes.failure;
  }
  if (demo != null) {
    try {
      await demo.afterShutdown(shutdownError);
    } on Object catch (error) {
      log('Could not record private demo shutdown: $error');
      status = ExitCodes.failure;
    }
  }
  await stderr.flush();
  exit(status);
}

Future<void> Function()? _testStartGate(
  String? path,
  String step,
  bool fails,
  LogSink log,
) {
  if (path == null) return null;
  return () async {
    log('test $step start gate: waiting');
    await _waitForTestGate(path);
    log('test $step start gate: open');
    if (fails) throw StateError('injected start gate failure');
  };
}

Future<void> _waitForTestGate(String path) async {
  final file = await File(path).open(mode: FileMode.append);
  try {
    await file.lock(FileLock.blockingExclusive);
  } finally {
    await file.close();
  }
}

final class _TestStartGate extends Subsystem {
  const _TestStartGate(this._start);

  final Future<void> Function() _start;

  @override
  String get name => 'test-start-gate';

  @override
  Set<ProcessRole> get roles => ProcessRole.values.toSet();

  @override
  Future<void> start() => _start();

  @override
  Future<void> stop() async {}
}

/// The end-to-end test hooks, built only from [switches] that are set (run
/// mode `test` only). Registered last, so they stop first.
TestStopHooks _testStopHooks(
  TestModeSwitches switches,
  Serverpod pod,
  void Function(String line) log,
) => TestStopHooks(
  log: log,
  awaitGate: switch (switches.stopGate) {
    final String gate => () => _waitForTestGate(gate),
    null => null,
  },
  probe: switches.stopProbe
      ? () async {
          final session = await pod.createSession(enableLogging: false);
          try {
            final result = await session.db.unsafeQuery(
              "SELECT current_database(), current_setting('data_directory')",
            );
            return result.first.join(' ');
          } finally {
            await session.close();
          }
        }
      : null,
);

Never _exitWith(String message, int code) {
  stderr.writeln(message);
  exit(code);
}
