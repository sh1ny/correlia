import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';

import '../access/access_check.dart';
import '../access/access_grant.dart';
import '../access/access_rules.dart';
import '../generated/protocol.dart';
import '../incident/incident_operator_repository.dart'
    show OperatorReceiptProbe;
import '../incident/incident_writer.dart' show IncidentOperatorProbe;
import '../ingest/admission.dart' show constantTimeDigestEquals;
import '../ingest/bootstrap.dart' show readBootstrapFile;
import '../runtime/process_options.dart';
import '../runtime/subsystem.dart';
import '../secrets/secret_store.dart';

/// Credentials for the independent queue and incident operator scopes.
final class OperatorRuntime extends Subsystem {
  OperatorRuntime(
    this.pod, {
    required this.path,
    required this.incidentPath,
    required this.ready,
    required this.secretStore,
    this.afterIncidentWriteGateForTest,
  });

  static final _instances = Expando<OperatorRuntime>();
  static final _machineId = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
  static final _digest = RegExp(r'^[0-9a-f]{64}$');
  static final _bearer = RegExp(
    r'^Bearer ([a-zA-Z0-9_-]{43})$',
    caseSensitive: false,
  );

  final Serverpod pod;
  final String? path;
  final String? incidentPath;
  final bool Function() ready;
  final SecretStore? Function() secretStore;

  /// A one-shot barrier at the transaction's last write, only set in tests.
  String? afterIncidentWriteGateForTest;

  /// A test probe at a lock-plan boundary, not configured by runtime startup.
  IncidentOperatorProbe? incidentPhaseForTest;

  /// Extends the hang guard for coordination between deterministic test actors.
  Duration? incidentBudgetForTest;

  /// Supplies the elapsed request time for deterministic expiry tests.
  Duration? Function()? incidentElapsedForTest;

  /// A test probe on each receipt path of an incident action.
  OperatorReceiptProbe? receiptProbeForTest;

  Map<String, String> _queueCredentials = const {};
  Map<String, String> _incidentCredentials = const {};

  @override
  String get name => 'dead-letter-operators';

  @override
  Set<ProcessRole> get roles => const {ProcessRole.api, ProcessRole.all};

  @override
  Future<void> start() async {
    final queue = await _read(path, 'dead-letter');
    final incident = await _read(incidentPath, 'incident');
    final queueDigests = queue.values.toSet();
    if (incident.values.any(queueDigests.contains)) {
      throw const FormatException('incident operator scopes overlap');
    }
    _queueCredentials = queue;
    _incidentCredentials = incident;
    _instances[pod] = this;
  }

  static Future<Map<String, String>> _read(String? path, String scope) async {
    if (path case final file?) {
      try {
        final text = utf8.decode(
          await readBootstrapFile(
            file,
            'operator',
            cap: 4096,
            private: true,
          ),
        );
        final value = jsonDecode(text);
        if (value is! Map<String, Object?> ||
            value.isEmpty ||
            value.length > 8) {
          throw const FormatException();
        }
        final credentials = <String, String>{};
        final digests = <String>{};
        for (final MapEntry(:key, :value) in value.entries) {
          if (_machineId.firstMatch(key)?.end != key.length ||
              value is! String ||
              value.length != 64 ||
              !_digest.hasMatch(value) ||
              !digests.add(value)) {
            throw const FormatException();
          }
          credentials[key] = value;
        }
        // These flat fields cannot contain a colon. Any extra separator in
        // the original object belongs to a member jsonDecode collapsed.
        var remaining = credentials.length;
        for (
          var colon = text.indexOf(':');
          colon >= 0;
          colon = text.indexOf(':', colon + 1)
        ) {
          if (--remaining < 0) throw const FormatException();
        }
        return credentials;
      } catch (_) {
        throw FormatException('$scope operator file invalid');
      }
    }
    return const {};
  }

  @override
  Future<void> stop() async {
    _instances[pod] = null;
    _queueCredentials = const {};
    _incidentCredentials = const {};
  }

  static Uint8List? _decodeBearer(String token) {
    try {
      return base64Url.decode('$token=');
    } on FormatException {
      // Decoder failures can include the supplied credential.
      return null;
    }
  }

