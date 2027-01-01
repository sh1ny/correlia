@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';

import 'package:correlia_server/src/correlation/correlation_document.dart';
import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:correlia_server/src/schema/schema_steps.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/icinga2_pipeline.dart' show clearPipelineTables;
import '../support/postgres_lock_witness.dart';
import '../support/secret_fixture.dart';
import '../support/storage_budget.dart';
import '../unit/correlation/fixture.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;
import 'ingest_config_test.dart' as fixtures;
import 'pipeline_test.dart' as pipeline;

const _labels = {
  'kind': 'same_labels',
  'keys': ['site', 'tier'],
};

Map<String, Object?> _rules({int count = 3}) => correlationSection([
  correlationRule('r', _labels, threshold: {'count': count}),
]);

Map<String, Object?> _config(
  int revision, {
  Object? correlation,
  ({String? id})? expected,
}) => {
  'format_version': 2,
  'revision': revision,
  'sources': [
    {
      'id': fixtures.sourceId,
      'enabled': true,
      'kind': 'alertmanager',
      'credentials': [
        {'ref': 'token', 'type': 'bearer'},
      ],
      'output_ids': <Object?>[],
    },
  ],
  'outputs': <Object?>[],
  if (expected != null) 'expected_active_snapshot': expected.id,
  'correlation': ?correlation,
};

Matcher _bootstrapError(String field, String code) => isA<BootstrapError>()
    .having((error) => error.field, 'field', field)
    .having((error) => error.code, 'code', code);

final _outdated = throwsA(
  isA<DatabaseQueryException>()
      .having((e) => e.code, 'SQLSTATE', '55000')
      .having((e) => e.message, 'message', 'outdated configuration publisher'),
);

/// Writes revision [revision] as an old or current publisher whose
/// expectation of the active snapshot is right.
Future<void> _publishAs(
  Session session,
  String? version,
  Object? correlation, {
  int revision = 2,
  Future<void> Function(Transaction)? beforeCommit,
}) => session.db.transaction((tx) async {
  await session.db.unsafeQuery(
    'SELECT pg_advisory_xact_lock(1129271884)',
    transaction: tx,
  );
  if (version != null) {
    await session.db.unsafeSimpleExecute(
      "SET LOCAL correlia.publisher_version = '$version'",
      transaction: tx,
    );
  }
  final json = jsonEncode({
    ..._config(revision, correlation: correlation),
  });
  await session.db.unsafeExecute(
    '''INSERT INTO ingest_config_snapshot ("snapshotId",revision,"publicJson")
        VALUES ('publisher-$version-$revision',$revision,@json)''',
    parameters: QueryParameters.named({'json': json}),
    transaction: tx,
  );
  await session.db.unsafeExecute(
    '''INSERT INTO ingest_active_config (singleton,"snapshotId")
        VALUES (1,'publisher-$version-$revision')
        ON CONFLICT (singleton) DO UPDATE SET "snapshotId"=excluded."snapshotId"''',
    transaction: tx,
  );
  await beforeCommit?.call(tx);
});

/// Checks that publisher [version] can write neither a snapshot nor a secret
/// commitment, and that nothing it tried stays.
Future<void> _refusesPublisher(
  Session session,
  String? version, {
  required int revision,
}) async {
  Future<List<Object?>> stored() async => [
    for (final table in [
      'ingest_active_config',
      'team',
      'ingest_config_snapshot',
      'ingest_secret_commitment',
      'raw_inbox',
    ])
      for (final row in await session.db.unsafeQuery(
        'SELECT to_jsonb(t)::text FROM $table t ORDER BY 1',
      ))
        row[0],
  ];
  final before = await stored();
  await expectLater(
    _publishAs(session, version, _rules(), revision: revision),
    _outdated,
  );
  // The secret inventory has a trigger of its own.
  await expectLater(
    session.db.transaction((tx) async {
      if (version != null) {
        await session.db.unsafeSimpleExecute(
          "SET LOCAL correlia.publisher_version = '$version'",
          transaction: tx,
        );
      }
      await session.db.unsafeExecute(
        '''INSERT INTO ingest_secret_commitment (reference,digest)
            VALUES ('old','${'0' * 64}')''',
        transaction: tx,
      );
    }),
    _outdated,
  );
  expect(await stored(), before, reason: 'version $version');
}

