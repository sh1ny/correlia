/// The guarded dispatch: every RPC and stream method passes the access
/// steps of D10 before its body runs (D9).
library;

import 'dart:async';
import 'dart:io';

import 'package:serverpod/serverpod.dart';

import '../console/console_access_policy.dart';
import '../generated/protocol.dart';
import '../pipeline/operator_runtime.dart';
import '../runtime/process_options.dart';
import 'access_check.dart';
import 'access_grant.dart';
import 'access_pipeline.dart';
import 'access_rules.dart';
import 'session_lookup.dart';
import 'session_secret.dart';
import 'session_watch.dart';

/// The header a test-mode server with test hooks sets on every RPC answer,
/// naming the last access stage the call reached.
const accessStageHeader = 'correlia-test-access-stage';

/// The header a test-mode server with test hooks sets on every RPC answer,
/// naming what the access step read.
const accessLookupHeader = 'correlia-test-access-lookup';

/// The header that names the session handle the console expects.
const sessionHeader = 'correlia-session';

/// What the access steps decided for one request, for the middleware.
final class _AccessMark {
  String stage = 'decode';

  /// Whether the request's `Authorization` header was malformed or
  /// repeated; the framework sees a placeholder instead.
  bool malformedAuthorization = false;
  AccessAnswer? answer;
  String lookup = 'none';
}

final _marks = ContextProperty<_AccessMark>('correlia access mark');

/// Makes the RPC on [session] answer HTTP 503 with no body (D31) and
/// returns the exception its method body throws.
AccessUnavailable answerUnavailable(Session session) {
  if (session.request case final request?) {
    _marks[request]?.answer = AccessAnswer.unavailable;
  }
  return AccessUnavailable(reason: AccessUnavailableReason.busy);
}

/// The access steps of one api, all or worker process.
final class AccessRuntime {
  /// The access steps for a process of [role] in [runMode].
  AccessRuntime({
    required this.role,
    required this.runMode,
    required this.ready,
    required this.log,
    this.environment = const {},
  }) : testHooks =
           runMode == 'test' &&
           const bool.fromEnvironment('correlia.testHooks');

  /// This process's role.
  final ProcessRole role;

  /// The Serverpod run mode.
  final String runMode;

  /// Whether startup finished.
  final bool Function() ready;

  /// Writes one line to the process log.
  final void Function(String line) log;

  /// Whether the test hooks are on: test run mode and the build flag.
  final bool testHooks;

  /// The process environment, read only for the test hooks.
  final Map<String, String> environment;
  final _unknownRoles = <int>{};
  late final Serverpod _pod;

  /// The watch of this process's open streams, when it serves them.
  SessionWatch? watch;

  /// This api or all process's console origin, which every session lookup
  /// compares with the recorded one (D29).
  String? consoleOrigin;

  /// Told when a lookup finds the recorded origin differs.
  void Function(String? recorded)? onOriginMismatch;

  String? _hook(String name) => testHooks ? environment[name] : null;

  /// Whether the unlisted probe methods are registered (test hook).
  bool get unlistedProbes => _hook('CORRELIA_TEST_UNLISTED_METHODS') == '1';

  /// Connects the runtime to [pod] and mounts the access middleware.
  void attach(Serverpod pod) {
    _pod = pod;
    pod.server.addMiddleware(_middleware);
    if (pod.config.webServer != null) {
      pod.webServer.addMiddleware(_webMiddleware, '/');
    }
    if (role != ProcessRole.worker) {
      watch = SessionWatch(
        openSession: () => pod.createSession(enableLogging: false),
        rules: rule,
      )..start(pod);
    }
  }

  /// Stops the stream checks.
  void detach() => watch?.stop(_pod);

  /// The rule in force for [method]: the access table, unless the rules
  /// test hook names another one.
  AccessRule? rule(String method) {
    if (_hook('CORRELIA_TEST_ACCESS_RULES') case final path?) {
      try {
        for (final line in File(path).readAsLinesSync()) {
          final at = line.indexOf('=');
          if (at > 0 && line.substring(0, at).trim() == method) {
            return parseRuleName(line.substring(at + 1).trim());
          }
        }
      } on FileSystemException {
        // The table applies while the file cannot be read.
      }
    }
    return methodAccess[method];
  }