  /// Refuses incident calls without one well-formed bearer header, for a
  /// server built without the access runtime, such as a database test's.
  static void mountIncidentHeaderGuard(Serverpod pod) {
    pod.server.addMiddleware(
      (next) => (request) {
        if (request.method != Method.options &&
            request.url.pathSegments.firstOrNull == 'incidentOperator' &&
            _bearerToken(request.headers['authorization']) == null) {
          return Response.badRequest(
            body: Body.fromString(
              pod.serializationManager.encodeWithTypeForProtocol(
                IncidentOperatorException(code: 'operator_access_denied'),
              ),
              mimeType: MimeType.json,
            ),
          );
        }
        return next(request);
      },
    );
  }

  /// Whether [headers] hold exactly one well-formed bearer header, or none.
  ///
  /// The access middleware refuses any other `Authorization` on
  /// `incidentOperator` paths before the framework's auth decoder (D19).
  static bool incidentHeaderAllowed(Iterable<String>? headers) =>
      headers == null || headers.isEmpty || _bearerToken(headers) != null;

  /// The machine whose credential [token] is, on [pod]'s ready runtime.
  ///
  /// Null for an unknown or malformed token, no credential file, or before
  /// startup.
  static MachineCaller? resolveMachine(Serverpod pod, String token) {
    final runtime = _instances[pod];
    if (runtime == null || !runtime.ready()) return null;
    if (_fromToken(token, runtime._incidentCredentials) case final name?) {
      return MachineCaller(name, MachineScope.incident);
    }
    if (_fromToken(token, runtime._queueCredentials) case final name?) {
      return MachineCaller(name, MachineScope.deadLetter);
    }
    return null;
  }

  static String? _bearerToken(Iterable<String>? headers) {
    if (headers == null) return null;
    final values = headers.iterator;
    if (!values.moveNext()) return null;
    final header = values.current;
    if (values.moveNext()) return null;
    final match = header.length == 50 ? _bearer.firstMatch(header) : null;
    return match != null && match.end == header.length ? match[1] : null;
  }

  /// Returns the queue actor the access step allowed.
  ///
  /// A call that did not pass the guarded dispatch, such as a test that
  /// builds the endpoints directly, is judged from its header as before.
  static (String, SecretStore?) authorize(Session session) {
    final runtime = _instances[session.serverpod];
    if (runtime != null && runtime.ready()) {
      final actor = switch (AccessGrant.of(session)) {
        AccessGrant(
          caller: MachineCaller(:final name, scope: MachineScope.deadLetter),
        ) =>
          name,
        AccessGrant() => null,
        null => _actor(session, runtime._queueCredentials),
      };
      if (actor != null) return (actor, runtime.secretStore());
    }
    throw QueueOperatorException(code: 'operator_access_denied');
  }

  /// Returns the incident actor the access step allowed, the role-owned
  /// runtime and the call's scope: the machine's name, or `person:<id>` for
  /// a person (D19).
  static (String, OperatorRuntime, ResourceScope) authorizeIncident(
    Session session,
  ) {
    final runtime = _instances[session.serverpod];
    if (runtime != null && runtime.ready()) {
      final actor = switch (AccessGrant.of(session)) {
        AccessGrant(
          caller: MachineCaller(:final name, scope: MachineScope.incident),
        ) =>
          name,
        AccessGrant(caller: final PersonCaller person) => person.actorReference,
        AccessGrant() => null,
        null => _actor(session, runtime._incidentCredentials),
      };
      if (actor != null) return (actor, runtime, scopeOf(session));
    }
    throw IncidentOperatorException(code: 'operator_access_denied');
  }

  static String? _actor(Session session, Map<String, String> credentials) {
    final token = _bearerToken(session.request?.headers['authorization']);
    return token == null ? null : _fromToken(token, credentials);
  }

  static String? _fromToken(String token, Map<String, String> credentials) {
    if (credentials.isEmpty || token.length != 43) return null;
    final bytes = _decodeBearer(token);
    if (bytes == null || base64Url.encode(bytes) != '$token=') return null;
    final digest = sha256.convert(bytes).toString();
    String? actor;
    for (final MapEntry(:key, :value) in credentials.entries) {
      if (constantTimeDigestEquals(value, digest)) actor = key;
    }
    return actor;
  }
}
