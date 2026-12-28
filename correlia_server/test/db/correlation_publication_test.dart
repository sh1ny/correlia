@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';

import 'package:correlia_server/src/correlation/correlation_document.dart';
import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/icinga2_pipeline.dart' show clearPipelineTables;
import '../support/secret_fixture.dart';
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

void main() {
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

      /// Writes revision [revision] as an old or current publisher whose
      /// expectation of the active snapshot is right.
      Future<void> publishAs(
        String? version,
        Object? correlation, {
        int revision = 2,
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
                  VALUES ('publisher-$version',$revision,@json)''',
          parameters: QueryParameters.named({'json': json}),
          transaction: tx,
        );
        await session.db.unsafeExecute(
          '''INSERT INTO ingest_active_config (singleton,"snapshotId")
                  VALUES (1,'publisher-$version')
                  ON CONFLICT (singleton) DO UPDATE SET "snapshotId"=excluded."snapshotId"''',
          transaction: tx,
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
          publishAs('4', _rules()),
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
            publishAs('5', _rules()),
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
        final outdated = throwsA(
          isA<DatabaseQueryException>()
              .having((e) => e.code, 'SQLSTATE', '55000')
              .having(
                (e) => e.message,
                'message',
                'outdated configuration publisher',
              ),
        );
        Future<List<Object?>> stored() async => [
          (await repository.activeSnapshot())?['snapshotId'],
          for (final table in [
            'team',
            'ingest_config_snapshot',
            'ingest_secret_commitment',
          ])
            await pipeline.count(session, table),
        ];
        Future<void> refuses(int revision) async {
          final before = await stored();
          for (final version in [null, '6']) {
            await expectLater(
              publishAs(version, _rules(), revision: revision),
              outdated,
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
              outdated,
            );
            expect(await stored(), before, reason: 'version $version');
          }
        }

        await refuses(1);
        await publishAs(
          '7',
          correlationSection([
            {...correlationRule('r', _labels), 'team': 'payments'},
          ]),
          revision: 1,
        );
        expect((await stored()).first, 'publisher-7');
        await refuses(2);
      });

      test('The current publisher changes the configuration', () async {
        expect(configurationPublisherVersion, 7);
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
}
