import 'dart:async';
import 'dart:convert';
import 'dart:io';

// The pinned Serverpod has no public signal owner option.
// ignore: implementation_imports
import 'package:serverpod/src/server/serverpod.dart'
    show ServerpodInternalMethods;

import 'package:serverpod/serverpod.dart' as sp show Serverpod;

import 'src/ingest/ingest_test_gates.dart';
import 'src/access/access_check.dart'
    show RuleAccessCheck, SwitchedAccessCheck, TestCheckMode;
import 'src/access/embedded_socket.dart';
import 'src/access/access_command.dart';
import 'src/access/access_sweep.dart';
import 'src/access/access_pools.dart';
import 'src/access/console_origin.dart';
import 'src/access/key_check.dart';
import 'src/access/key_watch.dart';
import 'src/access/first_admin_setup.dart'
    show
        GuardedSetup,
        SetupMemory,
        TokenWrite,
        announceFirstAdmin,
        printsTokenAtStart;
import 'src/access/guarded_endpoints.dart';
import 'src/access/loopback_bind.dart';
import 'src/access/session_cookie.dart';
import 'src/access/session_manager.dart';
import 'src/access/session_secret.dart' show derivedAccessKey;
import 'src/access/sign_in_codes.dart';
import 'src/access/sign_in_mail.dart';
import 'src/access/sign_in_runtime.dart';
import 'src/access/sign_out.dart';
import 'src/generated/endpoints.dart';
import 'src/generated/protocol.dart';
import 'src/generated/serverpod.dart';
import 'src/runtime/demo_lifecycle.dart';
import 'src/runtime/process_options.dart';
import 'src/runtime/config_file.dart';
import 'src/runtime/console_subsystem.dart';
import 'src/runtime/registry.dart';
import 'src/runtime/role_runtime.dart';
import 'src/runtime/serverpod_adapter.dart';
import 'src/runtime/startup_state.dart';
import 'src/runtime/unready_answer.dart';
import 'src/runtime/subsystem.dart';
import 'src/schema/schema_steps.dart' show defaultSchemaLockTimeout;
import 'src/runtime/test_mode_switches.dart';
import 'src/runtime/test_stop_hooks.dart';

/// How long to wait for the root lock when the harness gave no deadline.
const Duration _defaultRootLockTimeout = Duration(seconds: 60);