  Handler _middleware(Handler next) => (request) async {
    if (request.method == Method.options) return next(request);
    final mark = _AccessMark();
    _marks[request] = mark;
    final filtered = _filter(request);
    Result response;
    final shape = filtered == null ? _shape(request) : null;
    if (filtered != null) {
      mark.stage = 'filter';
      log('access refused: filter reason=$filtered');
      response = Response(HttpStatus.forbidden);
    } else if (shape != null) {
      mark.stage = 'filter';
      log('access refused: filter reason=${shape.reason}');
      response = Response(shape.status);
    } else if (request.url.pathSegments.firstOrNull == 'incidentOperator' &&
        !OperatorRuntime.incidentHeaderAllowed(
          request.headers['authorization'],
        )) {
      mark.stage = 'incident-header';
      log('access refused: incidentOperator reason=authorization_header');
      response = Response.badRequest(
        body: Body.fromString(
          _pod.serializationManager.encodeWithTypeForProtocol(
            IncidentOperatorException(code: 'operator_access_denied'),
          ),
          mimeType: MimeType.json,
        ),
      );
    } else {
      // A worker skips the origin list (D14) and reads no session, so the
      // framework's own origin guards must not judge it either.
      // A malformed or repeated `Authorization` header is judged by the
      // access steps in their order (D10), not by the framework's decoder,
      // which would answer 400 before dispatch; it sees a placeholder.
      final authorization = request.headers['authorization'];
      mark.malformedAuthorization =
          authorization != null &&
          authorization.isNotEmpty &&
          _authorization(authorization) is! BearerAuthorization;
      final forwarded =
          role == ProcessRole.worker || mark.malformedAuthorization
          ? request.copyWith(
              headers: request.headers.transform((headers) {
                if (role == ProcessRole.worker) headers.remove('origin');
                if (mark.malformedAuthorization) {
                  headers['authorization'] = const ['Bearer AAAA'];
                }
              }),
            )
          : request;
      final Result answer;
      try {
        answer = await next(forwarded);
      } on Object catch (error) {
        // Dispatch exceptions pass this middleware on their way to the
        // framework's error answer; access refusals are answered here.
        response = switch ((mark.answer, error)) {
          (AccessAnswer.unavailable, _) => Response(
            HttpStatus.serviceUnavailable,
          ),
          (AccessAnswer.notFound, _) => Response(HttpStatus.notFound),
          (AccessAnswer.unauthorized, _) => Response(HttpStatus.unauthorized),
          (AccessAnswer.forbidden, _) => Response(HttpStatus.forbidden),
          (_, EndpointNotFoundException()) => Response(HttpStatus.notFound),
          (_, NotAuthorizedException(:final reason)) => Response(
            reason == AuthenticationFailureReason.unauthenticated
                ? HttpStatus.unauthorized
                : HttpStatus.forbidden,
          ),
          // The framework's decode answers name no input value.
          (
            _,
            MethodNotFoundException() ||
                InvalidEndpointMethodTypeException() ||
                InvalidParametersException(),
          ) =>
            Response.badRequest(
              body: Body.fromString(
                (error as EndpointDispatchException).message,
              ),
            ),
          (_, final SerializableException typed) => Response.badRequest(
            body: Body.fromString(
              _pod.serializationManager.encodeWithTypeForProtocol(typed),
              mimeType: MimeType.json,
            ),
          ),
          _ => throw error,
        };
        return _testHeaders(response, mark);
      }
      if (answer is! Response) return answer;
      response = switch (mark.answer) {
        AccessAnswer.unavailable => Response(
          HttpStatus.serviceUnavailable,
          headers: answer.headers,
        ),
        AccessAnswer.notFound => Response(
          HttpStatus.notFound,
          headers: answer.headers,
        ),
        _ => answer,
      };
    }
    return _testHeaders(response, mark);
  };

  /// The web server's filter (D14): every request names a loopback host.
  /// Pages, assets and webhooks need no `Origin`, and nothing here reads
  /// the cookie.
  Handler _webMiddleware(Handler next) => (request) async {
    if (request.method == Method.options) return next(request);
    if (ConsoleAccessPolicy.allowedHost(request.headers['host'])) {
      return next(request);
    }
    log('access refused: filter reason=host');
    return _testHeaders(
      Response(HttpStatus.forbidden),
      _AccessMark()..stage = 'filter',
    );
  };

  Result _testHeaders(Result response, _AccessMark mark) {
    if (!testHooks || response is! Response) return response;
    return response.copyWith(
      headers: response.headers.transform((headers) {
        headers[accessStageHeader] = [mark.stage];
        headers[accessLookupHeader] = [mark.lookup];
      }),
    );
  }

  /// The endpoints whose RPC paths the method and query checks cover.
  static final _endpoints = {
    for (final method in methodAccess.keys) method.split('.').first,
    'accessProbe',
  };

  /// Endpoints whose calls carry no query parameter but `method` (D10).
  static const _noQuery = {'signIn', 'firstAdmin', 'people'};

