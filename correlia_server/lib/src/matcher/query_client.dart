import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../event/canonical_event.dart';
import '../event/event_timestamp.dart';
import '../event_generated/correlia/event/v1/event_bounds.dart';
import '../ingest/operator_destination.dart';
import '../ingest/tls_socket.dart';
import 'matcher_regex_worker.dart' show MatcherDeadline;
import 'query_template.dart';

/// The normal limit on one instant query, including DNS and the response body.
const defaultQueryDeadline = Duration(seconds: 1);

/// The largest per-action query deadline an operator can request.
const maxQueryDeadline = Duration(seconds: 2);

const _phaseLimit = Duration(seconds: 4);
const _maxQueriesPerPhase = 32;
const _maxConcurrentPerPhase = 4;
const _maxOperations = 16;
const _maxDns = 16;
const _maxResponseBytes = 64 * 1024;

/// A fixed query failure that is safe to persist or return in a trace.
final class QueryError implements Exception {
  const QueryError(this.code);

  /// The reason, without any configuration, credential or response contents.
  final String code;

  @override
  String toString() => code;
}

/// The immutable reference and keyed commitment in the query's snapshot.
typedef QueryBearer = ({String reference, String commitment});

/// One approved static tenant header.
typedef QueryTenantHeader = ({String name, String value});

/// The endpoint and optional authentication bound to one target name.
final class QueryTarget {
  /// Validates a configured Prometheus or Thanos instant-query destination.
  QueryTarget(
    String url, {
    required String runMode,
    this.bearer,
    this.tenantHeader,
  }) : uri = _validateDestination(url, runMode) {
    if (bearer != null && uri.scheme != 'https') {
      throw const QueryError('query_bearer_https');
    }
    if (tenantHeader case (name: final name, value: final value)) {
      if ((name.toLowerCase() != 'thanos-tenant' &&
              name.toLowerCase() != 'x-scope-orgid') ||
          value.isEmpty ||
          _tenantValue.firstMatch(value)?.end != value.length) {
        throw const QueryError('query_tenant_header');
      }
    }
  }

  /// The validated instant-query URI, including any reverse proxy prefix.
  final Uri uri;

  /// The pinned authorization material, resolved by the query client only.
  final QueryBearer? bearer;

  /// The validated tenant header, if configured.
  final QueryTenantHeader? tenantHeader;
}

final _tenantValue = RegExp(r'^[A-Za-z0-9._-]{1,128}$');
final _unsafeUrl = RegExp(r'[\x00-\x20\x7f\\]');
final _bearerToken = RegExp(r'^[A-Za-z0-9._~+/-]+=*$');
final _sampleNumber = RegExp(
  r'^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$',
);

const _queryUrlLimit = 2048;
final _unsafeRawPath = RegExp(
  r'%(?![0-9a-fA-F]{2})|/(?:\.|%2[eE]){1,2}(?=/|$)',
);

Uri _validateDestination(String url, String runMode) {
  const failure = QueryError('query_target_url');
  if (url.length > _queryUrlLimit ||
      _unsafeUrl.hasMatch(url) ||
      utf8.encode(url).length > _queryUrlLimit) {
    throw failure;
  }
  final uri = operatorDestinationUri(url, runMode: runMode);
  if (uri == null || uri.toString().length > _queryUrlLimit) {
    throw failure;
  }
  final authorityStart = url.indexOf('://') + 3;
  final pathStart = url.indexOf('/', authorityStart);
  final userInfoEnd = url.indexOf('@', authorityStart);
  // Uri drops empty user info and normalizes path dot segments.
  if (pathStart == -1 ||
      (userInfoEnd != -1 && userInfoEnd < pathStart) ||
      _unsafeRawPath.hasMatch(url.substring(pathStart))) {
    throw failure;
  }
  try {
    final segments = uri.pathSegments;
    if (segments case [..., 'api', 'v1', 'query']) {
      for (final segment in segments) {
        if (segment.contains('/') || _unsafeUrl.hasMatch(segment)) {
          throw failure;
        }
      }
      return uri;
    }
  } on FormatException {
    throw failure;
  }
  throw failure;
}

