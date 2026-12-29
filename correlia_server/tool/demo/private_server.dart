import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

import 'owned_http.dart';
import 'run_directory.dart';

/// Holds the run's session header for the demo's own simulator child.
const demoSessionVariable = 'CORRELIA_DEMO_SESSION';

/// The three distinct TCP listeners of one Serverpod attempt.
typedef DemoPorts = ({int api, int web, int insights});

const _interactivePorts = (api: 8080, web: 8082, insights: 8081);
const _startupLimit = Duration(seconds: 60);
const _consoleConfigPath = 'assets/assets/config.json';

/// An interruption before the current phase was ready.
final class DemoStartCancelled implements Exception {
  /// Stops startup without treating the interrupt as a fixture failure.
  const DemoStartCancelled();

  @override
  String toString() => 'Demo startup interrupted';
}

/// The private Serverpod configuration and launch sequence for one demo run.
final class DemoServer {
  /// Uses tracked schema and an absolute entry point from [_serverRoot].
  DemoServer(
    this._run,
    this._serverRoot, {
    @visibleForTesting Map<String, String>? parentEnvironmentForTest,
  }) : _parentEnvironment = parentEnvironmentForTest ?? Platform.environment;

  final DemoRun _run;
  final Directory _serverRoot;
  final Map<String, String> _parentEnvironment;
  ({String name, DemoPorts ports, DemoChild? child})? _attempt;
  bool _prepared = false;

  static const _toolchainEnvironment = {
    'HOME',
    'PATH',
    'LANG',
    'LC_ALL',
    'LC_CTYPE',
    'XDG_CACHE_HOME',
    'XDG_DATA_HOME',
  };

  /// Starts one phase and checks ownership, startup health and the served asset.
  ///
  /// Check mode may retry a proved pre-ready bind rollback within one phase
  /// deadline. Interactive mode always uses the same fixed ports.
  ///
  /// [startupLimit] is that deadline. [httpLimit] replaces the limits of each
  /// HTTP and RPC call. Only tests change them, so a slow machine cannot fail
  /// those. The demo command keeps the defaults.
  Future<DemoServerSession> startReady(
    String phase,
    ProcessRole role, {
    required Directory consoleDirectory,
    required bool checkMode,
    File? ingestConfig,
    File? secretKey,
    int? mailPort,
    File? secretImport,
    Directory? pluginDirectory,
    bool Function()? stopRequested,
    @visibleForTesting Future<DemoPorts> Function()? pickPortsForTest,
    @visibleForTesting void Function()? beforeConsoleProbeForTest,
    Duration startupLimit = _startupLimit,
    Duration? httpLimit,
  }) async {
    final clock = Stopwatch()..start();
    final attempts = checkMode ? 3 : 1;
    final config = _consoleConfig(consoleDirectory);
    final lostPorts = <int>[];
    for (var attempt = 1; attempt <= attempts; attempt++) {
      if (stopRequested?.call() == true) throw const DemoStartCancelled();
      final remaining = startupLimit - clock.elapsed;
      if (remaining <= Duration.zero) break;
      final ports = checkMode
          ? await (pickPortsForTest ?? _ephemeralPorts)().timeout(remaining)
          : _interactivePorts;
      if (stopRequested?.call() == true) throw const DemoStartCancelled();
      final name = '$phase-a$attempt';
      final api = _origin(ports.api);
      config.writeAsStringSync(
        jsonEncode({'apiUrl': '${_browserOrigin(ports.api)}'}),
        flush: true,
      );
      final child = await launch(
        name,
        ports,
        role,
        consoleDirectory: consoleDirectory,
        ingestConfig: ingestConfig,
        secretKey: secretKey,
        secretImport: secretImport,
        pluginDirectory: pluginDirectory,
        startupTimeout: startupLimit - clock.elapsed,
        mailPort: mailPort,
      );
      final identity = child.targetIdentity!;
      final owner = LinuxProcess(identity.pid, identity.started);
      final session = DemoServerSession._(
        this,
        name,
        child,
        owner,
        api,
        _origin(ports.web),
        httpLimit,
      );
      try {
        if (await _waitReady(
          session,
          ports,
          clock,
          startupLimit,
          stopRequested,
          beforeConsoleProbeForTest,
        )) {
          return session;
        }
      } on Object catch (error, stack) {
        final int status;
        try {
          status = await session.stop();
        } on Object catch (stopError) {
          throw StateError(
            '$error; could not prove shutdown of $name: $stopError',
          );
        }
        if (error is DemoStartCancelled && status != 0) {
          throw await _startupFailure(name, child, status);
        }
        Error.throwWithStackTrace(error, stack);
      }
      final proof = await verifyStopped(name, child);
      if (proof.bindPort case final int port) {
        lostPorts.add(port);
        if (checkMode) continue;
        throw StateError('The fixed demo port $port is already in use');
      }
      throw await _startupFailure(name, child, await child.exited);
    }
    throw StateError(
      'Demo server $phase did not reach readiness; lost ports: $lostPorts',
    );
  }