  /// The method and query checks (D10): the empty answer for a [request]
  /// that is not a POST, or that carries a query on an endpoint which
  /// takes none; null when it passes.
  /// The first path segments of the API port's own Serverpod routes.
  static const _serverpodRoutes = {
    'livez',
    'readyz',
    'startupz',
    'v1',
    'serverpod_cloud_storage',
  };

  ({int status, String reason})? _shape(Request request) {
    final endpoint = request.url.pathSegments.firstOrNull;
    if (endpoint == null || _serverpodRoutes.contains(endpoint)) return null;
    if (!_endpoints.contains(endpoint)) {
      // No console page, asset or webhook route lives on the API port;
      // Serverpod would answer a GET there as a malformed call.
      return request.method == Method.post
          ? null
          : (status: HttpStatus.notFound, reason: 'path');
    }
    if (request.method != Method.post) {
      return (status: HttpStatus.methodNotAllowed, reason: 'method');
    }
    if (_noQuery.contains(endpoint) &&
        request.url.queryParameters.keys.any((name) => name != 'method')) {
      return (status: HttpStatus.badRequest, reason: 'query');
    }
    return null;
  }

  /// The Host and Origin filter (D14): the reason it refuses [request], or
  /// null when it passes.
  String? _filter(Request request) {
    if (!ConsoleAccessPolicy.allowedHost(request.headers['host'])) {
      return 'host';
    }
    final origins = request.headers['origin']?.toList() ?? const <String>[];
    // A client may fold repeated headers into one comma-joined line; a
    // serialized origin never holds a comma.
    if (origins.length > 1 || origins.any((o) => o.contains(','))) {
      return 'origin';
    }
    final allowed = _pod.config.allowedOrigins;
    if (origins.isNotEmpty &&
        role != ProcessRole.worker &&
        allowed != null &&
        !allowed.contains(origins.single)) {
      return 'origin';
    }
    final cookieMode =
        request.headers['x-serverpod-auth-mode']?.contains('cookie') ?? false;
    final hasAuthorization =
        request.headers['authorization']?.isNotEmpty ?? false;
    final cookies = request.headers['cookie']?.isNotEmpty ?? false;
    if (origins.isEmpty && !hasAuthorization && (cookieMode || cookies)) {
      return 'origin';
    }
    return null;
  }

  /// Judges one call to [method] on [session].
  ///
  /// [expectedSession] is a stream's expected-session argument; an RPC
  /// carries it in the session header.
  Future<AccessOutcome> judge(
    Session session,
    String method, {
    required bool stream,
    String? expectedSession,
  }) async {
    final request = session.request;
    final Authorization authorization;
    final String? cookieSecret;
    final String? named;
    if (stream) {
      final key = session.authenticationKey;
      final cookie = _cookieValue(request);
      final isCookie = key != null && key == cookie;
      authorization = key == null || isCookie
          ? const NoAuthorization()
          : BearerAuthorization(key);
      cookieSecret = isCookie ? key : null;
      named = expectedSession;
    } else {
      final malformed =
          request != null && _marks[request]?.malformedAuthorization == true;
      authorization = malformed
          ? const MalformedAuthorization()
          : _authorization(request?.headers['authorization']);
      cookieSecret = authorization is NoAuthorization
          ? session.authenticationKey
          : null;
      final values = request?.headers[sessionHeader]?.toList();
      named = switch (values) {
        null || [] => null,
        [final value] => value,
        _ => '',
      };
    }
    final lookup = _hook('CORRELIA_TEST_ACCESS_LOOKUP') == 'fail'
        ? const _FailingLookup()
        : DatabaseSessionLookup(
            session,
            origin: consoleOrigin,
            onOriginMismatch: onOriginMismatch,
          );
    final outcome = await judgeCall(
      CallFacts(
        method: method,
        role: role,
        ready: ready(),
        authorization: authorization,
        cookieSecret: cookieSecret,
        sessionHeader: named,
        localAllowed: ConsoleAccessPolicy.allows(runMode, role, request),
      ),
      lookup: lookup,
      machines: _Machines(_pod),
      check: const RuleAccessCheck(),
      rules: rule,
    );
    final mark = request == null ? null : _marks[request];
    if (mark != null && lookup is DatabaseSessionLookup) {
      mark.lookup = lookup.read;
    }
    switch (outcome) {
      case Proceed():
        mark?.stage = 'method';
      case Refusal(:final answer, :final stage, :final reason, :final personId):
        mark
          ?..stage = stage
          ..answer = answer;
        if (reason == 'unknown_role' &&
            personId != null &&
            _unknownRoles.add(personId)) {
          log('access: unknown role stored for person $personId');
        }
        log('access refused: $method reason=$reason');
    }
    return outcome;
  }

