import 'package:correlia_server/src/console/console_access_policy.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:relic_core/relic_core.dart';
import 'package:test/test.dart';

Request _request({
  String peer = '127.0.0.1',
  String host = 'localhost:8080',
  String? origin,
  List<String>? origins,
  String? forwarded,
  Method method = Method.get,
}) => RequestInternal.create(
  method,
  Uri.parse('http://localhost:8080/'),
  Object(),
  headers: Headers.fromMap({
    'host': [host],
    if (origin != null) 'origin': [origin],
    'origin': ?origins,
    if (forwarded != null) 'x-forwarded-for': [forwarded],
  }),
  connectionInfo: ConnectionInfo(
    remote: SocketAddress(address: IPAddress.parse(peer), port: 1234),
    localPort: 8080,
  ),
);

void main() {
  void check({
    String mode = 'development',
    ProcessRole role = ProcessRole.all,
    Request? request,
  }) => ConsoleAccessPolicy.check(mode, role, request);
  final denied = throwsA(isA<ConsoleAccessDeniedException>());

  test('production_requires_request_and_serving_role', () {
    // Production listens on this computer only, so the policy leaves the
    // caller's address and host to the listener and the session check.
    for (final role in [ProcessRole.api, ProcessRole.all]) {
      for (final request in [
        _request(),
        _request(peer: '192.0.2.1'),
        _request(host: 'correlia.example'),
      ]) {
        expect(
          () => check(mode: 'production', role: role, request: request),
          returnsNormally,
        );
      }
      expect(() => check(mode: 'production', role: role), denied);
    }
    expect(
      () => check(
        mode: 'production',
        role: ProcessRole.worker,
        request: _request(),
      ),
      denied,
    );
    expect(() => check(mode: 'staging', request: _request()), denied);

    const page = 'http://127.0.0.1:18082';
    void code(String mode, Request? request) =>
        ConsoleAccessPolicy.checkCodeCall(mode, request, const [page]);
    for (final mode in ['development', 'test', 'production']) {
      expect(() => code(mode, null), denied);
      for (final method in [Method.get, Method.head, Method.put]) {
        expect(
          () => code(mode, _request(method: method, origin: page)),
          denied,
          reason: '$mode $method',
        );
      }
      for (final origin in [null, page]) {
        expect(
          () => code(mode, _request(method: Method.post, origin: origin)),
          returnsNormally,
        );
      }
    }
    for (final origins in [
      [page, 'http://evil.example'],
      [page, page],
      ['$page, http://evil.example'],
      ['http://localhost:18082'],
      ['null'],
    ]) {
      expect(
        () => code(
          'production',
          _request(method: Method.post, origins: origins),
        ),
        denied,
        reason: '$origins',
      );
    }
  });
  test('non_loopback_peer_refuses', () {
    expect(() => check(request: _request(peer: '192.0.2.1')), denied);
    expect(
      () => check(request: _request(peer: '::ffff:c000:201')),
      denied,
    );
    expect(
      () => check(
        request: _request(peer: '192.0.2.1', forwarded: '127.0.0.1'),
      ),
      denied,
    );
  });
  test('rejects non-loopback hosts and foreign origins', () {
    expect(() => check(request: _request(host: 'example.com')), denied);
    expect(
      () => check(request: _request(origin: 'http://evil.example')),
      denied,
    );
    expect(() => check(request: _request(origin: 'https://localhost')), denied);
  });
  test('rejects worker and null request', () {
    expect(() => check(role: ProcessRole.worker, request: _request()), denied);
    expect(() => check(), denied);
  });
  test('allows development and test loopback requests', () {
    for (final mode in ['development', 'test']) {
      for (final role in [ProcessRole.api, ProcessRole.all]) {
        expect(
          () => check(
            mode: mode,
            role: role,
            request: _request(origin: 'http://localhost:3000'),
          ),
          returnsNormally,
        );
        expect(
          () => check(
            mode: mode,
            role: role,
            request: _request(
              peer: '::1',
              host: '[::1]:8080',
              origin: 'http://[::1]:3000',
            ),
          ),
          returnsNormally,
        );
      }
    }
  });
}
