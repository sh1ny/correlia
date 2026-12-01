import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_server/event.dart';
import 'package:crypto/crypto.dart';

import 'evidence.dart';

/// The exact bytes and headers received on the dedicated webhook output lane.
typedef DemoDelivery = ({Uint8List bytes, String id, String signature});

/// Run-owned loopback endpoints for a Thanos scalar and a failing output.
final class DemoLoopbacks {
  DemoLoopbacks._(this._server, this._signingKey);

  static Future<DemoLoopbacks> start(Uint8List signingKey) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final endpoints = DemoLoopbacks._(server, signingKey);
    server.listen((request) => unawaited(endpoints._handle(request)));
    return endpoints;
  }

  final HttpServer _server;
  final Uint8List _signingKey;
  final queries = <EventTimestamp>[];
  final deliveries = <DemoDelivery>[];
  bool acceptDelivery = false;
  String? _invalid;

  Uri get origin => Uri.http('127.0.0.1:${_server.port}', '/');

  Future<void> close() async => _server.close(force: true);

  void checkRequests() =>
      requireDemo(_invalid, null, 'loopback fixture', 'invalid request');

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.method != 'POST' || request.uri.hasQuery) {
        throw const FormatException('method or target');
      }
      switch (request.uri.path) {
        case '/api/v1/query':
          await _query(request);
        case '/delivery':
          await _delivery(request);
        default:
          throw const FormatException('unknown endpoint');
      }
    } on Object {
      _invalid ??= request.uri.path == '/api/v1/query' ? 'query' : 'delivery';
      response.statusCode = HttpStatus.badRequest;
    } finally {
      await response.close();
    }
  }

  Future<void> _query(HttpRequest request) async {
    final content = request.headers.contentType;
    final form = Uri.splitQueryString(
      utf8.decode(await _read(request, 8 << 10)),
    );
    final remaining = form['timeout'];
    if (content?.mimeType != 'application/x-www-form-urlencoded' ||
        request.headers.value('x-scope-orgid') != 'demo' ||
        request.headers.value('authorization') != null ||
        form.length != 3 ||
        form['query'] != 'up{instance="demo-ruler:9090"}' ||
        remaining == null ||
        !RegExp(r'^[1-9][0-9]{0,3}ms$').hasMatch(remaining) ||
        int.parse(remaining.substring(0, remaining.length - 2)) > 2000 ||
        form['time'] == null ||
        queries.length == 2) {
      throw const FormatException('instant query');
    }
    queries.add(EventTimestamp.parse(form['time']!));
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      '{"status":"success","data":{"resultType":"scalar","result":[1700000000,"0.75"]}}',
    );
  }

  Future<void> _delivery(HttpRequest request) async {
    final bytes = await _read(request, 256 << 10);
    final id = request.headers.value('idempotency-key');
    final signature = request.headers.value('x-correlia-signature');
    if (request.headers.contentType?.mimeType !=
            'application/cloudevents+json' ||
        id == null ||
        signature != 'sha256=${Hmac(sha256, _signingKey).convert(bytes)}' ||
        CloudEvent.decode(bytes).event.eventId != id ||
        deliveries.length == 2) {
      throw const FormatException('webhook delivery');
    }
    deliveries.add((bytes: bytes, id: id, signature: signature!));
    request.response.statusCode = acceptDelivery
        ? HttpStatus.noContent
        : HttpStatus.badRequest;
  }
}

Future<Uint8List> _read(HttpRequest request, int limit) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in request) {
    if (bytes.length + chunk.length > limit) {
      throw const FormatException('request too large');
    }
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

/// Compares the exact wire payload as well as mutable output metadata.
bool equalDemoBytes(List<int> first, List<int> second) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    if (first[index] != second[index]) return false;
  }
  return true;
}