void main() {
  final cluster = LockWitnessCluster();
  tearDownAll(cluster.close);
  withServerpod(
    'correlation rule publication',
    (builder, _) {
      late Session session;
      late IngestConfigRepository repository;

      setUp(() async {
        session = builder.build();
        addTearDown(session.close);
        await clearPipelineTables(session);
        repository = IngestConfigRepository(
          session,
          secretStore: testSecretStore,
        );
      });

      Future<IngestBootstrap> publish(Map<String, Object?> config) =>
          repository.publishConfig(
            config,
            {'token': fixtures.token(7)},
            runMode: 'test',
            clock: () => pipeline.now,
          );

      test('publishes and restores while retaining an old raw pin', () async {
        final original = await publish(
          _config(1, correlation: _rules(), expected: (id: null)),
        );
        await pipeline.seed(session, [
          payload.alert(startsAt: pipeline.now.toIso8601String()),
        ], observed: pipeline.now);
        expect(
          await PipelineRepository(
            session,
            elapsedForTest: () => Duration.zero,
          ).pinOne(),
          isTrue,
        );
        final edited = await publish(
          _config(
            2,
            correlation: _rules(count: 5),
            expected: (id: original.snapshotId),
          ),
        );
        final restored = await publish(
          _config(3, correlation: _rules(), expected: (id: edited.snapshotId)),
        );
        expect(
          (await repository.activeSnapshot())?['snapshotId'],
          restored.snapshotId,
        );
        final rows = await session.db.unsafeQuery(
          'SELECT config_snapshot_id FROM raw_inbox',
        );
        expect(rows.single[0], original.snapshotId);
        final stored = await repository.snapshot(original.snapshotId);
        final rule = CorrelationDocument.parse(
          stored['correlation'],
          fromSnapshot: true,
        ).rules.single;
        expect(rule.threshold.count, 3);
        expect(
          (await repository.snapshot(restored.snapshotId))['correlation'],
          stored['correlation'],
        );
      });

      test('guards correlation additions edits and removals', () async {
        final bare = await publish(_config(1));
        for (final (candidate, error) in [
          (_config(2, correlation: _rules()), 'required'),
          (
            _config(2, correlation: _rules(), expected: (id: null)),
            'snapshot_mismatch',
          ),
        ]) {
          await expectLater(
            publish(candidate),
            throwsA(_bootstrapError('expected_active_snapshot', error)),
          );
        }
        expect(
          (await repository.activeSnapshot())?['snapshotId'],
          bare.snapshotId,
        );
        final active = await publish(
          _config(2, correlation: _rules(), expected: (id: bare.snapshotId)),
        );
        for (final correlation in [
          _rules(count: 8),
          null,
          correlationSection([]),
        ]) {
          await expectLater(
            publish(_config(3, correlation: correlation)),
            throwsA(_bootstrapError('expected_active_snapshot', 'required')),
          );
          expect(
            (await repository.activeSnapshot())?['snapshotId'],
            active.snapshotId,
          );
        }
        final removed = await publish(
          _config(3, expected: (id: active.snapshotId)),
        );
        expect(
          (await repository.snapshot(
            removed.snapshotId,
          )).containsKey('correlation'),
          isFalse,
        );
      });

      test(
        'explicit defaults and label order preserve snapshot identity',
        () async {
          final first = await publish(
            _config(1, correlation: _rules(), expected: (id: null)),
          );
          final same = await publish(
            _config(
              1,
              correlation: correlationSection([
                correlationRule(
                  'r',
                  {
                    'kind': 'same_labels',
                    'keys': ['tier', 'site'],
                    'across_namespaces': false,
                  },
                  priority: 0,
                  threshold: {'count': 3, 'unit': 'distinct_active_alerts'},
                ),
              ]),
            ),
          );
          expect(same.snapshotId, first.snapshotId);
          expect(same.publicJson, first.publicJson);
        },
      );

      test('snapshot selectors round trip through JSONB', () async {
        const key = 'site\u0000!^~';
        const selector = 'labels.$key';
        final active = await publish(
          _config(
            1,
            expected: (id: null),
            correlation: correlationSection([
              correlationRule('fields', {
                'kind': 'fields',
                'fields': [selector],
              }),
              correlationRule('host', {'kind': 'same_host', 'field': selector}),
              correlationRule('service', {
                'kind': 'same_service',
                'field': selector,
              }),
              correlationRule(
                'labels',
                {
                  'kind': 'same_labels',
                  'keys': [key],
                },
                threshold: {
                  'count': 2,
                  'unit': 'distinct_hosts',
                  'host_field': selector,
                },
              ),
            ]),
          ),
        );
        // Stream admission reads the sources by casting the whole snapshot.
        final rows = await session.db.unsafeQuery('''
          SELECT source->>'id'
          FROM ingest_active_config a JOIN ingest_config_snapshot c USING ("snapshotId")
          CROSS JOIN LATERAL jsonb_array_elements(c."publicJson"::jsonb->'sources') source
          WHERE a.singleton=1
        ''');
        expect(rows.single[0], fixtures.sourceId);
        final stored = await repository.snapshot(active.snapshotId);
        final rules = CorrelationDocument.parse(
          stored['correlation'],
          fromSnapshot: true,
        ).rules;
        final event = correlationEvent(labels: {key: 'actual'});
        for (final rule in rules) {
          expect(
            rule.grouping.selectors.single.read(event)?.display(selector).value,
            'actual',
            reason: rule.id,
          );
        }
        expect(rules.last.threshold.hostField!.path, selector);
        expect(
          rules.last.threshold.contribution(
            event,
            activeMember: true,
            applied: true,
          ),
          isNotNull,
        );
      });

      test('invalid correlation cannot activate', () async {
        final active = await publish(_config(1));
        final valid = correlationRule('r', _labels);
        for (final (rules, field) in [
          ([valid, valid], 'correlation.rules[1].id'),
          (
            [
              valid,
              {
                ...valid,
                'id': 'bad',
                'when': {'field': 'bogus', 'op': 'exists'},
              },
            ],
            'correlation.rules[1].when',
          ),
          (
            [valid, correlationRule('bad', _labels, cap: 0)],
            'correlation.rules[1].max_open_seconds',
          ),
          for (final window in <Object?>[-1, 1.5, '300', 2147483648])
            (
              [valid, correlationRule('bad', _labels, reopen: window)],
              'correlation.rules[1].reopen_seconds',
            ),
        ]) {
          await expectLater(
            publish(
              _config(
                2,
                expected: (id: active.snapshotId),
                correlation: correlationSection(rules),
              ),
            ),
            throwsA(
              isA<BootstrapError>().having((e) => e.field, 'field', field),
            ),
          );
          expect(
            (await repository.activeSnapshot())?['snapshotId'],
            active.snapshotId,
          );
        }
      });

      /// Every table that a publication writes, as text.
      Future<List<String>> published() async => [
        for (final table in [
          'team',
          'ingest_active_config',
          'ingest_config_snapshot',
          'ingest_source',
          'ingest_source_credential',
          'ingest_secret_commitment',
          'secret_record',
        ])
          for (final row in await session.db.unsafeQuery(
            'SELECT to_jsonb(t)::text FROM $table t ORDER BY 1',
          ))
            '$table ${row[0]}',
      ];

      Future<void> register(String key) async {
        addTearDown(() => session.db.unsafeExecute('DELETE FROM team'));
        await session.db.unsafeExecute(
          'INSERT INTO team(key,name) VALUES (@key,@name)',
          parameters: QueryParameters.named({
            'key': key,
            'name': 'Name of $key',
          }),
        );
      }

      Map<String, Object?> teams(Map<String, int> priorities) =>
          correlationSection([
            for (final (index, MapEntry(:key, :value))
                in priorities.entries.indexed)
              correlationRule('r$index', _labels, priority: value, team: key),
          ]);

      test('AS3 First missing key', () async {
        Matcher unknown(int index) => throwsA(
          isA<BootstrapError>().having(
            (e) => '$e',
            'message',
            'ingest bootstrap config correlation.rules[$index].team: '
                'unknown_team',
          ),
        );
        // Nothing is registered or active yet.
        var before = await published();
        for (final entry in [publish, null]) {
          final config = _config(
            1,
            correlation: teams({'payments': 0}),
            expected: (id: null),
          );
          await expectLater(
            entry != null
                ? entry(config)
                : repository.publish(
                    IngestBootstrap.parse(
                      config,
                      {'token': fixtures.token(7)},
                      runMode: 'test',
                    ),
                  ),
            unknown(0),
          );
          expect(await published(), before);
        }

        await register('payments');
        final active = await publish(
          _config(1, correlation: _rules(), expected: (id: null)),
        );
        before = await published();
        for (final (priorities, index) in [
          ({'payments': 0, 'first': 1, 'second': 9}, 1),
          ({'second': 1, 'first': 9}, 0),
          ({'Name of payments': 0}, 0),
          ({'Payments': 0}, 0),
          ({' payments': 0}, 0),
          ({'payments ': 0}, 0),
          ({'payment': 0}, 0),
        ]) {
          await expectLater(
            repository.publishConfig(
              _config(
                2,
                correlation: teams(priorities),
                expected: (id: active.snapshotId),
              ),
              // An import that would change the secret tables.
              {'token': fixtures.token(8)},
              runMode: 'test',
            ),
            unknown(index),
          );
          expect(await published(), before);
        }
        // The guard and the revision are checked first.
        for (final (revision, expected, code) in [
          (2, null, 'required'),
          (2, (id: null), 'snapshot_mismatch'),
        ]) {
          await expectLater(
            publish(
              _config(
                revision,
                correlation: teams({'first': 0}),
                expected: expected,
              ),
            ),
            throwsA(_bootstrapError('expected_active_snapshot', code)),
          );
        }
        await expectLater(
          publish(
            _config(
              1,
              correlation: teams({'first': 0}),
              expected: (id: active.snapshotId),
            ),
          ),
          throwsA(isA<SnapshotActivationError>()),
        );
        expect(await published(), before);
      });

      test('AS4 Guarded restore', () async {
        await register('payments');
        await register('storage');
        // Counters can still hold an earlier transaction, so compare two reads.
        final looked = <int>[];
        var earlier = 0;
        Future<int> scans(Transaction tx) async =>
            (await session.db.unsafeQuery(
                  """SELECT (seq_scan+coalesce(idx_scan,0))::int
                  FROM pg_stat_xact_user_tables WHERE relname='team'""",
                  transaction: tx,
                )).single[0]
                as int;
        final counting = IngestConfigRepository(
          session,
          secretStore: testSecretStore,
          beforeActiveLockForTest: (tx) async => earlier = await scans(tx),
          beforeInventoryForTest: (tx) async =>
              looked.add(await scans(tx) - earlier),
        );
        Future<IngestBootstrap> run(
          int revision,
          Map<String, Object?>? rules,
          String? expected,
        ) => counting.publishConfig(
          _config(revision, correlation: rules, expected: (id: expected)),
          {'token': fixtures.token(7)},
          runMode: 'test',
          clock: () => pipeline.now,
        );
        final assigned = teams({'payments': 0});
        final first = await run(1, assigned, null);
        await pipeline.seed(session, [
          payload.alert(startsAt: pipeline.now.toIso8601String()),
        ], observed: pipeline.now);
        expect(
          await PipelineRepository(
            session,
            elapsedForTest: () => Duration.zero,
          ).pinOne(),
          isTrue,
        );
        Future<void> isActive(IngestBootstrap input) async {
          final active = await repository.activeSnapshot();
          expect(active?['snapshotId'], input.snapshotId);
        }

        // An exact restart changes nothing, even with a stale expectation.
        final before = await published();
        expect((await run(1, assigned, null)).snapshotId, first.snapshotId);
        expect(await published(), before);
        for (final change in [
          teams({'storage': 0}),
          _rules(),
        ]) {
          await expectLater(
            run(2, change, null),
            throwsA(
              _bootstrapError('expected_active_snapshot', 'snapshot_mismatch'),
            ),
          );
        }
        await isActive(first);
        final edited = await run(2, teams({'storage': 0}), first.snapshotId);
        await isActive(edited);
        looked.clear();
        final removed = await run(3, _rules(), edited.snapshotId);
        expect(looked, [0]);
        await isActive(removed);
        await session.db.unsafeExecute("DELETE FROM team WHERE key='payments'");
        await expectLater(
          run(4, assigned, removed.snapshotId),
          throwsA(_bootstrapError('correlation.rules[0].team', 'unknown_team')),
        );
        await isActive(removed);
        await register('payments');
        final restored = await run(4, assigned, removed.snapshotId);
        await isActive(restored);
        expect(restored.snapshotId, isNot(first.snapshotId));
        final pins = await session.db.unsafeQuery(
          'SELECT config_snapshot_id FROM raw_inbox',
        );
        expect(pins.single[0], first.snapshotId);

        // Many rules share one lookup, and a restart repeats the check.
        looked.clear();
        final many = correlationSection([
          for (var i = 0; i < 32; i++)
            correlationRule(
              'r$i',
              _labels,
              team: i.isEven ? 'payments' : 'storage',
            ),
        ]);
        await run(5, many, restored.snapshotId);
        await run(5, many, restored.snapshotId);
        // One statement scans the index at most once for each distinct key.
        expect(looked, [inInclusiveRange(1, 2), inInclusiveRange(1, 2)]);
        await session.db.unsafeExecute("DELETE FROM team WHERE key='storage'");
        await expectLater(
          run(5, many, restored.snapshotId),
          throwsA(_bootstrapError('correlation.rules[1].team', 'unknown_team')),
        );
      });

      test('publisher version three cannot remove correlation', () async {
        final active = await publish(
          _config(1, correlation: _rules(), expected: (id: null)),
        );
        await expectLater(
          session.db.transaction((tx) async {
            await session.db.unsafeQuery(
              'SELECT pg_advisory_xact_lock(1129271884)',
              transaction: tx,
            );
            await session.db.unsafeSimpleExecute(
              "SET LOCAL correlia.publisher_version = '3'",
              transaction: tx,
            );
            await session.db.unsafeExecute('''
            INSERT INTO ingest_config_snapshot ("snapshotId",revision,"publicJson")
            VALUES ('previous-publisher',2,'{"format_version":2,"revision":2,"sources":[],"outputs":[]}');
          ''', transaction: tx);
            await session.db.unsafeExecute('''
            UPDATE ingest_active_config SET "snapshotId"='previous-publisher' WHERE singleton=1;
          ''', transaction: tx);
          }),
          throwsA(
            isA<DatabaseQueryException>().having(
              (e) => e.code,
              'SQLSTATE',
              '55000',
            ),
          ),
        );
        expect(
          (await repository.activeSnapshot())?['snapshotId'],
          active.snapshotId,
        );
      });

      Future<int> activeReopenSeconds() async {
        final active = await repository.activeSnapshot();
        final snapshot = await repository.snapshot(
          active!['snapshotId']! as String,
        );
        return CorrelationDocument.parse(
          snapshot['correlation'],
          fromSnapshot: true,
        ).rules.single.reopenSeconds;
      }

      test('the_previous_publisher_cannot_erase_a_reopen_window', () async {
        final active = await publish(
          _config(
            1,
            correlation: correlationSection([
              correlationRule('r', _labels, reopen: 0),
            ]),
            expected: (id: null),
          ),
        );
        // The older file omits the field; a version-4 publisher would read the
        // rule with the default window.
        await expectLater(
          _publishAs(session, '4', _rules()),
          throwsA(
            isA<DatabaseQueryException>()
                .having((e) => e.code, 'SQLSTATE', '55000')
                .having(
                  (e) => e.message,
                  'message',
                  'outdated configuration publisher',
                ),
          ),
        );
        expect(
          (await repository.activeSnapshot())?['snapshotId'],
          active.snapshotId,
        );
        expect(await activeReopenSeconds(), 0);
      });

      test('a_published_default_window_keeps_the_snapshot_id', () async {
        Future<String> publishFresh(Object? reopen) async {
          await clearPipelineTables(session);
          final published = await publish(
            _config(
              1,
              correlation: correlationSection([
                correlationRule('r', _labels, reopen: reopen),
              ]),
              expected: (id: null),
            ),
          );
          expect(
            (await repository.activeSnapshot())?['snapshotId'],
            published.snapshotId,
          );
          return published.snapshotId;
        }

        final omitted = await publishFresh(null);
        final stored = await repository.snapshot(omitted);
        expect(jsonEncode(stored['correlation']), isNot(contains('reopen')));
        expect(await activeReopenSeconds(), 300);
        final explicit = await publishFresh(300);
        expect(explicit, omitted);
        expect(
          (await repository.snapshot(explicit))['correlation'],
          stored['correlation'],
        );
      });

      test('a_published_zero_window_is_kept', () async {
        final zero = await publish(
          _config(
            1,
            correlation: correlationSection([
              correlationRule('r', _labels, reopen: 0),
            ]),
            expected: (id: null),
          ),
        );
        final stored = await repository.snapshot(zero.snapshotId);
        expect(
          jsonEncode(stored['correlation']),
          contains('"reopen_seconds":0'),
        );
        expect(await activeReopenSeconds(), 0);
        await clearPipelineTables(session);
        final standard = await publish(
          _config(
            1,
            correlation: correlationSection([correlationRule('r', _labels)]),
            expected: (id: null),
          ),
        );
        expect(standard.snapshotId, isNot(zero.snapshotId));
      });

      test(
        'A version-5 publisher cannot erase incident subscriptions',
        () async {
          final active = await publish(
            _config(1, correlation: _rules(), expected: (id: null)),
          );
          await expectLater(
            _publishAs(session, '5', _rules()),
            throwsA(
              isA<DatabaseQueryException>().having(
                (e) => e.message,
                'message',
                'outdated configuration publisher',
              ),
            ),
          );
          expect(
            (await repository.activeSnapshot())?['snapshotId'],
            active.snapshotId,
          );
        },
      );

      test('AS5 An old publisher cannot erase assignment', () async {
        for (final version in [null, '6', '7']) {
          await _refusesPublisher(session, version, revision: 1);
        }
        await _publishAs(
          session,
          '8',
          correlationSection([
            {...correlationRule('r', _labels), 'team': 'payments'},
          ]),
          revision: 1,
        );
        expect(
          (await repository.activeSnapshot())?['snapshotId'],
          'publisher-8-1',
        );
        for (final version in [null, '6', '7']) {
          await _refusesPublisher(session, version, revision: 2);
        }
      });

      test('The current publisher changes the configuration', () async {
        expect(configurationPublisherVersion, 8);
        final first = await publish(
          _config(1, correlation: _rules(), expected: (id: null)),
        );
        await pipeline.seed(session, [
          payload.alert(startsAt: pipeline.now.toIso8601String()),
        ], observed: pipeline.now);
        expect(
          await PipelineRepository(
            session,
            elapsedForTest: () => Duration.zero,
          ).pinOne(),
          isTrue,
        );
        final second = await publish(
          _config(
            2,
            correlation: correlationSection([
              correlationRule('r', _labels, reopen: 60),
            ]),
            expected: (id: first.snapshotId),
          ),
        );
        final pins = await session.db.unsafeQuery(
          'SELECT config_snapshot_id FROM raw_inbox',
        );
        expect(pins.single[0], first.snapshotId);
        expect(
          (await repository.activeSnapshot())?['snapshotId'],
          second.snapshotId,
        );
        expect(await activeReopenSeconds(), 60);
        expect(
          (await repository.snapshot(first.snapshotId))['revision'],
          1,
        );
      });

      test(
        'earlier policy crosses after rule replacement or removal',
        () async {
          final earlier = await publish(
            _config(1, correlation: _rules(), expected: (id: null)),
          );
          final replacement = await publish(
            _config(
              2,
              correlation: _rules(count: 5),
              expected: (id: earlier.snapshotId),
            ),
          );
          Future<bool> crosses(String id) async {
            final snapshot = await repository.snapshot(id);
            final document = CorrelationDocument.parse(
              snapshot['correlation'],
              fromSnapshot: true,
            );
            return document.rules.single.threshold.crosses(
              previous: 2,
              current: 3,
            );
          }

          expect(await crosses(replacement.snapshotId), isFalse);
          expect(await crosses(earlier.snapshotId), isTrue);
          final removed = await publish(
            _config(3, expected: (id: replacement.snapshotId)),
          );
          expect(
            (await repository.activeSnapshot())?['snapshotId'],
            removed.snapshotId,
          );
          expect(await crosses(earlier.snapshotId), isTrue);
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
  withServerpod(
    'source name publisher cutover',
    (builder, _) {
      test('SN4 Publisher 8 cutover', () async {
        final session = builder.build();
        addTearDown(session.close);
        await applySchemaSteps(session, [
          for (final step in schemaSteps)
            if (step.version < 30) step,
        ]);
        await installStorageFixture(session, pipeline.now);
        await _publishAs(session, '7', _rules(), revision: 1);
        await pipeline.seed(session, [
          payload.alert(),
        ], observed: pipeline.now);
        await session.db.processFixtureRow(
          "UPDATE raw_inbox SET config_snapshot_id='publisher-7-1'",
        );

        final witness = await PostgresLockWitness.start(session);
        addTearDown(witness.close);
        final release = ContentionGate();
        final holding = Completer<LockActor>();
        final author = builder.build();
        final publisher = release.run(
          () => _publishAs(
            author,
            '7',
            _rules(),
            beforeCommit: (tx) async {
              holding.complete(await pooledLockActor(author, tx));
              await release.future;
            },
          ),
        );
        final blocker = await Future.any([
          holding.future,
          publisher.then<LockActor>(
            (_) => throw StateError('Publisher did not hold its transaction'),
          ),
        ]);
        final installer = builder.build();
        final entered = Completer<LockActor>();
        final cutover = release.run(
          () => applySchemaSteps(
            installer,
            [
              for (final step in schemaSteps)
                if (step.version <= 30) step,
            ],
            stepTimeoutInSecondsForTest: const Duration(minutes: 5).inSeconds,
            beforeStepForTest: (tx, step) async {
              expect(step.version, 30);
              entered.complete(
                await pooledLockActor(
                  installer,
                  tx,
                  waiter: SqlTimeouts.schemaStep,
                ),
              );
            },
          ),
        );
        try {
          final waiter = await Future.any([
            entered.future,
            cutover.then<LockActor>(
              (_) => throw StateError('Step 30 did not start'),
            ),
          ]);
          await witness.blockedBy(
            waiter,
            blocker,
            cutover,
            statement: 'pg_advisory_xact_lock(1129271884)',
            advisory: true,
          );
        } finally {
          await release.join();
        }
        // The publication that was first is kept, with the older pin.
        await publisher;
        await cutover;
        expect(
          (await session.db.unsafeQuery(
            '''SELECT a."snapshotId",r.config_snapshot_id
                FROM ingest_active_config a CROSS JOIN raw_inbox r''',
          )).single.toList(),
          ['publisher-7-2', 'publisher-7-1'],
        );
        for (final version in [null, '7']) {
          await _refusesPublisher(session, version, revision: 3);
        }
        await _publishAs(session, '8', _rules(), revision: 3);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: false,
    configOverride: cluster.override,
    testGroupTagsOverride: ['db'],
  );
}