  Future<StateError> _startupFailure(
    String name,
    DemoChild child,
    int status,
  ) async {
    String? issue;
    try {
      issue = await child.waitForLine(
        RegExp(r'^Failed to start [a-z0-9-]+: ingest bootstrap .{1,384}$'),
        diagnostic: true,
      );
    } on StateError {
      // Only the sanitized bootstrap rejection belongs on the terminal.
    }
    return StateError(
      'Demo server $name exited with $status before readiness'
      '${issue == null ? '' : ': $issue'}',
    );
  }

  File _consoleConfig(Directory consoleDirectory) {
    final root = _run.directory.resolveSymbolicLinksSync();
    final console = consoleDirectory.resolveSymbolicLinksSync();
    final asset = File(p.join(console, _consoleConfigPath));
    if (!p.isWithin(root, console) ||
        !p.isWithin(console, asset.resolveSymbolicLinksSync())) {
      throw StateError('The demo console config must be in the private bundle');
    }
    return asset;
  }

  Future<bool> _waitReady(
    DemoServerSession session,
    DemoPorts ports,
    Stopwatch clock,
    Duration startupLimit,
    bool Function()? stopRequested,
    void Function()? beforeConsoleProbe,
  ) async {
    bool ownsListeners() =>
        session.owner.ownsListener(ports.api) &&
        session.owner.ownsListener(ports.web) &&
        session.owner.ownsListener(ports.insights);
    while (!session._exited) {
      if (stopRequested?.call() == true) throw const DemoStartCancelled();
      final remaining = startupLimit - clock.elapsed;
      if (remaining <= Duration.zero) {
        throw StateError('Server readiness expired');
      }
      if (ownsListeners()) {
        int? status;
        try {
          status = await session.http
              .status(session.api.resolve('/startupz'))
              .timeout(remaining);
        } on http.ClientException {
          // A bound listener can still close before accepting health probes.
        }
        if (status == HttpStatus.ok && !session._exited) {
          if (stopRequested?.call() == true) throw const DemoStartCancelled();
          beforeConsoleProbe?.call();
          await session._verifyConsoleAsset().timeout(
            startupLimit - clock.elapsed,
          );
          if (stopRequested?.call() == true) throw const DemoStartCancelled();
          if (!session._exited && ownsListeners()) return true;
          throw StateError('The server lost its listeners during readiness');
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    return false;
  }

  Map<String, String> get _toolchain => {
    for (final entry in _parentEnvironment.entries)
      if (_toolchainEnvironment.contains(entry.key)) entry.key: entry.value,
  };

  List<String> _dartArgs(String entry, List<String> args) => [
    '--packages=${p.join(_serverRoot.absolute.path, '..', '.dart_tool', 'package_config.json')}',
    p.join(_serverRoot.absolute.path, 'tool', 'demo', entry),
    ...args,
  ];

  /// Starts an attempt using only the supplied run-owned Correlia inputs.
  ///
  /// This does not claim readiness. Later phases may reuse the cluster only
  /// after [verifyStopped] has proved the exact attempt no longer owns it.
  Future<DemoChild> launch(
    String name,
    DemoPorts ports,
    ProcessRole role, {
    Directory? consoleDirectory,
    File? ingestConfig,
    File? secretKey,
    File? secretImport,
    Directory? pluginDirectory,
    Duration startupTimeout = _startupLimit,
    int? mailPort,
  }) async {
    if (_attempt != null) {
      throw StateError('The previous demo server has no verified stop');
    }
    _attempt = (name: name, ports: ports, child: null);
    final directory = _run.directory;
    final config = Directory(p.join(directory.path, 'config'));
    if (!_prepared) {
      config.createSync();
      for (final name in ['migrations', 'schema']) {
        final source = Directory(p.join(_serverRoot.absolute.path, name));
        Link(p.join(directory.path, name)).createSync(source.path);
      }
      final random = Random.secure();
      String secret() =>
          base64UrlEncode(List.generate(32, (_) => random.nextInt(256)));
      _writeJson(config, 'passwords.yaml', {
        'development': {
          'database': secret(),
          'serviceSecret': secret(),
          'emailSecretHashPepper': secret(),
          'serverSideSessionKeyHashPepper': secret(),
        },
      });
      _prepared = true;
    }
    _writeJson(config, 'development.yaml', {
      'apiServer': _address(ports.api),
      'webServer': _address(ports.web),
      'insightsServer': {
        ..._address(ports.insights),
        'enableDatabaseAccess': false,
      },
      'database': {
        'host': 'localhost',
        // Serverpod requires this field, then replaces it with the embedded
        // cluster's own Unix socket port before opening its database pool.
        'port': 8090,
        'name': 'correlia',
        'user': 'postgres',
        'dataPath': 'pgdata',
      },
      'maxRequestSize': 2621440,
      'authCookie': {'secure': false},
      'allowedOrigins': [
        'http://localhost:${ports.web}',
        'http://127.0.0.1:${ports.web}',
      ],
      'redis': {'enabled': false},
      'sessionLogs': {'persistentEnabled': false, 'consoleEnabled': false},
    });
    final child = await _run.launch(
      name,
      DemoLaunchMode.server,
      Platform.resolvedExecutable,
      _dartArgs('server_entry.dart', [
        ..._run.serverArguments(name),
        '${ports.api}',
        '${ports.web}',
        '${ports.insights}',
        '--process-role=${role.name}',
      ]),
      workingDirectory: directory,
      startupTimeout: startupTimeout,
      environment: {
        ..._toolchain,
        'CORRELIA_EXIT_ON_STDIN_CLOSE': '1',
        if (consoleDirectory != null)
          'CORRELIA_DEMO_CONSOLE_DIR': consoleDirectory.absolute.path,
        if (ingestConfig != null)
          'CORRELIA_INGEST_CONFIG': ingestConfig.absolute.path,
        if (secretKey != null)
          'CORRELIA_SECRET_KEY_FILE': secretKey.absolute.path,
        if (secretImport != null)
          'CORRELIA_INGEST_SECRETS': secretImport.absolute.path,
        if (pluginDirectory != null)
          'CORRELIA_PLUGIN_DIR': pluginDirectory.absolute.path,
        if (mailPort != null) ...{
          'CORRELIA_SMTP_PORT': '$mailPort',
          'CORRELIA_SMTP_SENDER': 'correlia@example.test',
        },
      },
    );
    _attempt = (name: name, ports: ports, child: child);
    return child;
  }

  /// Validates a stopped attempt and permits the next phase to reuse its data.
  Future<({bool clean, int? bindPort, bool intentional})> verifyStopped(
    String name,
    DemoChild child,
  ) async {
    final active = _attempt;
    if (active == null || active.name != name || active.child != child) {
      throw StateError('No matching demo server attempt to verify');
    }
    final (:api, :web, :insights) = active.ports;
    final status = await _run.verifyServerStop(name, child, [
      api,
      web,
      insights,
    ]);
    _attempt = null;
    return status;
  }
}

/// An API and console reached over the verified socket of one ready attempt.
final class DemoServerSession {
  DemoServerSession._(
    this._server,
    this._name,
    this.child,
    this.owner,
    this.api,
    this.web,
    Duration? httpLimit,
  ) : http = httpLimit == null
          ? OwnedHttpClient(owner, {api, web})
          : OwnedHttpClient(owner, {api, web}, timeout: httpLimit) {
    rpc = Client(
      '$api',
      httpClientOverride: http,
      connectionTimeout: httpLimit,
    );
    unawaited(
      child.exited.then((_) {
        _exited = true;
        _closeClient();
      }),
    );
  }

  final DemoServer _server;

  /// The run whose files this server uses.
  DemoRun get run => _server._run;

  final String _name;
  bool _exited = false;
  bool _clientClosed = false;
  Future<int>? _stop;

  /// The managed process and its per-attempt diagnostics.
  final DemoChild child;

  /// The exact Serverpod VM, not the supervising launcher.
  final LinuxProcess owner;

  /// The API origin, with a trailing slash for generated clients.
  final Uri api;

  /// The verified web origin.
  final Uri web;

  /// The URL an operator opens, including from Windows when running in WSL.
  Uri get consoleUrl => _browserOrigin(web.port);

  /// Transport for ready-server HTTP calls.
  final OwnedHttpClient http;

  /// Client for generated Serverpod RPCs on the same verified transport. The
  /// runner signs it in.
  late final Client rpc;

  /// Confirms the runtime asset served by the owned web process names this API.
  Future<void> _verifyConsoleAsset() async {
    final asset = await http.get(web.resolve(_consoleConfigPath));
    final Object? document;
    try {
      document = jsonDecode(asset.body);
    } on FormatException {
      throw StateError('The served console asset is not valid JSON');
    }
    final browserApi = _browserOrigin(api.port);
    if (asset.statusCode != HttpStatus.ok ||
        document is! Map<String, Object?> ||
        document.length != 1 ||
        document['apiUrl'] != '$browserApi') {
      throw StateError(
        'The served console asset does not identify $browserApi',
      );
    }
  }

  /// Starts the normal simulator command with a private owned connection and
  /// the session of [rpc].
  Future<DemoChild> launchSimulator(
    String name,
    List<String> arguments,
  ) async => _server._run.launch(
    name,
    DemoLaunchMode.guard,
    Platform.resolvedExecutable,
    _server._dartArgs('simulator_entry.dart', [
      '${owner.pid}',
      '${owner.started}',
      '$api',
      '--server',
      '$api',
      ...arguments,
    ]),
    environment: {
      ..._server._toolchain,
      demoSessionVariable: ?await rpc.authKeyProvider?.authHeaderValue,
    },
  );

  /// Closes stdin once and requires shutdown evidence for this attempt.
  ///
  /// Check-mode phases also require the server to acknowledge the stop command.
  Future<int> stop({bool requireIntentional = false}) =>
      _stop ??= _stopOwned(requireIntentional);

  Future<int> _stopOwned(bool requireIntentional) async {
    _closeClient();
    final int code;
    try {
      if (requireIntentional) await child.requestIntentionalStop();
    } finally {
      code = await child.stop();
    }
    final proof = await _server.verifyStopped(_name, child);
    if (!proof.clean) {
      throw StateError('Ready server $_name lacks its clean receipt');
    }
    if (requireIntentional && !proof.intentional) {
      throw StateError(
        'Ready server $_name lacks its intentional stop receipt',
      );
    }
    return code;
  }

  void _closeClient() {
    if (_clientClosed) return;
    _clientClosed = true;
    rpc.close();
    http.close();
  }
}

Uri _origin(int port) => Uri.http('127.0.0.1:$port', '/');

// Keep browser name resolution separate from the runner's verified transport.
Uri _browserOrigin(int port) => Uri.http('localhost:$port', '/');

Future<DemoPorts> _ephemeralPorts() async {
  final listeners = <ServerSocket>[];
  try {
    for (var index = 0; index < 3; index++) {
      listeners.add(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));
    }
    return (
      api: listeners[0].port,
      web: listeners[1].port,
      insights: listeners[2].port,
    );
  } finally {
    await Future.wait(listeners.map((socket) => socket.close()));
  }
}

Map<String, Object> _address(int port) => {
  'port': port,
  'publicScheme': 'http',
  'publicHost': '127.0.0.1',
  'publicPort': port,
};

void _writeJson(Directory directory, String file, Object value) {
  File(
    p.join(directory.path, file),
  ).writeAsStringSync(jsonEncode(value), flush: true);
}