/// Reads an RFC 6750 bearer token from bounded secret bytes.
String decodeQueryBearer(List<int> bytes) {
  const failure = QueryError('query_bearer_format');
  if (bytes.isEmpty || bytes.length > 1024) throw failure;
  final String token;
  try {
    token = ascii.decode(bytes);
  } on FormatException {
    throw failure;
  }
  if (_bearerToken.firstMatch(token)?.end != token.length) throw failure;
  return token;
}

/// Resolves an immutable bearer through the configured secret store.
typedef QueryBearerResolver =
    Future<Uint8List> Function(String reference, String commitment);

/// Resolves a destination name without opening a connection.
typedef QueryLookup = Future<List<InternetAddress>> Function(String host);

void Function() _timer(Duration wait, void Function() expire) =>
    Timer(wait, expire).cancel;

/// Runs all instant-query operations in one process, with separate DNS capacity.
final class MatcherQueryClient {
  MatcherQueryClient({
    this._resolveBearer,
    QueryLookup? lookup,
    this._securityContext,
    MatcherDeadline? arm,
  }) : _lookup = lookup ?? InternetAddress.lookup,
       _arm = arm ?? _timer;

  final QueryBearerResolver? _resolveBearer;
  final QueryLookup _lookup;
  final SecurityContext? _securityContext;
  final MatcherDeadline _arm;
  final _operations = <_Operation>{};
  var _pendingDns = 0;
  var _closed = false;

  /// Captures a new query phase and its wall-clock ceiling for event times.
  MatcherQueryPhase startPhase(
    DateTime wallStart, {
    Duration Function()? elapsed,
    Duration Function()? evaluationRemaining,
  }) {
    final stopwatch = elapsed == null ? (Stopwatch()..start()) : null;
    final now = elapsed ?? () => stopwatch!.elapsed;
    return MatcherQueryPhase._(
      this,
      EventTimestamp.parse(wallStart.toUtc().toIso8601String()),
      now,
      now(),
      evaluationRemaining,
    );
  }

  /// Refuses new work and aborts active connections without waiting for DNS.
  void close() {
    _closed = true;
    for (final operation in _operations.toList()) {
      _abort(operation, const QueryError('query_closed'));
    }
  }

  void _abort(_Operation operation, QueryError reason) {
    // DNS retains its own permit. A canceled caller can return its operation
    // permit now because the lookup cannot open a connection when it returns.
    if (operation.waitingForDns) _operations.remove(operation);
    operation.cancel(reason);
  }

  Future<String?> _execute(
    QueryTarget target,
    MatcherQueryTemplate template,
    CanonicalEvent original,
    EventTimestamp time,
    Duration Function() remaining,
    QueryError Function() expiry,
  ) async {
    if (_closed) throw const QueryError('query_closed');
    if (_operations.length == _maxOperations) {
      throw const QueryError('query_busy');
    }
    final limit = remaining();
    if (limit <= Duration.zero) throw expiry();
    final operation = _Operation(remaining, expiry);
    _operations.add(operation);
    final stop = _arm(limit, () => _abort(operation, expiry()));
    final work = _request(operation, target, template, original, time)
        .whenComplete(() {
          operation.dispose();
          _operations.remove(operation);
        });
    try {
      return await Future.any<String?>([work, operation.canceled]);
    } finally {
      stop();
    }
  }

  Future<InternetAddress> _address(_Operation operation, Uri uri) async {
    if (InternetAddress.tryParse(uri.host) case final literal?) return literal;
    if (_pendingDns == _maxDns) throw const QueryError('query_dns_busy');
    _pendingDns++;
    operation.waitingForDns = true;
    try {
      final List<InternetAddress> addresses;
      try {
        addresses = await _lookup(uri.host);
      } catch (_) {
        operation.check();
        throw const QueryError('query_dns');
      }
      operation.check();
      for (final address in addresses) {
        if (uri.scheme == 'https' || address.isLoopback) return address;
      }
      throw const QueryError('query_dns');
    } finally {
      operation.waitingForDns = false;
      _pendingDns--;
    }
  }

