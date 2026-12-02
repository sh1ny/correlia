import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import '../../../tool/demo/owned_http.dart';

Uri _origin(int port) => Uri.http('127.0.0.1:$port');

void main() {
  late LinuxProcess owner;

  setUp(() => owner = LinuxProcess.capture(pid));

  test('An IPv4 connection can use an owned IPv4-mapped accept', () async {
    final server = await HttpServer.bind(InternetAddress.anyIPv6, 0);
    addTearDown(() => server.close(force: true));
    final origin = _origin(server.port);
    final client = OwnedHttpClient(owner, {origin});
    addTearDown(client.close);
    server.listen((request) async {
      request.response.statusCode = HttpStatus.created;
      request.response.write('owned response');
      await request.response.close();
    });
    final response = await client.post(
      origin.resolve('/fixture'),
      body: 'private',
    );
    expect(response.statusCode, HttpStatus.created);
    expect(response.body, 'owned response');
  });

  for (final (label, reconnect) in [
    ('readiness', false),
    ('webhook', false),
    ('queue RPC', true),
  ]) {
    test('$label rejects takeover without any HTTP or credentials', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final origin = _origin(server.port);
      server.listen((request) => request.response.close());
      var connects = 0;
      Process? thief;
      StreamIterator<String>? thiefLines;
      addTearDown(() async {
        await thiefLines?.cancel();
        if (thief != null) {
          thief!.kill();
          await thief!.exitCode;
        }
      });
      final client = OwnedHttpClient(
        owner,
        {origin},
        timeout: const Duration(seconds: 5),
        beforeConnectForTest: () async {
          if (++connects == 1 && reconnect) return;
          await server.close(force: true);
          thief = await Process.start('/usr/bin/python3', [
            '-I',
            '-B',
            '-c',
            '''
import socket, sys
with socket.socket() as listener:
  listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
  listener.bind(('127.0.0.1', int(sys.argv[1])))
  listener.listen()
  print('ready', flush=True)
  with listener.accept()[0] as peer:
    print(len(peer.recv(1)), flush=True)
''',
            '${origin.port}',
          ]);
          thiefLines = StreamIterator(
            thief!.stdout
                .transform(utf8.decoder)
                .transform(const LineSplitter()),
          );
          expect(await thiefLines!.moveNext(), isTrue);
          expect(thiefLines!.current, 'ready');
        },
      );
      addTearDown(client.close);
      if (reconnect) {
        expect(await client.status(origin.resolve('/startupz')), 200);
      }
      final rpc = Client('${origin.origin}/', httpClientOverride: client)
        ..authKeyProvider = const _Credential();
      addTearDown(rpc.close);
      await expectLater(
        switch (label) {
          'readiness' => client.status(origin.resolve('/startupz')),
          'webhook' => client.post(
            origin.resolve('/webhooks/alertmanager'),
            headers: {'authorization': 'Bearer private'},
            body: 'private body',
          ),
          _ => rpc.deadLetter.status(),
        },
        throwsA(isA<Exception>()),
      );
      expect(await thiefLines!.moveNext(), isTrue);
      expect(thiefLines!.current, '0');
      expect(await thief!.exitCode, 0);
    });
  }

  test('The request waits for the kernel connection to be accepted', () async {
    final server = await Process.start('/usr/bin/python3', [
      '-I',
      '-B',
      '-c',
      r'''
import select, socket, sys
with socket.socket() as listener:
  listener.bind(('127.0.0.1', 0))
  listener.listen()
  print(listener.getsockname()[1], flush=True)
  select.select([listener], [], [])
  print('queued', flush=True)
  if sys.stdin.readline() != 'accept\n':
    sys.exit(1)
  with listener.accept()[0] as peer:
    with peer.makefile('rb') as request:
      print(request.readline().decode().strip(), flush=True)
      for line in request:
        if line == b'\r\n':
          break
      peer.sendall(b'HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n')
''',
    ]);
    final lines = StreamIterator(
      server.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    addTearDown(() async {
      await server.stdin.close();
      await lines.cancel();
      server.kill();
      await server.exitCode;
    });
    expect(await lines.moveNext(), isTrue);
    final origin = _origin(int.parse(lines.current));
    final client = OwnedHttpClient(LinuxProcess.capture(server.pid), {origin});
    addTearDown(client.close);
    final response = client.status(origin.resolve('/startupz'));
    expect(await lines.moveNext(), isTrue);
    expect(lines.current, 'queued');
    server.stdin.writeln('accept');
    expect(await response, 200);
    expect(await lines.moveNext(), isTrue);
    expect(lines.current, 'GET /startupz HTTP/1.1');
    expect(await server.exitCode, 0);
  });

  test('An owned redirect still cannot send the next request', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    addTearDown(() => other.close(force: true));
    final origin = _origin(server.port);
    final destination = _origin(other.port);
    final client = OwnedHttpClient(owner, {origin, destination});
    addTearDown(client.close);
    var redirected = false;
    other.listen((request) async {
      redirected = true;
      await request.response.close();
    });
    server.listen((request) async {
      request.response.statusCode = HttpStatus.found;
      request.response.headers.set('location', destination.resolve('/other'));
      await request.response.close();
    });
    expect(
      (await client.get(origin.resolve('/fixture'))).statusCode,
      HttpStatus.found,
    );
    expect(redirected, isFalse);
  });

  test('An oversized streamed response is rejected before decoding', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final origin = _origin(server.port);
    final client = OwnedHttpClient(owner, {origin}, maxResponseBytes: 16);
    addTearDown(client.close);
    server.listen((request) async {
      request.response.write('a deliberately oversized body');
      await request.response.close();
    });
    await expectLater(client.get(origin), throwsA(isA<http.ClientException>()));
  });

  test('An owned request cannot hang on unflushed response headers', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final origin = _origin(server.port);
    final client = OwnedHttpClient(owner, {
      origin,
    }, timeout: const Duration(seconds: 2));
    addTearDown(client.close);
    final received = Completer<void>();
    server.listen((_) => received.complete());
    final rejected = expectLater(
      client.get(origin),
      throwsA(isA<http.ClientException>()),
    );
    await received.future;
    await rejected;
  });
}

final class _Credential implements ClientAuthKeyProvider {
  const _Credential();

  @override
  Future<String?> get authHeaderValue async => 'Bearer private';
}
