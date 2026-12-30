import 'dart:convert';

import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/plugin/install/lockfile.dart';
import 'package:test/test.dart';

import '../../support/generic_webhook_fixture.dart';
import '../../support/icinga2_stream_fixture.dart';

const source = '11111111-1111-4111-8111-111111111111';
final now = DateTime.utc(2026, 11, 18);
final material = {
  for (var i = 1; i <= 5; i++)
    'key$i': base64Url.encode(List<int>.filled(32, i)).substring(0, 43),
};

Map<String, Object?> credential(int i, {String? before, String? after}) => {
  'type': 'bearer',
  'ref': 'key$i',
  'not_before': ?before,
  'not_after': ?after,
};

IngestBootstrap parse({
  Map<String, Object?> fields = const {},
  List<String>? namespaces,
  List<Map<String, Object?>>? mappings,
}) => IngestBootstrap.parse(
  {
    'format_version': 2,
    'revision': 1,
    'namespaces': ?namespaces,
    'mappings': ?mappings,
    'sources': [
      {
        'id': source,
        'enabled': true,
        'kind': 'alertmanager',
        'credentials': [credential(1)],
        'output_ids': <String>[],
        ...fields,
      },
    ],
    'outputs': <Object?>[],
  },
  material,
  runMode: 'test',
  clock: () => now,
);

const _streamId = '3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7';
const _outputId = '22222222-2222-4222-8222-222222222222';

/// One enabled webhook source and, from format 2, a disabled stream source.
///
/// The file lists the higher ID first. Format 3 pins a plugin version, so its
/// snapshot keeps format 3.
IngestBootstrap _named(int format, {String? webhook, String? stream}) =>
    IngestBootstrap.parse(
      {
        'format_version': format,
        'revision': 1,
        'sources': [
          if (format > 1)
            {...streamSource(_streamId, enabled: false), 'name': ?stream},
          {
            'id': source,
            'enabled': true,
            'name': ?webhook,
            if (format == 1)
              'token_ref': 'key1'
            else ...{
              'kind': 'alertmanager',
              'credentials': [credential(1)],
            },
            'output_ids': <String>[],
          },
        ],
        'outputs': [
          if (format == 3)
            {
              'id': _outputId,
              'kind': 'plugin',
              'plugin': 'output-nats',
              'version': '1.0.0',
              'config': <String, Object?>{},
              'secret_refs': <String, Object?>{},
            },
        ],
      },
      {...material, ...streamMaterial()},
      runMode: 'test',
      clock: () => now,
      lockfile: PluginLockfile([
        PluginEntry('output-nats', '1.0.0', {
          'linux_amd64': 'a' * 64,
          'linux_arm64': 'b' * 64,
        }),
      ]),
      pluginCommitment: (reference, bytes) => reference,
    );

Matcher _nameError(String path, String message) => throwsA(
  isA<BootstrapError>().having(
    (e) => '$e',
    'text',
    'ingest bootstrap config $path: $message',
  ),
);

Matcher field(String path) =>
    throwsA(isA<BootstrapError>().having((e) => e.field, 'field', path));