  String? _cookieValue(Request? request) {
    final name = _pod.config.authCookie?.name;
    if (request == null || name == null) return null;
    for (final header in request.headers['cookie'] ?? const <String>[]) {
      for (final part in header.split(';')) {
        final at = part.indexOf('=');
        if (at > 0 && part.substring(0, at).trim() == name) {
          return part.substring(at + 1).trim();
        }
      }
    }
    return null;
  }

  static Authorization _authorization(Iterable<String>? values) {
    final list = values?.toList() ?? const <String>[];
    if (list.isEmpty) return const NoAuthorization();
    if (list.length != 1) return const MalformedAuthorization();
    final match = RegExp(
      r'^Bearer ([A-Za-z0-9._~+/-]+=*)$',
      caseSensitive: false,
    ).firstMatch(list.single);
    return match == null
        ? const MalformedAuthorization()
        : BearerAuthorization(match[1]!);
  }
}

final class _Machines implements MachineCredentials {
  const _Machines(this.pod);

  final Serverpod pod;

  @override
  MachineCaller? resolve(String bearer) =>
      OperatorRuntime.resolveMachine(pod, bearer);
}

/// The lookup test hook: every lookup fails.
final class _FailingLookup implements SessionLookup {
  const _FailingLookup();

  @override
  Future<SessionLookupResult> find(String cookieSecret) async =>
      const LookupFailed('test_lookup_failure');

  @override
  Future<void> touch(FoundSession session) async {}
}

/// The generated endpoints behind the access steps.
///
/// Decoding runs first, as Serverpod does it; then [AccessRuntime.judge].
/// A refusal never reaches the method body.
final class GuardedEndpoints extends EndpointDispatch {
  /// Guards [inner] with [access].
  GuardedEndpoints(this._inner, this._access);

  final EndpointDispatch _inner;
  final AccessRuntime _access;

  @override
  void initializeEndpoints(Server server) {
    _inner.initializeEndpoints(server);
    connectors = _inner.connectors;
    modules = _inner.modules;
    if (_access.unlistedProbes) _addProbes();
  }

  void _addProbes() {
    Future<void> mark(Session session, String name) => session.db.unsafeExecute(
      'INSERT INTO access_probe_marker(name) VALUES (@name)',
      parameters: QueryParameters.named({'name': name}),
    );
    // The probes borrow the incident operator endpoint's settings, which
    // log no sessions; no class of their own may extend Endpoint, because
    // the generator would publish it.
    final probe = connectors['incidentOperator']!.endpoint;
    connectors['accessProbe'] = EndpointConnector(
      name: 'accessProbe',
      endpoint: probe,
      methodConnectors: {
        'unlisted': MethodConnector(
          name: 'unlisted',
          params: const {},
          call: (session, _) => mark(session, 'accessProbe.unlisted'),
        ),
        'unlistedStream': MethodStreamConnector(
          name: 'unlistedStream',
          params: const {},
          streamParams: const {},
          returnType: MethodStreamReturnType.streamType,
          call: (session, _, _) async* {
            await mark(session, 'accessProbe.unlistedStream');
          },
        ),
      },
    );
    connectors['incidentOperator']?.methodConnectors['unlistedProbe'] =
        MethodConnector(
          name: 'unlistedProbe',
          params: const {},
          call: (session, _) => mark(session, 'incidentOperator.unlistedProbe'),
        );
  }

  @override
  Future<MethodCallContext> getMethodCallContext({
    required FutureOr<Session> Function(EndpointConnector connector)
    createSessionCallback,
    required String endpointPath,
    required String methodName,
    required Map<String, dynamic> parameters,
    required SerializationManager serializationManager,
  }) async {
    Session? session;
    final context = await super.getMethodCallContext(
      createSessionCallback: (connector) async =>
          session = await createSessionCallback(connector),
      endpointPath: endpointPath,
      methodName: methodName,
      parameters: parameters,
      serializationManager: serializationManager,
    );
    final method = '$endpointPath.$methodName';
    if (method == 'signIn.signOut' &&
        _access.role != ProcessRole.worker &&
        _access.ready()) {
      _signOutShape(context.arguments);
    }
    final outcome = await _access.judge(session!, method, stream: false);
    switch (outcome) {
      case Proceed(:final caller, :final scope):
        AccessGrant.record(session!, caller, scope);
        return context;
      case Refusal(:final answer):
        throw switch (answer) {
          AccessAnswer.unauthorized ||
          AccessAnswer.unavailable => NotAuthorizedException(
            reason: AuthenticationFailureReason.unauthenticated,
          ),
          AccessAnswer.forbidden => NotAuthorizedException(
            reason: AuthenticationFailureReason.insufficientAccess,
          ),
          AccessAnswer.notFound => EndpointNotFoundException(
            'Endpoint not found',
          ),
          AccessAnswer.operatorDenied =>
            endpointPath == 'deadLetter'
                ? QueueOperatorException(code: 'operator_access_denied')
                : IncidentOperatorException(code: 'operator_access_denied'),
          AccessAnswer.consoleDenied => ConsoleAccessDeniedException(
            message: 'Console access denied',
          ),
        };
    }
  }

