import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/correlation/correlation_document.dart';
import 'package:correlia_server/src/correlation/correlation_evaluation.dart';
import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'fixture.dart';

const _host = {'kind': 'same_host'};
const _service = {'kind': 'same_service'};
const _fields = {
  'kind': 'fields',
  'fields': ['identity_fields.host', 'identity_fields.service'],
};

Future<List<CorrelationDecision>> evaluate(
  List<Map<String, Object?>> rules,
  CanonicalEvent event,
) => evaluateCorrelationRules(
  CorrelationDocument.parse(correlationSection(rules)),
  event,
  regexTest: (_, _) => throw StateError('unexpected regex'),
);

Future<CorrelationMatch> _match(
  Map<String, Object?> grouping,
  CanonicalEvent event,
) async =>
    (await evaluate([correlationRule('r', grouping)], event)).single
        as CorrelationMatch;

void main() {
  group('reopen window', () {
    IngestBootstrap publish(Object? reopen) => IngestBootstrap.parse(
      {
        'format_version': 2,
        'revision': 1,
        'sources': <Object?>[],
        'outputs': <Object?>[],
        'correlation': correlationSection([
          correlationRule('r', _host, reopen: reopen),
        ]),
      },
      <String, Object?>{},
      runMode: 'test',
    );

    // The snapshot ID of this configuration before `reopen_seconds` existed.
    const beforeTheField =
        'ecd0d962e87cbe3a1efe5dedb85ff5ce59756feee3942456849d4924f3b5ad30';

    test('default_and_explicit_default_canonicalize', () {
      final omitted = publish(null);
      final explicit = publish(300);
      expect(explicit.publicJson, omitted.publicJson);
      expect(omitted.snapshotId, beforeTheField);
      expect(explicit.snapshotId, beforeTheField);
      expect(omitted.publicJson, isNot(contains('reopen_seconds')));
      final rule = CorrelationDocument.parse(
        correlationSection([correlationRule('r', _host)]),
      ).rules.single;
      expect(rule.reopenSeconds, 300);
    });

    test('zero_is_kept', () {
      final zero = publish(0);
      expect(zero.publicJson, contains('"reopen_seconds":0'));
      expect(zero.snapshotId, isNot(beforeTheField));
      final doc = CorrelationDocument.parse(
        correlationSection([correlationRule('r', _host, reopen: 0)]),
      );
      expect(doc.rules.single.reopenSeconds, 0);
      final stored = CorrelationDocument.parse(
        jsonDecode(jsonEncode(doc.snapshotJson)),
        fromSnapshot: true,
      );
      expect(stored.rules.single.reopenSeconds, 0);
    });

    test('invalid_window', () {
      for (final bad in <Object?>[-1, 1.5, '300', 2147483648]) {
        expect(
          () => CorrelationDocument.parse(
            correlationSection([correlationRule('r', _host, reopen: bad)]),
          ),
          throwsA(
            isA<CorrelationDocumentError>()
                .having(
                  (e) => e.field,
                  'field',
                  'correlation.rules[0].reopen_seconds',
                )
                .having((e) => e.code, 'code', 'integer_range'),
          ),
          reason: '$bad',
        );
      }
    });
  });

  test('AS1 JSON and YAML preserve keys', () async {
    // The bytes and ID of this configuration before `team` existed.
    const omitted =
        '{"format_version":2,"revision":1,"sources":[],"outputs":[],"correlation":{"language":"matcher","rules":[{"group_by":{"field":"identity_fields.host","kind":"same_host"},"id":"r","priority":0,"threshold":{"count":3,"unit":"distinct_active_alerts"},"when":{"field":"summary","op":"exists"}}],"version":1}}';
    const omittedId =
        'ecd0d962e87cbe3a1efe5dedb85ff5ce59756feee3942456849d4924f3b5ad30';
    final root = await Directory.systemTemp.createTemp('correlia-team-rule-');
    addTearDown(() => root.delete(recursive: true));
    Future<IngestBootstrap> load(String name, String text) async {
      final file = File('${root.path}/$name');
      await file.writeAsString(text);
      return (await IngestBootstrap.load({
        'CORRELIA_INGEST_CONFIG': file.path,
      }, runMode: 'test'))!;
    }

    final ids = <String>{};
    for (final version in [2, 3]) {
      for (final team in [
        null,
        'payments',
        'Payments',
        ' payments ',
        'null',
        '7',
        'cafe\u0301',
        'caf\u00e9',
      ]) {
        final json = await load(
          'config.json',
          jsonEncode({
            'format_version': version,
            'revision': 1,
            'sources': <Object?>[],
            'outputs': <Object?>[],
            'correlation': correlationSection([
              correlationRule('r', _host, team: team),
            ]),
          }),
        );
        final yaml = await load('config.yaml', """
format_version: $version
revision: 1
sources: []
outputs: []
correlation:
  language: matcher
  version: 1
  rules:
    - id: r
${team == null ? '' : "      team: '$team'\n"}      when: {field: summary, op: exists}
      group_by: {kind: same_host}
      threshold: {count: 3}
""");
        expect(yaml.publicJson, json.publicJson);
        expect(yaml.snapshotId, json.snapshotId);
        ids.add(json.snapshotId);
        if (team == null) {
          expect(json.publicJson, omitted);
          expect(json.snapshotId, omittedId);
        }
        expect(json.correlation.rules.single.team, team);
        final stored = CorrelationDocument.parse(
          (jsonDecode(json.publicJson) as Map<String, Object?>)['correlation'],
          fromSnapshot: true,
        );
        expect(stored.rules.single.team, team);
        expect(stored.snapshotJson, json.correlation.snapshotJson);
      }
    }
    expect(ids, hasLength(8));

    final event = correlationEvent();
    final [red, blue] = await evaluate([
      correlationRule('r', _host, team: 'red'),
      correlationRule('other', _host, team: 'blue'),
    ], event);
    expect(
      (red as CorrelationMatch).key.digest,
      (await _match(_host, event)).key.digest,
    );
    expect((blue as CorrelationMatch).key.digest, red.key.digest);
  });

  test('AS2 Malformed assignment', () {
    for (final (index, bad) in <Object?>[
      null,
      7,
      true,
      ['secret-team'],
      {'key': 'secret-team'},
      '',
      jsonDecode(r'"secret-team\ud800"'),
      jsonDecode(r'"\udc00secret-team"'),
      'secret-team\u0000',
    ].indexed) {
      final section = correlationSection([
        correlationRule('first', _host),
        {...correlationRule('second', _host), 'team': bad},
      ]);
      for (final stored in [false, true]) {
        expect(
          () => CorrelationDocument.parse(section, fromSnapshot: stored),
          throwsA(
            isA<CorrelationDocumentError>()
                .having((e) => e.field, 'field', 'correlation.rules[1].team')
                .having((e) => e.code, 'code', 'invalid_team'),
          ),
          reason: 'case $index',
        );
      }
      expect(
        () => IngestBootstrap.parse(
          {
            'format_version': 2,
            'revision': 1,
            'sources': <Object?>[],
            'outputs': <Object?>[],
            'correlation': section,
          },
          <String, Object?>{},
          runMode: 'test',
        ),
        throwsA(
          isA<BootstrapError>().having(
            (e) => '$e',
            'message',
            'ingest bootstrap config correlation.rules[1].team: invalid_team',
          ),
        ),
        reason: 'case $index',
      );
    }
  });

  test('section size limit applies to the canonical snapshot too', () {
    Map<String, Object?> section(int leaves) => correlationSection([
      for (var index = 0; index < 31; index++)
        correlationRule(
          'rule-$index',
          _host,
          when: {
            'all': List.filled(leaves, {'field': 'summary', 'op': 'exists'}),
          },
        ),
    ]);
    expect(
      () => CorrelationDocument.parse(section(41)),
      throwsA(
        isA<CorrelationDocumentError>().having(
          (e) => e.code,
          'code',
          'shape_bound',
        ),
      ),
    );
    final doc = CorrelationDocument.parse(section(40));
    final roundTrip = CorrelationDocument.parse(
      jsonDecode(jsonEncode(doc.snapshotJson)),
      fromSnapshot: true,
    );
    expect(
      roundTrip.rules.map((rule) => rule.id),
      doc.rules.map((rule) => rule.id),
    );
  });

  test('selects all eligible rules by priority then file order', () async {
    final got = await evaluate([
      correlationRule('tie-one', _host),
      correlationRule('first', _host, priority: 2),
      correlationRule('tie-two', _service, priority: 0),
    ], correlationEvent());
    expect(got.every((item) => item is CorrelationMatch), isTrue);
    expect(got.map((item) => item.rule.id), ['first', 'tie-one', 'tie-two']);
  });

  test('missing grouping does not suppress later rules', () async {
    final got = await evaluate([
      correlationRule('service', _service, priority: 2),
      correlationRule('host', _host),
    ], correlationEvent(service: null));
    expect(got.first, isA<CorrelationMissingGroup>());
    expect(got.last, isA<CorrelationMatch>());
    expect(got.last.rule.id, 'host');
  });

  test('ID-1 distinguishes delimiter-bearing tuples', () async {
    final a = (await _match(
      _fields,
      correlationEvent(host: 'a|service=b', service: 'c'),
    )).key;
    final b = (await _match(
      _fields,
      correlationEvent(host: 'a', service: 'b|service=c'),
    )).key;
    expect(
      a.digest,
      '32b726beb4ecc3679cca9a513f7a46d4f479877b92987dd283c22e1d1fa17a54',
    );
    expect(b.digest, isNot(a.digest));
    expect(a.parts.map((part) => part.value), ['a|service=b', 'c']);
    expect(b.parts.map((part) => part.value), ['a', 'b|service=c']);
  });

  test('reevaluating an earlier grouping keeps its key', () async {
    final event = correlationEvent();
    final before = (await _match(_host, event)).key.digest;
    final after = (await _match(_fields, event)).key.digest;
    expect(after, isNot(before));
    expect((await _match(_host, event)).key.digest, before);
  });

  test('distinguishes digest form from inline digest text', () async {
    final digest = IdentityComponent.fromText('a' * 1500);
    final a = (await _match(
      _host,
      correlationEvent(identity: {'host': digest}),
    )).key;
    final b = (await _match(
      _host,
      correlationEvent(host: a.parts.single.value),
    )).key;
    expect(a.parts.single.isDigest, isTrue);
    expect(b.parts.single.isDigest, isFalse);
    expect(a.digest, isNot(b.digest));
  });

  test('display truncation does not truncate identity', () async {
    const group = {
      'kind': 'same_labels',
      'keys': ['label'],
    };
    final prefix = 'x' * 256;
    final a = (await _match(
      group,
      correlationEvent(labels: {'label': '${prefix}A'}),
    )).key;
    final b = (await _match(
      group,
      correlationEvent(labels: {'label': '${prefix}B'}),
    )).key;
    expect(a.parts.single.truncated, isTrue);
    expect(b.parts.single.truncated, isTrue);
    expect(a.parts.single.value, b.parts.single.value);
    expect(a.digest, isNot(b.digest));
  });

  test('same service groups across hosts', () async {
    final a = correlationEvent(host: 'a');
    final b = correlationEvent(host: 'b');
    expect(
      (await _match(_service, a)).key.digest,
      (await _match(_service, b)).key.digest,
    );
    expect(
      (await _match(_host, a)).key.digest,
      isNot((await _match(_host, b)).key.digest),
    );
  });

  test('label-set keys ignore other labels and map order', () async {
    const group = {
      'kind': 'same_labels',
      'keys': ['site', 'tier'],
    };
    final a = correlationEvent(
      labels: {'site': 'eu', 'tier': 'db', 'other': '1'},
    );
    final b = correlationEvent(
      labels: {'tier': 'db', 'other': '2', 'site': 'eu'},
    );
    expect(
      (await _match(group, a)).key.digest,
      (await _match(group, b)).key.digest,
    );
  });

  test('host-only event reports missing service', () async {
    final result = await evaluate([
      correlationRule('r', _service),
    ], correlationEvent(service: null));
    expect(
      (result.single as CorrelationMissingGroup).selector,
      'identity_fields.service',
    );
  });

  test('empty and missing labels have different outcomes', () async {
    const group = {
      'kind': 'same_labels',
      'keys': ['site'],
    };
    final rule = [correlationRule('r', group)];
    final have = (await evaluate(
      rule,
      correlationEvent(labels: {'site': ''}),
    )).single;
    final missing = (await evaluate(rule, correlationEvent())).single;
    expect((have as CorrelationMatch).key.parts.single.value, '');
    expect((missing as CorrelationMissingGroup).selector, 'labels.site');
  });

  test('helpers scope by namespace unless allowed to share', () async {
    final a = correlationEvent(labels: {'site': 'eu'});
    final b = correlationEvent(namespace: 'other', labels: {'site': 'eu'});
    for (final group in [
      _host,
      _service,
      {
        'kind': 'same_labels',
        'keys': ['site'],
      },
    ]) {
      expect(
        (await _match(group, a)).key.digest,
        isNot((await _match(group, b)).key.digest),
      );
      if (group['kind'] != 'same_host') {
        final shared = {...group, 'across_namespaces': true};
        expect(
          (await _match(shared, a)).key.digest,
          (await _match(shared, b)).key.digest,
        );
      }
    }
  });

  test('explicit instance label supplies host identity', () async {
    const group = {'kind': 'same_host', 'field': 'labels.instance'};
    final a = correlationEvent(
      host: null,
      service: 'redis',
      labels: {'instance': 'x'},
    );
    final b = correlationEvent(
      host: null,
      service: 'disk',
      labels: {'instance': 'x'},
    );
    expect(
      (await _match(group, a)).key.digest,
      (await _match(group, b)).key.digest,
    );
  });

  test(
    'documented YAML examples match Icinga and Alertmanager fields',
    () async {
      final doc = File('../docs/ingest-pipeline.md').readAsStringSync();
      final yaml = RegExp(
        r'```yaml correlation-example\n([\s\S]*?)\n```',
      ).firstMatch(doc)!.group(1)!;
      final config =
          jsonDecode(jsonEncode(loadYaml(yaml))) as Map<String, Object?>;
      final document = CorrelationDocument.parse(config['correlation']);
      Future<List<CorrelationMatch>> matches(CanonicalEvent event) async =>
          (await evaluateCorrelationRules(
            document,
            event,
            regexTest: (_, _) => throw StateError('unexpected regex'),
          )).whereType<CorrelationMatch>().toList();
      final icinga = (await matches(correlationEvent())).single;
      final alertmanager = (await matches(
        correlationEvent(
          sourceKind: 'alertmanager',
          labels: {'alertname': 'RedisDown', 'cluster': 'one', 'instance': 'a'},
        ),
      )).single;
      expect(icinga.rule.id, 'icinga-host');
      expect(icinga.key.parts.single.value, 'host-a');
      expect(alertmanager.rule.id, 'redis-across-hosts');
      expect(alertmanager.key.parts.map((part) => part.value), [
        'RedisDown',
        'one',
      ]);
    },
  );
}
