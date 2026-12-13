import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:correlia_client/correlia_client.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'evidence.dart';
import 'observations.dart';
import 'private_server.dart';

Uint8List _secretBytes() {
  final random = Random.secure();
  final bytes = Uint8List(32);
  for (var index = 0; index < bytes.length; index++) {
    bytes[index] = random.nextInt(256);
  }
  return bytes;
}

String _encoded(List<int> key) => base64UrlEncode(key).replaceAll('=', '');

/// The run-private key, credentials and versioned ingest inputs.
final class DemoInputs {
  DemoInputs(this.root)
    : _keys = {for (final source in DemoSource.values) source: _secretBytes()},
      signingKey = _secretBytes(),
      _operator = _secretBytes();

  final Directory root;
  final Map<DemoSource, Uint8List> _keys;
  final Uint8List signingKey;
  final Uint8List _operator;

  File get importer => File(p.join(root.path, 'secrets.json'));
  File get encryptionKey => File(p.join(root.path, 'encryption.key'));
  File get operatorFile => File(p.join(root.path, 'operators.json'));
  ClientAuthKeyProvider get operatorHeader =>
      _OperatorHeader(_encoded(_operator));

  Future<void> prepare() async {
    await encryptionKey.writeAsString(_encoded(_secretBytes()), flush: true);
    await importer.writeAsString(
      jsonEncode({
        for (final entry in _keys.entries)
          entry.key.name: _encoded(entry.value),
        'demo-webhook-signing': _encoded(signingKey),
      }),
      flush: true,
    );
    await operatorFile.writeAsString(
      jsonEncode({'demo-runner': sha256.convert(_operator).toString()}),
      flush: true,
    );
    final mode = await Process.run('/usr/bin/chmod', [
      '600',
      encryptionKey.path,
      importer.path,
      operatorFile.path,
    ]);
    if (mode.exitCode != 0) {
      throw StateError('Could not protect demo credentials');
    }
  }

  Future<File> revision(
    int number,
    String? expected, {
    required Uri nats,
    required String natsTrustRoot,
    required Uri fixtures,
    required String pluginDigest,
  }) async {
    final file = File(p.join(root.path, 'ingest-$number.yaml'));
    await file.writeAsString(
      jsonEncode({
        'format_version': 2,
        'revision': number,
        'expected_active_snapshot': expected,
        'pipeline_operations': {
          if (number == 1) 'disk_budget_bytes': 1,
          if (number == 2) 'pending_max_rows': 1,
          if (number == 2) 'pending_max_age_seconds': 3600,
        },
        'mappings': [
          {
            'name': 'demo-generic',
            'mapping_format': 1,
            'identity': {'host': '/host', 'check': '/check'},
            'observation_id': '/id',
            'source_time': {'pointer': '/time', 'format': 'rfc3339'},
            'status': {
              'pointer': '/state',
              'values': {'PROBLEM': 'firing', 'OK': 'resolved'},
            },
            'severity': {'constant': 'warning'},
            'summary': {'copy': '/summary'},
            if (number == 3)
              'labels': {
                'region': {'copy': '/region'},
              },
          },
        ],
        'sources': [
          for (final source in DemoSource.values)
            {
              'id': source.id,
              'kind': source.kind,
              'enabled': true,
              'credentials': [
                {
                  'type': source == DemoSource.icinga2 ? 'hmac' : 'bearer',
                  'ref': source.name,
                },
              ],
              'output_ids': [demoNatsOutput],
              if (source == DemoSource.generic) 'mapping': 'demo-generic',
            },
        ],
        'outputs': [
          {
            'id': demoNatsOutput,
            'kind': 'plugin',
            'plugin': 'output-nats',
            'sha256': pluginDigest,
            'config': {
              'server': '$nats',
              'stream': 'CORRELIA_EVENTS',
              'tls_ca_pem': natsTrustRoot,
            },
            'secret_refs': <String, String>{},
          },
          {
            'id': demoWebhookOutput,
            'kind': 'webhook',
            'url': '${fixtures.resolve('/delivery')}',
            'signing_key_ref': 'demo-webhook-signing',
          },
        ],
        'matcher': _matcher(fixtures),
      }),
      flush: true,
    );
    return file;
  }