void main() {
  test('webhook_mode_by_default', () {
    final webhook = parse(fields: {'kind': 'icinga2'}).sources.single;
    expect(webhook.toJson(), isNot(contains('api')));
    expect(webhook.credentials.single.reference, 'key1');
    expect(webhook.rateLimit!.burst, 40);
  });

  test('mode_on_another_kind_or_unknown_mode', () {
    expect(
      () => parse(fields: {'mode': 'event_streams'}),
      field('sources[0].mode'),
    );
    expect(
      () => parse(fields: {'kind': 'icinga2', 'mode': 'poll'}),
      field('sources[0].mode'),
    );
  });

  test('existing_snapshot_republished_after_the_upgrade', () {
    const previousSnapshot =
        '9609c9e2f4cffe145a2d4bba19ffdd2d7b153d6b4cf7542d97f5a204cea0e92e';
    expect(parse(fields: {'kind': 'icinga2'}).snapshotId, previousSnapshot);
    expect(
      parse(fields: {'kind': 'icinga2', 'mode': 'webhook'}).snapshotId,
      previousSnapshot,
    );
  });

  test('SN1 Canonical names across input formats', () {
    for (final (format, previousSnapshot) in [
      (1, '10b33f260eed6dad0e1b92e9f92e2206b856dfdfb9f6fc11d52348a9bf3419c8'),
      (2, '200f97fea3cb247327d024dcffee98d08a72694a25cc47285d76287ebee9fe03'),
      (3, '735f04335ded32375a42485767c62accc3a9f1ffa330451a29dd8aeb5d1eb96c'),
    ]) {
      final unnamed = _named(format);
      expect(unnamed.snapshotId, previousSnapshot, reason: 'format $format');
      final named = _named(format, webhook: 'Icinga-fra-2', stream: 'x');
      // A name adds one key to its own source and changes nothing else.
      var expected = unnamed.publicJson;
      for (final (id, name) in [
        (source, 'Icinga-fra-2'),
        (_streamId, 'x'),
      ]) {
        expected = expected.replaceFirst(
          '{"id":"$id",',
          '{"id":"$id","name":"$name",',
        );
      }
      expect(named.publicJson, expected, reason: 'format $format');
      expect(named.snapshotId, isNot(previousSnapshot));
    }
  });

  test('SN2 Bounded source name errors', () {
    for (final name in [
      'x',
      'n' * 64,
      'AM-Prod-2',
      '-',
      'abcdef0',
      'abcdef012',
      'abcdef0g',
      'am-deadbeef',
      '12345678-1234-1234-1234-123456789ab',
      '12345678-1234-1234-1234-123456789abcd',
      '12345678-1234-1234-1234-123456789abg',
    ]) {
      expect(
        parse(fields: {'name': name}).sources.single.toJson()['name'],
        name,
      );
    }
    const id = 'abcdef01-2345-6789-abcd-ef0123456789';
    for (final (message, names) in <(String, List<Object?>)>[
      (
        'Use 1 to 64 letters A to Z, digits or hyphens.',
        [
          null,
          7,
          ['icinga'],
          '',
          'n' * 65,
          'icinga fra',
          'icinga-fra\n',
          'icinga_fra',
          'icinga.fra',
          'icingä-fra',
        ],
      ),
      (
        'Choose a different name. This looks like a source ID.',
        [
          '11111111',
          'deadbeef',
          'DEADBEEF',
          '4e5C91D7',
          id,
          id.toUpperCase(),
          'ABCDEF01-2345-6789-abcd-ef0123456789',
        ],
      ),
    ]) {
      for (final name in names) {
        expect(
          () => parse(fields: {'name': name}),
          _nameError('sources[0].name', message),
          reason: '$name',
        );
      }
    }
    // The disabled stream source comes first in the file and last by ID.
    expect(
      () => _named(2, webhook: 'AM-Prod', stream: 'am-prod'),
      _nameError(
        'sources[1].name',
        'Another source already uses that name. '
            'Uppercase and lowercase count as the same.',
      ),
    );
  });

  test('unsupported_kind_or_field', () {
    expect(() => parse(fields: {'kind': 'zabbix'}), field('sources[0].kind'));
    expect(() => parse(fields: {'foreign': true}), field('sources[0].foreign'));
  });

  test('thanos_source_kind', () {
    expect(
      () => parse(fields: {'kind': 'thanos'}),
      field('sources[0].kind'),
    );
  });

  test('mappings_in_a_version_1_file', () {
    expect(
      () => IngestBootstrap.parse(
        {
          'format_version': 1,
          'revision': 1,
          'mappings': [checkMapping()],
          'sources': <Object?>[],
          'outputs': <Object?>[],
        },
        const <String, Object?>{},
        runMode: 'test',
      ),
      field(r'$.mappings'),
    );
  });

  test('generic_source_declares_a_path_token', () {
    expect(
      () => parse(
        fields: {
          'kind': 'generic',
          'mapping': 'checks',
          'path_token_enabled': true,
        },
        mappings: [checkMapping()],
      ),
      field('sources[0].path_token_enabled'),
    );
  });

  test('unknown_mapping_name', () {
    for (final mapping in [null, 'missing']) {
      expect(
        () => parse(
          fields: {'kind': 'generic', 'mapping': ?mapping},
          mappings: [checkMapping()],
        ),
        field('sources[0].mapping'),
      );
    }
  });

  test('mapping_on_an_alertmanager_source', () {
    expect(
      () => parse(
        fields: {'mapping': 'checks'},
        mappings: [checkMapping()],
      ),
      field('sources[0].mapping'),
    );
  });

  test('icinga2_source_declares_a_path_token', () {
    expect(
      parse(fields: {'kind': 'icinga2'}).sources.single.toJson()['kind'],
      'icinga2',
    );
    expect(
      () => parse(fields: {'kind': 'icinga2', 'path_token_enabled': true}),
      field('sources[0].path_token_enabled'),
    );
    expect(
      parse(
        fields: {'kind': 'alertmanager', 'path_token_enabled': true},
      ).sources.single.pathTokenEnabled,
      isTrue,
    );
  });

  test('icinga2_source_declares_excluded_identity_labels', () {
    expect(
      () => parse(
        fields: {
          'kind': 'icinga2',
          'excluded_identity_labels': ['service'],
        },
      ),
      field('sources[0].excluded_identity_labels'),
    );
    expect(
      parse(
        fields: {
          'kind': 'alertmanager',
          'excluded_identity_labels': ['service'],
        },
      ).sources.single.excludedIdentityLabels,
      {'service'},
    );
  });

  test('activation_without_a_usable_credential', () {
    for (final invalid in [
      [for (var i = 1; i <= 5; i++) credential(i)],
      [credential(1), credential(1)],
      [credential(1, after: '2026-11-17T00:00:00Z')],
      [
        credential(
          1,
          before: '2026-11-20T00:00:00Z',
          after: '2026-11-20T00:00:00Z',
        ),
      ],
    ]) {
      expect(
        () => parse(fields: {'credentials': invalid}),
        throwsA(isA<BootstrapError>()),
      );
    }
    expect(
      parse(
        fields: {
          'credentials': [credential(1, before: '2026-11-19T00:00:00Z')],
        },
      ).sources.single.credentials.single.notBefore,
      DateTime.utc(2026, 11, 19),
    );
  });

  test('undeclared_or_uuid_shaped_namespace', () {
    expect(
      () => parse(fields: {'namespace': 'shared'}),
      field('sources[0].namespace'),
    );
    expect(() => parse(namespaces: [source]), field('namespaces[0]'));
    expect(parse().sources.single.namespace, source);
    expect(
      parse(
        fields: {'namespace': 'shared'},
        namespaces: ['shared'],
      ).sources.single.namespace,
      'shared',
    );
  });

  test(
    'v1 maps to one bearer credential and preserves its legacy namespace',
    () {
      final legacy = IngestBootstrap.parse(
        {
          'format_version': 1,
          'revision': 1,
          'outputs': <Object?>[],
          'sources': [
            {
              'id': source,
              'enabled': true,
              'token_ref': 'key1',
              'namespace': 'legacy',
              'output_ids': <String>[],
            },
          ],
        },
        material,
        runMode: 'test',
      );
      final mapped = legacy.sources.single;
      expect(mapped.kind.name, 'alertmanager');
      expect(mapped.namespace, 'legacy');
      expect(mapped.credentials.single.type.name, 'bearer');
      expect(mapped.credentials.single.reference, 'key1');
      expect(mapped.rateLimit!.perSecond, 20);
      expect(mapped.rateLimit!.burst, 40);
      final snapshot = jsonDecode(legacy.publicJson) as Map<String, Object?>;
      expect(snapshot['format_version'], 2);
      expect(legacy.publicJson, isNot(contains(material['key1']!)));
    },
  );

  test('rate limits accept endpoints and reject out-of-range parameters', () {
    final rate = parse(
      fields: {
        'rate_limit': {'per_second': 1000, 'burst': 10000},
      },
    ).sources.single.rateLimit!;
    expect((rate.perSecond, rate.burst), (1000, 10000));
    for (final (perSecond, burst, path) in [
      (0, 1, 'per_second'),
      (1001, 1, 'per_second'),
      (1, 0, 'burst'),
      (1, 10001, 'burst'),
    ]) {
      expect(
        () => parse(
          fields: {
            'rate_limit': {'per_second': perSecond, 'burst': burst},
          },
        ),
        field('sources[0].rate_limit.$path'),
      );
    }
  });
}
