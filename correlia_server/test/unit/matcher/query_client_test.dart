@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/matcher/query_client.dart';
import 'package:correlia_server/src/matcher/query_template.dart';
import 'package:test/test.dart';

import '../event/fixture.dart';

const _scalar =
    '{"status":"success","data":{"resultType":"scalar","result":[1,"1.230e+01"]}}';
final _phaseStart = DateTime.utc(2026, 11, 10, 1);
final _expr = MatcherQueryTemplate.parse('up');

void main() {
  test('query_uses_observed_time_clamped_to_one_phase_start', () async {
    final received = <Map<String, String>>[];
    final server = await _listen((request) async {
      expect(request.method, 'POST');
      expect(request.uri.toString(), '/prom/api/v1/query');
      expect(
        request.headers.contentType?.mimeType,
        'application/x-www-form-urlencoded',
      );
      expect(request.headers.value('Thanos-Tenant'), 'alerts-prod');
      expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
      received.add(
        Uri.splitQueryString(await utf8.decoder.bind(request).join()),
      );
      await _reply(request);
    });
    final clock = _ManualTime();
    final client = MatcherQueryClient(arm: clock.arm);
    addTearDown(client.close);
    final phase = client.startPhase(_phaseStart, elapsed: clock.read);
    final target = QueryTarget(
      'http://127.0.0.1:${server.port}/prom/api/v1/query',
      runMode: 'test',
      tenantHeader: (name: 'Thanos-Tenant', value: 'alerts-prod'),
    );
    expect(
      await phase.evaluate(
        target,
        _expr,
        _event('2026-11-10T00:01:02.123456789Z'),
      ),
      '1.230e+01',
    );
    clock.advance(const Duration(milliseconds: 10));
    expect(
      await phase.evaluate(target, _expr, _event('2026-11-10T02:00:00Z')),
      '1.230e+01',
    );
    expect(received.map((form) => form['query']), ['up', 'up']);
    expect(received.map((form) => form['time']), [
      '2026-11-10T00:01:02.123456789Z',
      '2026-11-10T01:00:00Z',
    ]);
    expect(
      received.every(
        (form) => form.keys.toSet().containsAll(['query', 'time', 'timeout']),
      ),
      isTrue,
    );
  });

  test('request_cutoff_and_shared_phase_limits', () async {
    final arrived = Completer<void>();
    final release = Completer<void>();
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    var requests = 0;
    final server = await _listen((request) async {
      await request.drain<void>();
      if (++requests == 4) arrived.complete();
      final canceled = requests <= 4;
      await release.future;
      await _reply(request, allowAbort: canceled);
    });
    final event = _event();
    final clock = _ManualTime();
    final client = MatcherQueryClient(arm: clock.arm);
    addTearDown(client.close);
    final phase = client.startPhase(_phaseStart, elapsed: clock.read);
    final target = _loopback(server);
    final expired = <Future<void>>[
      for (var i = 0; i < 4; i++)
        expectLater(
          phase.evaluate(target, _expr, event),
          _failure('query_timeout'),
        ),
    ];
    await arrived.future;
    await expectLater(
      phase.evaluate(target, _expr, event),
      _failure('query_concurrency_limit'),
    );
    clock.advance(const Duration(seconds: 1));
    await Future.wait(expired);
    release.complete();
    expect(requests, 4);

    final count = client.startPhase(_phaseStart, elapsed: clock.read);
    for (var i = 0; i < 32; i++) {
      expect(await count.evaluate(target, _expr, event), '1.230e+01');
    }
    await expectLater(
      count.evaluate(target, _expr, event),
      _failure('query_request_limit'),
    );
    expect(requests, 36);

    final timed = client.startPhase(_phaseStart, elapsed: clock.read);
    clock.advance(const Duration(seconds: 4));
    await expectLater(
      timed.evaluate(target, _expr, event),
      _failure('query_phase_limit'),
    );
    expect(requests, 36);
  });

  test('expiry_closes_a_connected_socket_stalled_in_tls', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final hello = Completer<void>();
    final closed = Completer<void>();
    server.listen((socket) {
      addTearDown(socket.destroy);
      // Read the ClientHello without ever answering it. The test and the clock
      // advance only once the TCP connection reached the TLS handshake.
      socket.listen(
        (_) {
          if (!hello.isCompleted) hello.complete();
        },
        onDone: closed.complete,
        onError: closed.completeError,
      );
    });
    final clock = _ManualTime();
    final client = MatcherQueryClient(arm: clock.arm);
    addTearDown(client.close);
    final phase = client.startPhase(_phaseStart, elapsed: clock.read);
    final target = QueryTarget(
      'https://127.0.0.1:${server.port}/api/v1/query',
      runMode: 'test',
    );
    final request = expectLater(
      phase.evaluate(target, _expr, _event()),
      _failure('query_timeout'),
    );
    await Future.any([
      hello.future,
      request.then<void>((_) => throw StateError('TLS did not start')),
    ]);
    clock.advance(const Duration(seconds: 1));
    await request;
    await closed.future;
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('wire_limits_abort_before_an_oversized_result_can_apply', () async {
    var requests = 0;
    final closed = Completer<void>();
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((socket) {
      addTearDown(socket.destroy);
      var sent = false;
      socket.listen(
        (_) {
          if (sent) return;
          sent = true;
          requests++;
          // No Content-Length and no terminating chunk. The decoder must
          // stop at the byte limit rather than waiting for the end of the body.
          socket.write(
            'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n'
            '10001\r\n${' ' * (64 * 1024 + 1)}\r\n',
          );
        },
        onDone: closed.complete,
        onError: (Object error, StackTrace trace) {
          if (error is SocketException) {
            closed.complete();
          } else {
            closed.completeError(error, trace);
          }
        },
      );
    });
    final event = _event();
    final clock = _ManualTime();
    final client = MatcherQueryClient(arm: clock.arm);
    addTearDown(client.close);
    final phase = client.startPhase(_phaseStart, elapsed: clock.read);
    final target = QueryTarget(
      'http://127.0.0.1:${server.port}/api/v1/query',
      runMode: 'test',
    );
    final expression = MatcherQueryTemplate.parse('"${'é' * 2000}"');
    await expectLater(
      phase.evaluate(target, expression, event),
      _failure('query_request_too_large'),
    );
    expect(requests, 0);
    await expectLater(
      phase.evaluate(target, _expr, event),
      _failure('query_response_too_large'),
    );
    expect(requests, 1);
    await closed.future;
  }, timeout: const Timeout(Duration(minutes: 1)));

  test(
    'encoded_form_checks_the_full_timeout_before_resolving_the_target',
    () async {
      final bodies = <String>[];
      final server = await _listen((request) async {
        bodies.add(await utf8.decoder.bind(request).join());
        await _reply(request);
      });
      final clock = _ManualTime();
      final lookedUp = <String>[];
      final client = MatcherQueryClient(
        arm: clock.arm,
        lookup: (host) async {
          lookedUp.add(host);
          return [InternetAddress.loopbackIPv4];
        },
      );
      addTearDown(client.close);
      final phase = client.startPhase(_phaseStart, elapsed: clock.read);
      final target = QueryTarget(
        'http://localhost:${server.port}/api/v1/query',
        runMode: 'test',
      );
      const observed = '2026-11-10T00:00:00Z';
      final event = _event(observed);
      final time = Uri.encodeQueryComponent(observed);
      final size = 8 * 1024 - 'query=&time=$time&timeout=1000ms'.length;
      await expectLater(
        phase.evaluate(
          target,
          MatcherQueryTemplate.parse('a' * (size + 1)),
          event,
        ),
        _failure('query_request_too_large'),
      );
      expect(lookedUp, isEmpty);
      expect(bodies, isEmpty);

      expect(
        await phase.evaluate(
          target,
          MatcherQueryTemplate.parse('a' * size),
          event,
        ),
        '1.230e+01',
      );
      expect(lookedUp, ['localhost']);
      expect(bodies, ['query=${'a' * size}&time=$time&timeout=1000ms']);
    },
  );

  test('tls_checks_configured_hostname_before_sending_bearer', () async {
    const cert = 'test/support/query-host.pem';
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      SecurityContext()
        ..useCertificateChain(cert)
        ..usePrivateKey('test/support/query-host.key'),
    );
    addTearDown(() => server.close(force: true));
    final received = <String?>[];
    server.listen((request) async {
      received.add(request.headers.value(HttpHeaders.authorizationHeader));
      await request.drain<void>();
      await _reply(request);
    });

    const token = 'fixture-token';
    final clock = _ManualTime();
    final resolved = <String>[];
    final client = MatcherQueryClient(
      resolveBearer: (_, _) async => Uint8List.fromList(ascii.encode(token)),
      lookup: (host) async {
        resolved.add(host);
        return [InternetAddress.loopbackIPv4];
      },
      securityContext: SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificates(cert),
      arm: clock.arm,
    );
    addTearDown(client.close);
    QueryTarget target(String host) => QueryTarget(
      'https://$host:${server.port}/api/v1/query',
      runMode: 'test',
      bearer: (reference: 'test-bearer', commitment: 'fixture'),
    );
    final phase = client.startPhase(_phaseStart, elapsed: clock.read);
    expect(
      await phase.evaluate(target('prom.test'), _expr, _event()),
      '1.230e+01',
    );
    await expectLater(
      phase.evaluate(target('other.test'), _expr, _event()),
      _failure('query_transport'),
    );
    expect(resolved, ['prom.test', 'other.test']);
    expect(received, ['Bearer $token']);
  });

  test('expired_dns_keeps_its_shared_slot_until_completion', () async {
    var requests = 0;
    final server = await _listen((request) async {
      requests++;
      await request.drain<void>();
      await _reply(request);
    });
    final clock = _ManualTime();
    final pending = <Completer<List<InternetAddress>>>[];
    final full = Completer<void>();
    final client = MatcherQueryClient(
      arm: clock.arm,
      lookup: (host) {
        expect(host, 'localhost');
        if (pending.length >= 16) {
          return Future.value([InternetAddress.loopbackIPv4]);
        }
        final lookup = Completer<List<InternetAddress>>();
        pending.add(lookup);
        if (pending.length == 16) full.complete();
        return lookup.future;
      },
    );
    addTearDown(client.close);
    addTearDown(() {
      for (final lookup in pending) {
        if (!lookup.isCompleted) {
          lookup.complete([InternetAddress.loopbackIPv4]);
        }
      }
    });
    final target = QueryTarget(
      'http://localhost:${server.port}/api/v1/query',
      runMode: 'test',
    );
    final event = _event();
    final phases = List.generate(
      4,
      (_) => client.startPhase(_phaseStart, elapsed: clock.read),
    );
    final expired = [
      for (final phase in phases)
        for (var i = 0; i < 4; i++)
          expectLater(
            phase.evaluate(target, _expr, event),
            _failure('query_timeout'),
          ),
    ];
    await full.future;
    clock.advance(const Duration(seconds: 1));
    await Future.wait(expired);

    final next = client.startPhase(_phaseStart, elapsed: clock.read);
    await expectLater(
      next.evaluate(target, _expr, event),
      _failure('query_dns_busy'),
    );
    expect(requests, 0);
    expect(await next.evaluate(_loopback(server), _expr, event), '1.230e+01');
    expect(requests, 1);

    final first = pending.first;
    first.complete([InternetAddress.loopbackIPv4]);
    await first.future;
    expect(await next.evaluate(target, _expr, event), '1.230e+01');
    expect(requests, 2, reason: 'an expired lookup cannot open a socket later');
  });
}