  Future<String?> _request(
    _Operation operation,
    QueryTarget target,
    MatcherQueryTemplate template,
    CanonicalEvent original,
    EventTimestamp time,
  ) async {
    try {
      operation.check();
      final query = Uri.encodeQueryComponent(template.render(original));
      final at = Uri.encodeQueryComponent(time.toRfc3339());
      final form = 'query=$query&time=$at&timeout=';
      // Count the ASCII timeout field without allocating a second form.
      final timeoutWidth = switch (operation.remaining().inMilliseconds) {
        >= 1000 => 6,
        >= 100 => 5,
        >= 10 => 4,
        _ => 3,
      };
      if (form.length + timeoutWidth > queryFormByteLimit) {
        throw const QueryError('query_request_too_large');
      }
      operation.check();
      final ({String token, String encoded})? credential;
      if (target.bearer case final bearer?) {
        final resolver = _resolveBearer;
        if (resolver == null) throw const QueryError('query_secret');
        final Uint8List bytes;
        try {
          bytes = await resolver(bearer.reference, bearer.commitment);
        } catch (_) {
          operation.check();
          throw const QueryError('query_secret');
        }
        operation.check();
        final encoded = base64Url.encode(bytes);
        final padding = encoded.indexOf('=');
        credential = (
          token: decodeQueryBearer(bytes),
          encoded: padding < 0 ? encoded : encoded.substring(0, padding),
        );
      } else {
        credential = null;
      }
      final uri = target.uri;
      final address = await _address(operation, uri);
      operation.check();
      final client = operation.client = HttpClient(context: _securityContext)
        ..findProxy = ((_) => 'DIRECT')
        ..autoUncompress = false
        ..connectionFactory = (_, _, _) =>
            operation.connect(address, uri, _securityContext);
      final request = await client.postUrl(uri);
      operation.check();
      final left = operation.remaining().inMilliseconds.clamp(
        1,
        maxQueryDeadline.inMilliseconds,
      );
      final body = '$form${left}ms';
      if (body.length > queryFormByteLimit) {
        throw const QueryError('query_request_too_large');
      }
      request.followRedirects = false;
      request.headers
        ..set(
          HttpHeaders.contentTypeHeader,
          'application/x-www-form-urlencoded',
        )
        ..set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (target.tenantHeader case (name: final name, value: final value)) {
        request.headers.set(name, value);
      }
      if (credential case final bearer?) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${bearer.token}',
        );
      }
      request.contentLength = body.length;
      request.write(body);
      final response = await request.close();
      operation.check();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const QueryError('query_http_status');
      }
      final encoding = response.headers.value(
        HttpHeaders.contentEncodingHeader,
      );
      if (encoding != null && encoding.toLowerCase() != 'identity') {
        throw const QueryError('query_response_encoding');
      }
      if (response.contentLength > _maxResponseBytes) {
        throw const QueryError('query_response_too_large');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        operation.check();
        if (bytes.length + chunk.length > _maxResponseBytes) {
          throw const QueryError('query_response_too_large');
        }
        bytes.add(chunk);
      }
      operation.check();
      final value = _sample(bytes.takeBytes(), credential);
      operation.check();
      return value;
    } on QueryTemplateError catch (error) {
      operation.check();
      throw QueryError(error.code);
    } on QueryError {
      operation.check();
      rethrow;
    } catch (_) {
      operation.check();
      throw const QueryError('query_transport');
    }
  }
}

/// Shares request, concurrency and time limits across one row or simulation.
final class MatcherQueryPhase {
  MatcherQueryPhase._(
    this._client,
    this._wallStart,
    this._now,
    this._start,
    this._evaluationRemaining,
  );

  final MatcherQueryClient _client;
  final EventTimestamp _wallStart;
  final Duration Function() _now;
  final Duration _start;
  final Duration Function()? _evaluationRemaining;
  var _issued = 0;
  var _active = 0;