  Future<({int status, int? retryAfter})> post(
    DemoServerSession server,
    DemoObservation observation,
  ) async {
    final source = observation.source;
    final key = _keys[source]!;
    final headers = {
      'content-type': 'application/json',
      'idempotency-key': observation.transportId,
    };
    if (source == DemoSource.icinga2) {
      final timestamp = '${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
      final id = sha256.convert(utf8.encode(observation.transportId));
      final result = _DigestSink();
      Hmac(sha256, key).startChunkedConversion(result)
        ..add(ascii.encode('$timestamp.$id.'))
        ..add(observation.body)
        ..close();
      headers['x-correlia-timestamp'] = timestamp;
      headers['x-correlia-signature'] = 'sha256=${result.digest}';
    } else {
      headers['authorization'] = 'Bearer ${_encoded(key)}';
    }
    final response = await server.http.post(
      server.web.resolve('/hooks/${source.kind}/${source.id}'),
      headers: headers,
      body: observation.body,
    );
    return (
      status: response.statusCode,
      retryAfter: int.tryParse(response.headers['retry-after'] ?? ''),
    );
  }
}

final class _OperatorHeader implements ClientAuthKeyProvider {
  const _OperatorHeader(this.token);
  final String token;
  @override
  Future<String?> get authHeaderValue async => 'Bearer $token';
}

final class _DigestSink implements Sink<Digest> {
  late final Digest digest;
  @override
  void add(Digest value) => digest = value;
  @override
  void close() {}
}

/// Builds the demo rules with a rollback case that needs no regex reply.
Map<String, Object?> _matcher(Uri fixtures) {
  Map<String, Object?> when(String field, String value) => {
    'all': [
      {'field': 'status', 'op': 'equals', 'value': 'firing'},
      {'field': field, 'op': 'equals', 'value': value},
    ],
  };
  final checkout = when('labels.alertname', 'DemoCheckoutLatency');
  return {
    'language': 'matcher',
    'version': 1,
    'query_targets': {
      'ruler': {
        'url': '${fixtures.resolve('/api/v1/query')}',
        'tenant_header': {'X-Scope-OrgID': 'demo'},
      },
    },
    'rules': [
      {
        'id': 'demo-annotate',
        'when': checkout,
        'actions': [
          {'type': 'team', 'value': 'checkout'},
          {'type': 'owner', 'value': 'checkout-oncall'},
          {'type': 'set_label', 'key': 'kind', 'value': 'heartbeat'},
          {
            'type': 'map_severity',
            'values': {'warning': 'critical'},
          },
          {
            'type': 'link',
            'href': 'https://docs.example.invalid/checkout',
            'relation': 'runbook',
            'text': 'Checkout runbook',
          },
          {'type': 'classify', 'value': 'test'},
        ],
      },
      {
        'id': 'demo-delivery',
        'when': checkout,
        'actions': [
          {'type': 'route', 'output_id': demoWebhookOutput},
        ],
      },
      {
        'id': 'demo-link-bound',
        'when': checkout,
        'actions': [
          {
            'type': 'set_label',
            'key': 'demo.partial',
            'value': 'must not be applied',
          },
          // The runbook above already uses one of the 16 canonical slots.
          for (var number = 1; number <= 16; number++)
            {
              'type': 'link',
              'href': 'https://docs.example.invalid/checkout/dashboard/$number',
              'relation': 'dashboard',
            },
        ],
      },
      {
        'id': 'demo-query',
        'when': when('labels.alertname', 'DemoRulerCapacity'),
        'actions': [
          {
            'type': 'query',
            'target': 'ruler',
            'expr': 'up{instance="{{labels.instance}}"}',
            'key': 'demo.cpu_load',
            'timeout_ms': 2000,
          },
        ],
      },
      {
        'id': 'demo-generic',
        'when': when('labels.region', 'lab'),
        'actions': [
          {'type': 'set_label', 'key': 'demo.mapping', 'value': 'corrected'},
        ],
      },
    ],
  };
}