Matcher _failure(String code) =>
    throwsA(isA<QueryError>().having((e) => e.code, 'code', code));

QueryTarget _loopback(HttpServer server) => QueryTarget(
  'http://127.0.0.1:${server.port}/api/v1/query',
  runMode: 'test',
);

CanonicalEvent _event([String? observedAt]) {
  final data = eventFixture()['data']! as Map<String, Object?>;
  if (observedAt != null) data['observed_at'] = observedAt;
  return CanonicalEvent.fromJson(data);
}

Future<HttpServer> _listen(
  Future<void> Function(HttpRequest request) respond,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen(respond);
  return server;
}

Future<void> _reply(HttpRequest request, {bool allowAbort = false}) async {
  try {
    request.response.write(_scalar);
    await request.response.close();
  } on HttpException {
    if (!allowAbort) rethrow;
  } on SocketException {
    if (!allowAbort) rethrow;
  }
}

final class _ManualTime {
  Duration _now = Duration.zero;
  final _alarms = <({Duration at, void Function() fire})>[];

  Duration read() => _now;

  void Function() arm(Duration delay, void Function() fire) {
    final alarm = (at: _now + delay, fire: fire);
    _alarms.add(alarm);
    return () => _alarms.remove(alarm);
  }

  void advance(Duration amount) {
    _now += amount;
    for (final alarm in _alarms.toList()) {
      if (alarm.at <= _now && _alarms.remove(alarm)) alarm.fire();
    }
  }
}