  /// Executes one request; a supported empty vector returns `null`.
  Future<String?> evaluate(
    QueryTarget target,
    MatcherQueryTemplate template,
    CanonicalEvent original, {
    Duration timeout = defaultQueryDeadline,
  }) async {
    final started = _now();
    final phaseEnd = _start + _phaseLimit;
    if (started >= phaseEnd) throw const QueryError('query_phase_limit');
    if (timeout <= Duration.zero || timeout > maxQueryDeadline) {
      throw const QueryError('query_timeout_config');
    }
    if (_issued == _maxQueriesPerPhase) {
      throw const QueryError('query_request_limit');
    }
    if (_active == _maxConcurrentPerPhase) {
      throw const QueryError('query_concurrency_limit');
    }
    final queryEnd = started + timeout;
    final deadline = phaseEnd < queryEnd ? phaseEnd : queryEnd;
    Duration remaining() {
      final left = deadline - _now();
      final evaluation = _evaluationRemaining?.call();
      return evaluation != null && evaluation < left ? evaluation : left;
    }

    QueryError expiry() =>
        QueryError(_now() >= phaseEnd ? 'query_phase_limit' : 'query_timeout');

    final observed = original.observedAt;
    final time =
        observed.seconds < _wallStart.seconds ||
            observed.seconds == _wallStart.seconds &&
                observed.nanos < _wallStart.nanos
        ? observed
        : _wallStart;
    _issued++;
    _active++;
    try {
      return await _client._execute(
        target,
        template,
        original,
        time,
        remaining,
        expiry,
      );
    } finally {
      _active--;
    }
  }
}

final class _Operation {
  _Operation(this.remaining, this._expiry);

  final Duration Function() remaining;
  final QueryError Function() _expiry;
  final _canceled = Completer<Never>();
  QueryError? _error;
  HttpClient? client;
  ConnectionTask<Socket>? _socket;
  bool waitingForDns = false;

  Future<Never> get canceled => _canceled.future;

  void check() {
    if (_error case final error?) throw error;
    if (remaining() <= Duration.zero) throw _expiry();
  }

  Future<ConnectionTask<Socket>> connect(
    InternetAddress address,
    Uri uri,
    SecurityContext? context,
  ) async {
    check();
    if (uri.scheme == 'https') {
      // Keep the raw TCP handle so expiration can close a stalled handshake.
      // Verify the configured hostname, while dialing only the resolved IP.
      return _socket = TlsAttempt(
        uri.host,
        uri.port,
        context,
        () => _error == null && remaining() > Duration.zero,
        address: address,
        keepAlive: false,
      ).start();
    }
    final socket = await Socket.startConnect(address, uri.port);
    if (_error != null || remaining() <= Duration.zero) {
      socket.cancel();
      // A connection that completed before cancellation may already own a socket.
      unawaited(
        socket.socket.then<void>(
          (socket) => socket.destroy(),
          onError: (Object _) {},
        ),
      );
      check();
    }
    return _socket = socket;
  }

  void cancel(QueryError error) {
    if (_error != null) return;
    _error = error;
    dispose();
    _canceled.completeError(error);
  }

  void dispose() {
    _socket?.cancel();
    _socket = null;
    client?.close(force: true);
    client = null;
  }
}

String? _sample(Uint8List body, ({String token, String encoded})? credential) {
  const failure = QueryError('query_result');
  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(body));
  } on FormatException {
    throw failure;
  }
  final Object? sample;
  switch (decoded) {
    case {
      'status': 'success',
      'data': {'resultType': 'scalar', 'result': final Object? value},
    }:
      sample = value;
    case {'status': 'success', 'data': {'resultType': 'vector', 'result': []}}:
      return null;
    case {
          'status': 'success',
          'data': {
            'resultType': 'vector',
            'result': [final Map<String, Object?> row],
          },
        }
        when row['metric'] is Map<String, Object?> &&
            !row.containsKey('histogram'):
      sample = row['value'];
    default:
      throw failure;
  }
  if (sample case [
    final num timestamp,
    final String value,
  ] when timestamp.isFinite) {
    if (credential != null &&
        (value.contains(credential.token) ||
            value.contains(credential.encoded))) {
      throw const QueryError('query_credential_echo');
    }
    if (value.length >
        CanonicalEventBounds.CanonicalEventLabelsValueLength.max!) {
      throw const QueryError('query_label_too_large');
    }
    if (value.isNotEmpty &&
        _sampleNumber.firstMatch(value)?.end == value.length &&
        (double.tryParse(value)?.isFinite ?? false)) {
      return value;
    }
  }
  throw failure;
}
