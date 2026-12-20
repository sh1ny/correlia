import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

import 'mail_sink.dart';
import 'owned_http.dart';
import 'run_directory.dart';

/// The three distinct TCP listeners of one Serverpod attempt.
typedef DemoPorts = ({int api, int web, int insights});

const _interactivePorts = (api: 8080, web: 8082, insights: 8081);
const _startupLimit = Duration(seconds: 60);
const _consoleConfigPath = 'assets/assets/config.json';

/// The address the demo claims its first admin with.
const demoAdminAddress = 'admin@demo.invalid';

/// The session the demo keeps after it claimed its first admin (D26).
///
/// It is sent only by [DemoServerSession.rpc], whose transport connects
/// only to sockets the run's own server accepted.
typedef DemoCredential = ({String cookie, String handle});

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
  int? _webPort;

  /// The run's mail sink; when set, every server mails its codes there.
  DemoMailSink? mailSink;

  /// The first admin's session, once [claimFirstAdmin] has run.
  DemoCredential? credential;

  /// The run's one console origin, fixed by the first phase's web port.
  String get consoleOrigin {
    final port = _webPort;
    if (port == null) throw StateError('No demo phase has started');
    return 'http://localhost:$port';
  }

  static const _toolchainEnvironment = {
    'HOME',
    'PATH',
    'LANG',
    'LC_ALL',
    'LC_CTYPE',
    'XDG_CACHE_HOME',
    'XDG_DATA_HOME',
  };

  /// Starts one phase and checks ownership, the served asset and the real RPC.
  ///
  /// Check mode may retry a proved pre-ready bind rollback within one phase
  /// deadline. Interactive mode always uses the same fixed ports.
  Future<DemoServerSession> startReady(
    String phase,
    ProcessRole role, {
    required Directory consoleDirectory,
    required bool checkMode,
    File? ingestConfig,
    File? secretKey,
    File? operatorCredentials,
    File? secretImport,
    Directory? pluginDirectory,
    bool Function()? stopRequested,
    @visibleForTesting Future<DemoPorts> Function()? pickPortsForTest,
    @visibleForTesting String? Function(String served)? servedAssetForTest,
  }) async {
    final clock = Stopwatch()..start();
    final attempts = checkMode ? 3 : 1;
    final lostPorts = <int>[];
    for (var attempt = 1; attempt <= attempts; attempt++) {
      if (stopRequested?.call() == true) throw const DemoStartCancelled();
      final remaining = _startupLimit - clock.elapsed;
      if (remaining <= Duration.zero) break;
      final ports = checkMode
          ? await _keptWeb(
              (pickPortsForTest ?? _ephemeralPorts),
            ).timeout(remaining)
          : _interactivePorts;
      _webPort ??= ports.web;
      if (stopRequested?.call() == true) throw const DemoStartCancelled();
      final name = '$phase-a$attempt';
      final api = _origin(ports.api);
      final child = await launch(
        name,
        ports,
        role,
        consoleDirectory: consoleDirectory,
        ingestConfig: ingestConfig,
        secretKey: secretKey,
        secretImport: secretImport,
        pluginDirectory: pluginDirectory,
        startupTimeout: _startupLimit - clock.elapsed,
        operatorCredentials: operatorCredentials,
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
      );
      try {
        if (await _waitReady(
          session,
          ports,
          clock,
          stopRequested,
          servedAssetForTest,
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
        // A new web port would need a new console origin, which ends the
        // session the run keeps (D26): the phase fails instead. The
        // interactive demo's ports are all fixed, so it names the port.
        if (checkMode && port == _webPort) {
          throw StateError(
            'Demo server $name lost its web port $port; the run keeps one '
            'console origin, so it does not choose another',
          );
        }
        if (checkMode) continue;
        throw StateError('The fixed demo port $port is already in use');
      }
      throw await _startupFailure(name, child, await child.exited);
    }
    throw StateError(
      'Demo server $phase did not reach readiness; lost ports: $lostPorts',
    );
  }

  /// Fresh api and insights ports from [pick], with the run's kept web
  /// port once the first phase chose it.
  Future<DemoPorts> _keptWeb(Future<DemoPorts> Function() pick) async {
    final web = _webPort;
    for (var tries = 0; tries < 8; tries++) {
      final ports = await pick();
      if (web == null) return ports;
      if (ports.api != web && ports.insights != web) {
        return (api: ports.api, web: web, insights: ports.insights);
      }
    }
    throw StateError('No fresh demo ports apart from the web port $web');
  }

  /// Claims the first admin of [session]'s fresh installation and keeps
  /// its session (D26).
  ///
  /// The token comes from the token command run against the run's own
  /// data path; the code from the run's [mailSink]. Neither is printed.
  Future<void> claimFirstAdmin(
    DemoServerSession session, {
    @visibleForTesting Future<void> Function(String step)? beforeStepForTest,
  }) async {
    final sink = mailSink;
    if (sink == null) throw StateError('The demo has no mail sink');
    final token = await _firstAdminToken();
    final before = sink.mails.length;
    await beforeStepForTest?.call('requestCode');
    await session.rpc.firstAdmin.requestCode(token, demoAdminAddress);
    final code = await sink.codeFor(demoAdminAddress, after: before);
    await beforeStepForTest?.call('enterCode');
    final person = await session.rpc.firstAdmin.enterCode(
      token,
      demoAdminAddress,
      code,
    );
    final cookie = session._signedIn.lastSessionCookie;
    if (cookie == null) {
      throw StateError('The first-admin sign-in set no session cookie');
    }
    credential = (cookie: cookie, handle: person.sessionHandle);
    await beforeStepForTest?.call('read');
  }

  Future<String> _firstAdminToken() async {
    final result = await Process.run(
      Platform.resolvedExecutable,
      _dartArgsFor(p.join(_serverRoot.absolute.path, 'bin', 'main.dart'), [
        'access',
        'first-admin-token',
        '--mode',
        'development',
      ]),
      workingDirectory: _run.directory.path,
      environment: {
        for (final entry in _parentEnvironment.entries)
          if (_toolchainEnvironment.contains(entry.key)) entry.key: entry.value,
        'SERVERPOD_ALLOWED_ORIGINS': consoleOrigin,
      },
      includeParentEnvironment: false,
    ).timeout(_startupLimit);
    final token = RegExp(
      r'First-admin token: (\S+)',
    ).firstMatch('${result.stdout}')?.group(1);
    if (result.exitCode != 0 || token == null) {
      // Its output can hold the token: report only the status.
      throw StateError(
        'The first-admin token command exited ${result.exitCode}',
      );
    }
    return token;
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

  Future<bool> _waitReady(
    DemoServerSession session,
    DemoPorts ports,
    Stopwatch clock,
    bool Function()? stopRequested,
    String? Function(String served)? servedAsset,
  ) async {
    bool ownsListeners() =>
        session.owner.ownsListener(ports.api) &&
        session.owner.ownsListener(ports.web) &&
        session.owner.ownsListener(ports.insights);
    while (!session._exited) {
      if (stopRequested?.call() == true) throw const DemoStartCancelled();
      final remaining = _startupLimit - clock.elapsed;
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
          await session
              ._verifyConsoleAsset(servedAsset)
              .timeout(
                _startupLimit - clock.elapsed,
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

  List<String> _dartArgs(String entry, List<String> args) => _dartArgsFor(
    p.join(_serverRoot.absolute.path, 'tool', 'demo', entry),
    args,
  );

  List<String> _dartArgsFor(String script, List<String> args) => [
    '--packages=${p.join(_serverRoot.absolute.path, '..', '.dart_tool', 'package_config.json')}',
    script,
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
    File? operatorCredentials,
  }) async {
    if (_attempt != null) {
      throw StateError('The previous demo server has no verified stop');
    }
    _attempt = (name: name, ports: ports, child: null);
    _webPort ??= ports.web;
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
        'development': {'database': secret(), 'serviceSecret': secret()},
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
      'redis': {'enabled': false},
      'sessionLogs': {'persistentEnabled': false, 'consoleEnabled': false},
      // The demo claims its first admin itself (D26).
      'firstAdmin': {'printTokenAtStart': false},
      if (mailSink case final DemoMailSink sink)
        'signInMail': {
          'host': '127.0.0.1',
          'port': sink.smtpPort,
          'sender': 'correlia@demo.invalid',
          'security': 'none',
        },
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
        for (final entry in _parentEnvironment.entries)
          if (_toolchainEnvironment.contains(entry.key)) entry.key: entry.value,
        'CORRELIA_EXIT_ON_STDIN_CLOSE': '1',
        // The run's one console origin (D14, D26); the server answers the
        // console's config.json from it.
        'SERVERPOD_ALLOWED_ORIGINS': consoleOrigin,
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
        if (operatorCredentials != null)
          'CORRELIA_DEAD_LETTER_CREDENTIALS_FILE':
              operatorCredentials.absolute.path,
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
  ) : http = OwnedHttpClient(owner, {api, web}) {
    _signedIn = _SessionClient(http, _server);
    rpc = Client('$api', httpClientOverride: _signedIn);
    unawaited(
      child.exited.then((_) {
        _exited = true;
        _closeClient();
      }),
    );
  }

  final DemoServer _server;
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

  /// Client for generated Serverpod RPCs on the same verified transport.
  ///
  /// It sends the console origin, and the run's session once claimed.
  late final Client rpc;
  late final _SessionClient _signedIn;

  /// Confirms the runtime asset served by the owned web process names this API.
  ///
  /// [served], in tests, replaces the body that arrived; null stands for
  /// an asset that is missing.
  Future<void> _verifyConsoleAsset(String? Function(String)? served) async {
    final asset = await http.get(web.resolve(_consoleConfigPath));
    final body = served == null ? asset.body : served(asset.body);
    final status = body == null ? HttpStatus.notFound : asset.statusCode;
    final Object? document;
    try {
      document = jsonDecode(body ?? '{}');
    } on FormatException {
      throw StateError('The served console asset is not valid JSON');
    }
    final browserApi = _browserOrigin(api.port);
    if (status != HttpStatus.ok ||
        document is! Map<String, Object?> ||
        document.length != 1 ||
        document['apiUrl'] != '$browserApi') {
      throw StateError(
        'The served console asset does not identify $browserApi',
      );
    }
  }

  /// Starts the normal simulator command with a private owned connection.
  Future<DemoChild> launchSimulator(String name, List<String> arguments) =>
      _server._run.launch(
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

/// Adds the console origin and the run's session to each RPC on the
/// verified [_owned] transport, and keeps the last session cookie set.
final class _SessionClient extends http.BaseClient {
  _SessionClient(this._owned, this._server);

  final OwnedHttpClient _owned;
  final DemoServer _server;

  /// The `name=value` of the last session cookie a response set.
  String? lastSessionCookie;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.headers['origin'] = _server.consoleOrigin;
    if (_server.credential case (:final cookie, :final handle)) {
      // Serverpod reads the session cookie only under its cookie mode
      // marker, which the console's client sends too.
      request.headers['x-serverpod-auth-mode'] = 'cookie';
      request.headers['cookie'] = cookie;
      request.headers['correlia-session'] = handle;
    }
    final response = await _owned.send(request);
    final set = response.headers['set-cookie'];
    if (set != null && set.isNotEmpty) {
      final pair = set.split(';').first.trim();
      if (pair.contains('=') && !pair.endsWith('=')) lastSessionCookie = pair;
    }
    return response;
  }

  @override
  void close() => _owned.close();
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
  'publicHost': 'localhost',
  'publicPort': port,
};

void _writeJson(Directory directory, String file, Object value) {
  File(
    p.join(directory.path, file),
  ).writeAsStringSync(jsonEncode(value), flush: true);
}