  @override
  Future<MethodStreamCallContext> getMethodStreamCallContext({
    required FutureOr<Session> Function(EndpointConnector connector)
    createSessionCallback,
    required String endpointPath,
    required String methodName,
    required Map<String, dynamic> arguments,
    required SerializationManager serializationManager,
    required List<String> requestedInputStreams,
  }) async {
    Session? session;
    final context = await super.getMethodStreamCallContext(
      createSessionCallback: (connector) async =>
          session = await createSessionCallback(connector),
      endpointPath: endpointPath,
      methodName: methodName,
      arguments: arguments,
      serializationManager: serializationManager,
      requestedInputStreams: requestedInputStreams,
    );
    final method = '$endpointPath.$methodName';
    final expected = context.arguments['expectedSession'];
    final outcome = await _access.judge(
      session!,
      method,
      stream: true,
      expectedSession: expected is String ? expected : null,
    );
    switch (outcome) {
      case Proceed(:final caller, :final scope):
        AccessGrant.record(session!, caller, scope);
        return _withStream(context, (session, args, streams) {
          final result = context.method.call(session, args, streams);
          final watch = _access.watch;
          if (caller is! PersonCaller || watch == null || result is! Stream) {
            return result;
          }
          return _watched(result, watch, caller, method);
        });
      case Refusal(answer: AccessAnswer.unavailable, :final stage):
        final reason = stage == 'startup'
            ? AccessUnavailableReason.starting
            : AccessUnavailableReason.busy;
        return _withStream(
          context,
          (_, _, _) => Stream<Object?>.error(AccessUnavailable(reason: reason)),
        );
      case Refusal(answer: AccessAnswer.notFound):
        throw EndpointNotFoundException('Endpoint not found');
      case Refusal(answer: AccessAnswer.unauthorized):
        throw NotAuthorizedException(
          reason: AuthenticationFailureReason.unauthenticated,
        );
      case Refusal():
        throw NotAuthorizedException(
          reason: AuthenticationFailureReason.insufficientAccess,
        );
    }
  }

  static MethodStreamCallContext _withStream(
    MethodStreamCallContext context,
    MethodStream call,
  ) => MethodStreamCallContext(
    method: MethodStreamConnector(
      name: context.method.name,
      params: context.method.params,
      returnType: context.method.returnType,
      streamParams: context.method.streamParams,
      call: call,
    ),
    arguments: context.arguments,
    inputStreams: context.inputStreams,
    endpoint: context.endpoint,
    fullEndpointPath: context.fullEndpointPath,
  );

  static Stream<Object?> _watched(
    Stream<Object?> source,
    SessionWatch watch,
    PersonCaller caller,
    String method,
  ) {
    StreamSubscription<Object?>? subscription;
    WatchedStream? entry;
    late final StreamController<Object?> controller;
    controller = StreamController<Object?>(
      onListen: () {
        entry = watch.register(
          sessionId: caller.sessionId,
          personId: caller.personId,
          method: method,
          end: (reason) {
            if (controller.isClosed) return;
            controller.addError(reason);
            unawaited(controller.close());
            unawaited(subscription?.cancel());
          },
        );
        subscription = source.listen(
          controller.add,
          onError: controller.addError,
          onDone: controller.close,
        );
      },
      onPause: () => subscription?.pause(),
      onResume: () => subscription?.resume(),
      onCancel: () {
        if (entry case final registered?) watch.unregister(registered);
        return subscription?.cancel();
      },
    );
    return controller.stream;
  }

  /// The sign-out arguments' shape check, before any session is read.
  static void _signOutShape(Map<String, dynamic> arguments) {
    final session = arguments['expectedSession'];
    final installation = arguments['expectedInstallation'];
    if (session is! String ||
        parseSessionHandle(session) == null ||
        installation is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(installation)) {
      throw AccessInputException(code: 'invalid_input');
    }
  }
}