/// The Correlia entry point.
///
/// `access ...` runs one server command (D6) and exits with its status.
///
/// Exit codes: 2 for a rejected command line, 1 for a failed start, a failed
/// root lock or a failed shutdown, and 0 for a clean shutdown.
///
/// With `CORRELIA_EXIT_ON_STDIN_CLOSE=1`, EOF is recorded before startup may
/// advance. A real child's `Recorded stdin EOF` acknowledgement precedes
/// release of any startup gate in the harness. Correlia owns Serverpod's
/// SIGINT/SIGTERM handling in this mode so signals and EOF share one stop.
///
/// The private development launcher can supply [demo] to own its config and
/// observe shutdown. Ordinary startup does not opt into those hooks.
Future<void> run(List<String> args, {DemoLifecycle? demo}) async {
  final environment = Platform.environment;
  // The `access` commands run before Serverpod's options are parsed (D6).
  if (await runAccessCommandLine(
        args,
        environment: environment,
        out: stdout,
        err: stderr,
      )
      case final code?) {
    await Future.wait([stdout.flush(), stderr.flush()]);
    exit(code);
  }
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

  final stop = environment['CORRELIA_EXIT_ON_STDIN_CLOSE'] == '1'
      ? Completer<void>()
      : null;
  var intentionalStop = false;
  if (stop != null) {
    void requestStop(String reason, {bool intentional = false}) {
      if (!stop.isCompleted) {
        intentionalStop = intentional;
        stop.complete();
      }
      log(reason);
    }

    var commandBytes = 0;
    stdin.listen(
      demo == null
          ? null
          : (bytes) {
              if (commandBytes < 0) return;
              for (final byte in bytes) {
                if (commandBytes == demoStopCommand.length ||
                    byte != demoStopCommand.codeUnitAt(commandBytes)) {
                  commandBytes = -1;
                  return;
                }
                commandBytes++;
              }
            },
      onDone: () => requestStop(
        'Recorded stdin EOF',
        intentional: commandBytes == demoStopCommand.length,
      ),
    );
    for (final signal in [ProcessSignal.sigint, ProcessSignal.sigterm]) {
      signal.watch().listen((_) {
        requestStop('${signal.name} (${signal.signalNumber}) received');
      });
    }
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

  final configPath =
      '${demo?.serverDirectory.path ?? '.'}/config/${options.runMode}.yaml';
  final startup = StartupState();
  final testHooks =
      const bool.fromEnvironment('correlia.testHooks') &&
      options.runMode == 'test';
  final listenAddresses = _listenAddresses(
    configPath,
    testHooks ? environment['CORRELIA_TEST_LISTEN_ADDRESSES'] : null,
  );
  // An api or all process serves people only while its key, its origin and
  // first-admin setup hold (D24, D29); a worker has no service key.
  KeyWatch? keyWatch;
  // The unmet access check; null means access is ready. No watch yet means
  // the key has not been read.
  String? accessUnmet() => switch (keyWatch) {
    final watch? => watch.unmetCheck,
    null => AccessCheckName.accessKey,
  };
  final access = AccessRuntime(
    role: options.role,
    runMode: options.runMode,
    ready: () =>
        startup.isReady &&
        (options.role == ProcessRole.worker || (keyWatch?.ready ?? false)),
    log: log,
    environment: environment,
    check: switch (testHooks ? environment['CORRELIA_TEST_CHECK'] : null) {
      final String path when path.isNotEmpty => SwitchedAccessCheck(
        () => _testCheckMode(File(path)),
      ),
      _ => const RuleAccessCheck(),
    },
  );
  // The console origin is checked as written, before Serverpod's loader
  // lowercases it and drops a trailing slash (D14, D27).
  final consoleOrigin = options.role == ProcessRole.worker
      ? null
      : _checkConsoleOrigin(
          allowedOriginsAsWritten(environment, configPath),
          log,
        );
  // Test runs stand in for a config with no `webServer` block (D14).
  final withoutWebServer =
      testHooks && environment['CORRELIA_TEST_WEB_SERVER'] == 'off';
  late final sp.Serverpod pod;
  pod = sp.Serverpod(
    options.serverpodArgs,
    Protocol(),
    GuardedEndpoints(Endpoints(), access),
    serverDirectory: demo?.serverDirectory,
    configOverride: options.role == ProcessRole.worker
        ? null
        : (config) {
            if (serviceSecretProblem(config.serviceSecret)
                case final problem?) {
              log('Start refused: $problem');
              _exitWith('Start refused: $serviceSecretKey', ExitCodes.failure);
            }
            _checkApiHost(config, consoleOrigin!, log);
            // The commands refuse a data root that others can write (D6).
            if (config.database case PostgresDatabaseConfig(
              dataPath: final path?,
            ) when path.isNotEmpty) {
              if (secureDataRoot(
                    path,
                    serverDir: demo?.serverDirectory.path ?? '.',
                  )
                  case final problem?) {
                log('Data root left as it was: $problem');
              }
            }
            return _withSessionCookie(
              withoutWebServer ? _withoutWebServer(config) : config,
            );
          },
    experimentalFeatures: demo == null
        ? null
        : ExperimentalFeatures(diagnosticEventHandlers: [demo.diagnostics]),
    // Callers are judged by the guarded dispatch (D10). No key ever
    // establishes a Serverpod user session.
    authenticationHandler: (_, _) async => null,
    // A preflight is answered by Serverpod's own header middleware (D14):
    // POST, credentials, and the console's two request headers.
    httpOptionsResponseHeaders: Headers.build((headers) {
      headers.accessControlAllowHeaders =
          AccessControlAllowHeadersHeader.headers([
            'Content-Type',
            sessionHeader,
          ]);
      headers.accessControlAllowMethods =
          AccessControlAllowMethodsHeader.methods([Method.post]);
    }),
    healthConfig: correliaHealthConfig(
      startup: startup,
      access: options.role == ProcessRole.worker ? null : accessUnmet,
      underPressure: options.role == ProcessRole.worker
          ? null
          : () async {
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
            },
    ),
  );
  if (stop != null) {
    // Serverpod 4.1 has no production option to delegate its signal watchers.
    // Override only this instance's streams; Correlia handles the real signals
    // above without letting the SDK re-enter shutdown or exit on a second SIGINT.
    // ignore: invalid_use_of_visible_for_testing_member
    pod.setSignalStreamFactoryForTesting(
      (_) => const Stream<ProcessSignal>.empty(),
    );
  }

  // Queued sign-in mail is dropped and counted on shutdown (D16).
  SmtpMailQueue? mailQueue;
  // Access work and the console's deadline-bound work use Correlia's own
  // connections (D28).
  final pools = consoleOrigin == null
      ? null
      : AccessPools.forPod(
          pod,
          proxySocket: testHooks
              ? environment['CORRELIA_TEST_PLACE_PROXY']
              : null,
          onEvent: testHooks && environment['CORRELIA_TEST_PLACE_TRACE'] == '1'
              ? (what, pid) => log('place $what pid=$pid')
              : null,
          holdsForTest: testHooks
              ? _placeHolds(environment['CORRELIA_TEST_PLACE_HOLD'], log)
              : const {},
          holdsCheckedOutForTest: testHooks
              ? _placeHolds(
                  environment['CORRELIA_TEST_PLACE_HOLD'],
                  log,
                  checkedOut: true,
                )
              : const {},
        );
  if (testHooks) _accessTestHooks(environment, log);
  // The write queue's own counters, for tests that check what entered it.
  final queueTrace =
      testHooks &&
          pools != null &&
          environment['CORRELIA_TEST_PLACE_TRACE'] == '1'
      ? Timer.periodic(const Duration(milliseconds: 500), (_) {
          final queue = pools.places(PlaceKind.write).queue;
          log(
            'place queue write takes=${queue.takes} '
            'waits=${queue.admittedWaits} busy=${queue.busyRefusals} '
            'waiting=${queue.waiting} gate=${access.readyPasses}',
          );
        })
      : null;
  access.pools = pools;
  if (pools != null) SignInRuntime.attachPools(pod, pools);
  if (consoleOrigin != null) {
    // A test that holds a stream tick at its gate may ask for the key
    // watch's clock to stop while the gate holds the tick, so the verdict
    // cannot lapse however long the test's own commands take. A stepped
    // clock keeps its own rules.
    final gatedClock =
        testHooks &&
            environment.containsKey('CORRELIA_TEST_STREAM_TICK_GATE') &&
            environment['CORRELIA_TEST_STREAM_TICK_GATE_HOLDS_CLOCK'] == '1' &&
            !const {
              '1',
              'frozen',
            }.contains(environment['CORRELIA_TEST_KEY_CHECK_STEPS'])
        ? (Stopwatch()..start())
        : null;
    access.heldWhileGated = gatedClock;
    keyWatch = _keyWatch(
      pod,
      pools!,
      AccessKeys.fromSecret(pod.config.serviceSecret!, consoleOrigin.origin),
      configPath: configPath,
      environment: testHooks ? environment : const {},
      gatedClock: gatedClock,
      onUnready: () {
        // The counters at the moment the readiness gate closed.
        if (queueTrace != null) {
          final queue = pools.places(PlaceKind.write).queue;
          log(
            'place unready takes=${queue.takes} '
            'gate=${access.readyPasses}',
          );
        }
        access.watch?.endAll(
          AccessUnavailable(reason: AccessUnavailableReason.starting),
        );
      },
      log: log,
    );
    access
      ..consoleOrigin = consoleOrigin.origin
      ..onOriginMismatch = (recorded) =>
          keyWatch!.observeMismatch(origin: true, recorded: recorded);
    // A bad mail setting stops startup and names its key (D7).
    final mail = switch (readSignInMail(
      _signInMailBlock(configPath, testHooks ? environment : const {}),
      password: pod.getPassword(signInMailPasswordKey),
    )) {
      MailNotConfigured() => null,
      MailConfigured(:final config) => config,
      MailRefused(:final key, :final reason) => () {
        log('Start refused: $key $reason');
        _exitWith('Start refused: $key', ExitCodes.failure);
      }(),
    };
    final mailSend = mail == null ? null : mailSendCommand();
    if (mail != null && mailSend == null) {
      log('Start refused: $signInMailKey the mail-send entry point is missing');
      _exitWith('Start refused: $signInMailKey', ExitCodes.failure);
    }
    mailQueue = switch (mail) {
      final config? => SmtpMailQueue(
        mailer: SmtpSignInMailer(
          config,
          command: mailSend!,
          testTrust: testHooks ? environment['CORRELIA_TEST_MAIL_TRUST'] : null,
        ),
        log: log,
      ),
      null => null,
    };
    SignInRuntime.attachSessions(
      pod,
      SessionManager(
        transact: pools.transact(PlaceKind.write),
        log: log,
      ),
    );
    SignInRuntime.attachSignOut(
      pod,
      SignOutService(
        // The test hook that fails the session lookup fails the sign-out's
        // own session read too.
        transact:
            testHooks && environment['CORRELIA_TEST_ACCESS_LOOKUP'] == 'fail'
            ? _failingTransact
            : pools.transact(PlaceKind.write),
        keys: AccessKeys.fromSecret(
          pod.config.serviceSecret!,
          consoleOrigin.origin,
        ),
        log: log,
        onMismatch: ({required origin, recorded}) {
          if (origin) access.traceOriginRefusal('sign_out');
          keyWatch!.observeMismatch(origin: origin, recorded: recorded);
        },
      ),
    );
    SignInRuntime.attach(
      pod,
      SignInService(
        keys: AccessKeys.fromSecret(
          pod.config.serviceSecret!,
          consoleOrigin.origin,
        ),
        codeKey: derivedAccessKey(pod.config.serviceSecret!),
        transact: pools.transact(PlaceKind.write),
        mail: mailQueue,
        maxPerHour: mail?.maxPerHour ?? defaultMailPerHour,
        log: log,
        onMismatch: ({required origin, recorded}) =>
            keyWatch!.observeMismatch(origin: origin, recorded: recorded),
      ),
    );
  }
  access.attach(
    pod,
    keyWatch: keyWatch,
    driveKeyReads:
        !(testHooks &&
            const {'1', 'frozen'}.contains(
              environment['CORRELIA_TEST_KEY_CHECK_STEPS'],
            )),
  );
  // Serverpod names the checks only to an authenticated caller; Correlia
  // names the unmet ones itself (owner decision, build group 4).
  pod.server.addMiddleware(
    unreadyAnswer(
      startup: () async => unmetChecks(
        await pod.healthCheckService.checkStartup(),
        blockedBy: startup.blockedBy,
        access: accessUnmet(),
      ),
      readiness: () async => unmetChecks(
        await pod.healthCheckService.checkReadiness(),
        blockedBy: startup.blockedBy,
        access: accessUnmet(),
      ),
    ),
  );
  if ((consoleOrigin, pod.config.webServer) case (final origin?, _?)) {
    pod.webServer.addRoute(
      ConsoleConfigRoute(origin, () => pod.server.port),
      '/assets/assets/config.json',
    );
  }
  // The web listener's port when it is not the origin's port (D14).
  int? movedWebPort;
  final bindGuard = LoopbackBindGuard(
    ports: {
      ListenerKind.api: pod.config.apiServer.port,
      if (pod.config.webServer case final web?) ListenerKind.web: web.port,
      if (pod.config.insightsServer case final insights?)
        ListenerKind.insights: insights.port,
    },
    addresses: listenAddresses,
    log: log,
  );

  final subsystemGate = _testStartGate(
    switches.subsystemStartGate,
    'subsystem',
    switches.failStartGate,
    log,
  );

  // One cleanup for both shutdown paths: Serverpod's own SIGTERM handling
  // runs it as the last subsystem to stop, and the stdin-lease path calls
  // it around `pod.shutdown` (D16, D28). Each step runs once.
  var accessWorkStopped = false;
  void stopAccessWork() {
    if (accessWorkStopped) return;
    accessWorkStopped = true;
    access.detach();
    queueTrace?.cancel();
    mailQueue?.close();
  }

  Future<void>? poolsClosed;
  Future<void> closePools() => poolsClosed ??= pools?.close() ?? Future.value();

  final runtime = RoleRuntime(
    role: options.role,
    registry: [
      _AccessCleanupSubsystem(() async {
        stopAccessWork();
        await closePools();
      }),
      ...buildSubsystemRegistry(
        pod: pod,
        role: options.role,
        runMode: options.runMode,
        environment: environment,
        startup: startup,
        log: log,
      ),
      if (subsystemGate != null) _TestStartGate(subsystemGate),
      if (keyWatch case final watch?)
        _KeyWatchSubsystem(
          watch,
          startup,
          onHeld: () async => log(
            _movedWebPortLine(
              consoleOrigin!,
              movedWebPort,
              await _recordedOrigin(
                pools!.transact(
                  PlaceKind.keyCheck,
                  otherwise: const Duration(seconds: 2),
                ),
              ),
            ),
          ),
        ),
      if (keyWatch != null)
        _AccessSweepSubsystem(
          AccessSweepSchedule(
            AccessSweep(
              transact: pools!.transact(PlaceKind.write),
              log: log,
            ),
          ),
        ),
      ConsoleSubsystem.forRunMode(options.runMode, environment, log: log),
      if (switches.stopProbe || switches.stopGate != null)
        _testStopHooks(switches, pod, log),
    ],
    port: ServerpodAdapter(
      pod,
      startInGuardedZone: stop == null,
      bindGuard: bindGuard,
      afterListeners: switch (consoleOrigin) {
        final origin? => () => _checkConsoleListeners(
          origin,
          bindGuard,
          servesWeb: pod.config.webServer != null,
          startup: startup,
          onMovedWebPort: (port) => movedWebPort = port,
          log: log,
        ),
        null => null,
      },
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
    stopRequested: stop == null ? null : () => stop.isCompleted,
  );
  switch (start) {
    case Started():
      if (stop == null) return;
      await stop.future;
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
  stopAccessWork();
  Object? shutdownError;
  try {
    await pod.shutdown(exitProcess: false);
    await closePools();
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
      await demo.afterShutdown(
        shutdownError,
        intentional: start is Started && intentionalStop,
      );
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

/// Builds the key watch of an api or all process (D17, D29). In test mode
/// with test hooks, [environment] may shorten its interval, step its clock
/// on SIGUSR1, log each read, hold setup inside its locks and copy written
/// tokens to a sink file. A test whose stream tick gate holds the clock
/// passes [gatedClock], which then is the watch's clock.
KeyWatch _keyWatch(
  sp.Serverpod pod,
  AccessPools pools,
  AccessKeys keys, {
  required String configPath,
  required Map<String, String> environment,
  Stopwatch? gatedClock,
  required void Function() onUnready,
  required LogSink log,
}) {
  final print = printsTokenAtStart(readConfigFile(configPath));
  final interval = int.tryParse(
    environment['CORRELIA_TEST_KEY_CHECK_INTERVAL_MS'] ?? '',
  );
  final sleep = int.tryParse(environment['CORRELIA_TEST_SETUP_SLEEP_MS'] ?? '');
  // A test steps the clock one interval per SIGUSR1 and reads then; a
  // frozen clock moves only on those steps.
  final steps = environment['CORRELIA_TEST_KEY_CHECK_STEPS'];
  final stepped = steps == '1' || steps == 'frozen';
  final frozen = steps == 'frozen';
  // Key reads fail while this file exists.
  final failReads = environment['CORRELIA_TEST_KEY_CHECK_FAIL'];
  var offset = Duration.zero;
  final elapsed = Stopwatch()..start();
  final sink = environment['CORRELIA_TEST_TOKEN_SINK'];
  final watch = KeyWatch(
    keys: keys,
    clock: switch ((stepped, frozen)) {
      (true, true) => () => offset,
      (true, false) => () => offset + elapsed.elapsed,
      _ => switch (gatedClock) {
        final clock? => () => clock.elapsed,
        null => null,
      },
    },
    // The stream watch's ticks drive the reads unless a test steps them.
    periodic: false,
    store: _FailingKeyReads.around(
      SqlKeyStore(
        keys,
        // Each periodic read gets 2 seconds (MA20g, D29); setup gets 5
        // seconds, within which its locks share 2 seconds (D17, D18).
        pools.transact(
          PlaceKind.keyCheck,
          otherwise: const Duration(seconds: 2),
        ),
        setupTransact: pools.transact(
          PlaceKind.keyCheck,
          otherwise: const Duration(seconds: 5),
        ),
        afterSetupLocks: sleep == null
            ? null
            : (tx) async {
                log('test setup holds its locks');
                await tx.query('SELECT pg_sleep(@s)', {'s': sleep / 1000});
              },
      ),
      failReads,
    ),
    log: log,
    interval: interval == null
        ? const Duration(seconds: 10)
        : Duration(milliseconds: interval),
    traceReads: environment['CORRELIA_TEST_KEY_CHECK_TRACE'] == '1',
    onUnready: onUnready,
    onTokenWrite: sink == null
        ? null
        : (token, write) => File(sink).writeAsStringSync(
            '${token.text} ${write.generation} '
            '${[for (final b in write.writerId) b.toRadixString(16).padLeft(2, '0')].join()}\n',
            mode: FileMode.append,
          ),
    announce: (token) => announceFirstAdmin(
      token,
      printToken: print,
      origin: keys.origin,
      printLine: stderr.writeln,
      log: log,
    ),
  );
  if (stepped) {
    ProcessSignal.sigusr1.watch().listen((_) {
      offset += watch.interval;
      log('key check step to ${(offset + elapsed.elapsed).inMilliseconds}');
      watch.readNow();
    });
  }
  return watch;
}

/// A key store whose reads fail while a test's file exists (test hook).
final class _FailingKeyReads implements KeyStore {
  const _FailingKeyReads(this._inner, this._path);

  /// [inner], or [inner] with failing reads when [path] is set.
  static KeyStore around(KeyStore inner, String? path) =>
      path == null ? inner : _FailingKeyReads(inner, path);

  final KeyStore _inner;
  final String _path;

  @override
  Future<TxResult<KeyRead>> read(Duration limit) async =>
      File(_path).existsSync()
      ? TxRolledBack(StateError('test key read failure'))
      : _inner.read(limit);

  @override
  Future<(TxResult<GuardedSetup>, TokenWrite?)> setup(
    SetupMemory memory,
    Duration Function() elapsed,
  ) => _inner.setup(memory, elapsed);
}

/// Starts and stops the key watch with the role's subsystems; its start
/// waits for the first read and any setup after it, each bounded by its
/// limit, but not for a match, so a mismatch holds only access. A
/// start check that holds the process (a moved web listener) keeps it from
/// reading at all.
final class _KeyWatchSubsystem extends Subsystem {
  const _KeyWatchSubsystem(this._watch, this._startup, {required this.onHeld});

  final KeyWatch _watch;
  final StartupState _startup;

  /// Logs why a start check holds the process, once, in place of the read.
  final Future<void> Function() onHeld;

  @override
  String get name => 'access-key';

  @override
  Set<ProcessRole> get roles => {ProcessRole.api, ProcessRole.all};

  @override
  Future<void> start() async {
    // A moved web listener writes no key-check row (D14).
    if (_startup.blockedBy == null) {
      await _watch.start();
    } else {
      await onHeld();
    }
  }

  @override
  Future<void> stop() => _watch.stop();
}

/// Stops access work and closes the access pools; registered first, so it
/// stops last, after every subsystem that uses them.
final class _AccessCleanupSubsystem extends Subsystem {
  const _AccessCleanupSubsystem(this._cleanup);

  final Future<void> Function() _cleanup;

  @override
  String get name => 'access-cleanup';

  @override
  Set<ProcessRole> get roles => ProcessRole.values.toSet();

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() => _cleanup();
}

/// Sweeps sessions and codes every 15 minutes in an api or all process
/// (D20).
final class _AccessSweepSubsystem extends Subsystem {
  const _AccessSweepSubsystem(this._schedule);

  final AccessSweepSchedule _schedule;

  @override
  String get name => 'access-sweep';

  @override
  Set<ProcessRole> get roles => {ProcessRole.api, ProcessRole.all};

  @override
  Future<void> start() async => _schedule.start();

  @override
  Future<void> stop() => _schedule.stop();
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
  sp.Serverpod pod,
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

/// Adds the session cookie (D2, D30) to an api or all process whose config
/// lists the console origin and has a service secret. A worker reads no
/// session, so it has no cookie and Serverpod checks no origin on it: HttpOnly, `SameSite=Strict`, `Path=/`,
/// not `Secure` on loopback HTTP, named from the service secret.
ServerpodConfig _withSessionCookie(ServerpodConfig config) {
  final secret = config.serviceSecret;
  final origins = config.allowedOrigins;
  if (secret == null || origins == null || origins.isEmpty) return config;
  return config.copyWith(
    authCookie: sessionCookie(secret),
  );
}

/// The console origin of an api or all process (D14); a refused setting
/// exits with status 1 before Serverpod starts.
ConsoleOrigin _checkConsoleOrigin(
  List<String>? origins,
  void Function(String line) log,
) {
  switch (checkAllowedOrigins(origins)) {
    case ConsoleOriginRefused(:final message):
      log(message);
      _exitWith('Start refused: allowedOrigins', ExitCodes.failure);
    case final ConsoleOrigin origin:
      return origin;
  }
}

/// Refuses an API public host on another host than [origin]'s, so no URL
/// the process hands out names another host (D14, `console_api_host`).
void _checkApiHost(
  ServerpodConfig config,
  ConsoleOrigin origin,
  void Function(String line) log,
) {
  if (apiHostMatches(config.apiServer.publicHost, origin.host)) return;
  log(
    'console_api_host: apiServer.publicHost must name the console '
    "origin's host, ${origin.host}",
  );
  _exitWith('Start refused: console_api_host', ExitCodes.failure);
}

/// The checks once the listeners are bound (D14). A console origin on an
/// IP literal needs the API and web listeners on that address
/// (`console_origin_bind`, which fails the start); the web listener must
/// be on the origin's port (`console_origin_port`, which holds the process
/// not ready).
void _checkConsoleListeners(
  ConsoleOrigin origin,
  LoopbackBindGuard guard, {
  required bool servesWeb,
  required StartupState startup,
  required void Function(int? port) onMovedWebPort,
  required void Function(String line) log,
}) {
  final needed = switch (origin.host) {
    '[::1]' => InternetAddress.loopbackIPv6,
    '127.0.0.1' => InternetAddress.loopbackIPv4,
    _ => null,
  };
  final listeners = [ListenerKind.api, if (servesWeb) ListenerKind.web];
  if (needed != null) {
    final bound = guard.bound;
    for (final listener in listeners) {
      if (bound[listener]?.address != needed.address) {
        log(
          'console_origin_bind: the console origin ${origin.origin} needs '
          'the ${listener.name} listener bound on ${needed.address}',
        );
        throw const ConsoleStartRefused('console_origin_bind');
      }
    }
  }
  final webPort = guard.boundPorts[ListenerKind.web];
  if (servesWeb && webPort != origin.port) {
    // The access-key subsystem logs it once it has read the recorded
    // origin, which it never writes while the port differs.
    startup.blockedBy = 'console_origin_port';
    onMovedWebPort(webPort);
  }
}

/// The installation's recorded console origin, read without writing:
/// `none yet` before the first start recorded one, or `unknown` when the
/// read failed.
Future<String> _recordedOrigin(Transact transact) async {
  final read = await transact(
    (tx) => tx.query(
      'SELECT "consoleOrigin" FROM access_key_check WHERE slot = 1',
    ),
  );
  return switch (read) {
    TxCommitted(value: [[final String origin], ...]) => origin,
    TxCommitted() => 'none yet',
    _ => 'unknown (the read failed)',
  };
}

/// The one log line of a web listener bound on [webPort] instead of
/// [origin]'s port, naming the [recorded] origin and the fix (D14).
String _movedWebPortLine(ConsoleOrigin origin, int? webPort, String recorded) =>
    'console_origin_port: the web listener is bound on port $webPort, '
    'the configured console origin is ${origin.origin}, the recorded '
    'console origin is $recorded; stop the other runner that holds port '
    '${origin.port}, or change the origin with access end-all-sessions '
    '--accept-new-console-origin';

/// A start check refused the process's settings; [check] names it.
final class ConsoleStartRefused implements Exception {
  /// The refusal by [check].
  const ConsoleStartRefused(this.check);

  /// The check's name, such as `console_origin_bind`.
  final String check;

  @override
  String toString() => 'Start refused: $check';
}

/// Each listener's `listenAddress` from the run-mode config at [path]
/// (D14): an IP literal in the `apiServer`, `webServer` or
/// `insightsServer` block. Absent means the wildcard, which binds
/// `127.0.0.1`. A test-hook run may give the addresses as [testHook], a
/// JSON object from block name to address, in place of the file's.
Map<ListenerKind, InternetAddress> _listenAddresses(
  String path, [
  String? testHook,
]) {
  final document = switch (testHook) {
    final json? => {
      for (final MapEntry(:key, :value)
          in (jsonDecode(json) as Map<String, Object?>).entries)
        key: {'listenAddress': value},
    },
    null => readConfigFile(path),
  };
  if (document == null) return const {};
  final addresses = <ListenerKind, InternetAddress>{};
  for (final (kind, block) in [
    (ListenerKind.api, 'apiServer'),
    (ListenerKind.web, 'webServer'),
    (ListenerKind.insights, 'insightsServer'),
  ]) {
    switch (document[block]) {
      case {'listenAddress': final Object? value}:
        final address = value is String
            ? InternetAddress.tryParse(value)
            : null;
        if (address == null) {
          _exitWith(
            'Config $block.listenAddress is not an IP address.',
            ExitCodes.failure,
          );
        }
        addresses[kind] = address;
    }
  }
  return addresses;
}

/// [config] with no web server, as a config file without a `webServer`
/// block loads; `copyWith` cannot clear it.
ServerpodConfig _withoutWebServer(ServerpodConfig config) => ServerpodConfig(
  apiServer: config.apiServer,
  runMode: config.runMode,
  serverId: config.serverId,
  role: config.role,
  loggingMode: config.loggingMode,
  applyMigrations: config.applyMigrations,
  applyRepairMigration: config.applyRepairMigration,
  maxRequestSize: config.maxRequestSize,
  insightsServer: config.insightsServer,
  insightsDatabaseAccessEnabled: config.insightsDatabaseAccessEnabled,
  database: config.database,
  redis: config.redis,
  serviceSecret: config.serviceSecret,
  sessionLogs: config.sessionLogs,
  healthCheckInterval: config.healthCheckInterval,
  experimentalDiagnosticHandlerTimeout:
      config.experimentalDiagnosticHandlerTimeout,
  futureCall: config.futureCall,
  futureCallExecutionEnabled: config.futureCallExecutionEnabled,
  validateHeaders: config.validateHeaders,
  websocketPingInterval: config.websocketPingInterval,
  allowedOrigins: config.allowedOrigins,
  authCookie: config.authCookie,
);

/// The `signInMail` block: from `CORRELIA_TEST_SIGN_IN_MAIL` (JSON) when a
/// test-hook run sets it, else from the run-mode config at [configPath].
Object? _signInMailBlock(String configPath, Map<String, String> testHooks) {
  if (testHooks['CORRELIA_TEST_SIGN_IN_MAIL'] case final json?) {
    return jsonDecode(json);
  }
  return switch (readConfigFile(configPath)) {
    {signInMailKey: final Object? block} => block,
    _ => null,
  };
}

Never _exitWith(String message, int code) {
  stderr.writeln(message);
  exit(code);
}

/// A transaction that never reaches the database (test hook).
Future<TxResult<T>> _failingTransact<T>(
  Future<T> Function(SqlTx tx) body,
) async => TxRolledBack<T>(StateError('test session read failure'));

/// The place holds of `CORRELIA_TEST_PLACE_HOLD`: `kind:count:gate`
/// entries joined by `;`, each held before its connection, or once it
/// holds it with a fourth field `checkout` (the holds [checkedOut] picks).
/// While the file `<gate>.arm` holds a generation `g`, the next `count`
/// acquisitions of `kind` in that generation each write
/// `<gate>.<g>.held.<n>` and wait until the file `<gate>.<g>` exists.
Map<PlaceKind, Future<void>? Function()> _placeHolds(
  String? spec,
  void Function(String) log, {
  bool checkedOut = false,
}) {
  if (spec == null || spec.isEmpty) return const {};
  final never = Completer<void>().future;
  return {
    for (final entry in spec.split(';'))
      if (switch (entry.split(':')) {
            [final kind, final count, final gate] when !checkedOut => (
              kind,
              count,
              gate,
            ),
            [final kind, final count, final gate, 'checkout'] when checkedOut =>
              (kind, count, gate),
            _ => null,
          }
          case (final kind, final count, final gate))
        PlaceKind.values.byName(kind): () {
          final held = <String, int>{};
          final limit = int.parse(count);
          return () {
            final arm = File('$gate.arm');
            if (!arm.existsSync()) return null;
            final generation = arm.readAsStringSync().trim();
            final n = (held[generation] ?? 0) + 1;
            if (n > limit) return null;
            held[generation] = n;
            log('place hold $kind $generation.$n');
            return () async {
              await File('$gate.$generation.held.$n').writeAsString('$n');
              await awaitIngestTestGate('$gate.$generation', never);
              log('place hold released $kind $generation.$n');
            }();
          };
        }(),
  };
}

/// Sets [AccessTestHooks] from the test environment.
void _accessTestHooks(
  Map<String, String> environment,
  void Function(String) log,
) {
  Duration? millis(String name) => switch (environment[name]) {
    final value? when value.isNotEmpty => Duration(
      milliseconds: int.parse(value),
    ),
    _ => null,
  };
  AccessTestHooks.trace = log;
  AccessTestHooks.notesStall = millis('CORRELIA_TEST_NOTES_STALL_MS');
  AccessTestHooks.consoleReadStall = millis(
    'CORRELIA_TEST_CONSOLE_READ_STALL_MS',
  );
  AccessTestHooks.lookupAdvances = [
    for (final value
        in (environment['CORRELIA_TEST_LOOKUP_ADVANCE_MS'] ?? '').split(','))
      if (value.isNotEmpty) Duration(milliseconds: int.parse(value)),
  ];
}

/// The mode a test check file names: absent means the rules, `refuse`
/// refuses every call, any other content narrows every allow to none.
TestCheckMode _testCheckMode(File file) {
  try {
    return file.readAsStringSync().trim() == 'refuse'
        ? TestCheckMode.refuse
        : TestCheckMode.none;
  } on FileSystemException {
    return TestCheckMode.rules;
  }
}
