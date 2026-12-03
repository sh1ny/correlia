@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/ingest/ingest_startup.dart';
import 'package:correlia_server/src/matcher/matcher_document.dart';
import 'package:correlia_server/src/matcher/query_client.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:correlia_server/src/schema/schema_steps.dart';
import 'package:correlia_server/src/secrets/commitments.dart';
import 'package:correlia_server/src/simulator/rule_simulator.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/postgres_lock_witness.dart';
import '../support/secret_fixture.dart';
import '../unit/event/fixture.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;
import 'ingest_config_test.dart' as fixture;
import 'pipeline_test.dart' as support;

const _url = 'https://prom.example.com/api/v1/query';
const _source = 'aaaaaaaa-1111-4111-8111-aaaaaaaaaaaa';
const _publicationLock = 1129271884;
final _bearer = Uint8List.fromList(ascii.encode('x' * 32));
final _rotated = Uint8List.fromList(ascii.encode('z' * 32));
String _wire(List<int> bytes) => base64Url.encode(bytes).split('=').first;
Map<String, Object?> _secrets(String ref, List<int> bytes) => {
  ref: {'bytes': _wire(bytes)},
};

Map<String, Object?> _rule({
  String id = 'sample',
  String target = 'prom',
  int? timeout,
  String key = 'context',
}) => {
  'id': id,
  'when': {'field': 'summary', 'op': 'exists'},
  'actions': [
    {
      'type': 'query',
      'target': target,
      'expr': 'up',
      'key': key,
      'timeout_ms': ?timeout,
    },
  ],
};

Map<String, Object?> _document({
  Map<String, Object?>? targets,
  List<Object?> rules = const [],
}) => {
  'language': 'matcher',
  'version': 1,
  'rules': rules,
  'query_targets': ?targets,
};

Map<String, Object?> _target({String url = _url, String? ref}) => {
  'url': url,
  'bearer_ref': ?ref,
};

Map<String, Object?> _config(
  int revision,
  String? expected, {
  Map<String, Object?>? matcher,
  bool guarded = true,
  bool bare = false,
}) => {
  'format_version': 2,
  'revision': revision,
  if (guarded) 'expected_active_snapshot': expected,
  'sources': [
    if (bare)
      {
        'id': _source,
        'kind': 'icinga2',
        'enabled': true,
        'credentials': [
          {'ref': 'legacy-bearer', 'type': 'bearer'},
        ],
        'output_ids': <Object?>[],
      },
  ],
  'outputs': <Object?>[],
  'matcher': ?matcher,
};

Map<String, Object?> _queries({
  String? ref,
  bool enabled = true,
  String url = _url,
}) => _document(
  targets: {'prom': _target(url: url, ref: ref)},
  rules: [if (enabled) _rule()],
);

Matcher _code(String code) =>
    isA<BootstrapError>().having((e) => e.code, 'code', code);
final _fenced = isA<DatabaseQueryException>().having(
  (e) => e.code,
  'SQLSTATE',
  '55000',
);

Future<void> _versionTwoPublish(
  Session session, {
  Future<void> Function(Transaction)? hold,
}) => session.db.transaction((tx) async {
  await session.db.unsafeQuery(
    'SELECT pg_advisory_xact_lock($_publicationLock)',
    transaction: tx,
  );
  await session.db.unsafeSimpleExecute(
    "SET LOCAL correlia.publisher_version = '2'",
    transaction: tx,
  );
  await session.db.unsafeExecute(
    '''INSERT INTO ingest_config_snapshot ("snapshotId",revision,"publicJson")
        VALUES ('version-two', 71, '{"format_version":2,"sources":[],"outputs":[]}')''',
    transaction: tx,
  );
  await session.db.unsafeExecute(
    '''INSERT INTO secret_reuse_digest(kind,digest)
        VALUES ('bare', @digest)''',
    parameters: QueryParameters.named({
      'digest': legacySecretCommitment(_bearer),
    }),
    transaction: tx,
  );
  await hold?.call(tx);
});

void main() {
  final cluster = LockWitnessCluster();
  tearDownAll(cluster.close);
  withServerpod(
    'query target publication',
    (builder, _) {
      late Session session;
      late IngestConfigRepository repo;

      setUp(() async {
        session = builder.build();
        await initializeSchema(session);
        await session.db.unsafeSimpleExecute('''TRUNCATE ingest_config_snapshot,
        ingest_source, secret_record, secret_reuse_digest, secret_reuse_retired_credential,
        raw_inbox, events, observation_keys, alerts
        RESTART IDENTITY CASCADE;
        UPDATE secret_reuse_backfill SET complete=true WHERE singleton=1''');
        repo = IngestConfigRepository(session, secretStore: testSecretStore);
      });

      Future<IngestBootstrap> publish(
        Map<String, Object?> config, [
        Map<String, Object?> secrets = const {},
      ]) => repo.publishConfig(config, secrets, runMode: 'test');

      test('guarded_target_edit_restore_and_pin', () async {
        final registry = await publish(
          _config(
            1,
            null,
            matcher: _document(
              targets: {
                'prom': {
                  ..._target(),
                  'tenant_header': {'Thanos-Tenant': 'ops'},
                },
              },
            ),
          ),
        );
        final public = jsonDecode(registry.publicJson);
        expect(
          public,
          containsPair(
            'matcher',
            containsPair('query_targets', {
              'prom': {
                'url': _url,
                'tenant_header': {'thanos-tenant': 'ops'},
              },
            }),
          ),
        );
        await expectLater(
          publish(_config(2, null, matcher: _queries(), guarded: false)),
          throwsA(_code('required')),
        );
        final original = await publish(
          _config(2, registry.snapshotId, matcher: _queries()),
        );
        final replacement = _queries(
          url: 'https://thanos.example.com/api/v1/query',
        );
        await expectLater(
          publish(_config(3, null, matcher: replacement, guarded: false)),
          throwsA(
            isA<BootstrapError>()
                .having((error) => error.code, 'code', 'required')
                .having(
                  (error) => error.field,
                  'field',
                  'expected_active_snapshot',
                ),
          ),
        );
        expect(
          (await repo.activeSnapshot())?['snapshotId'],
          original.snapshotId,
        );
        await expectLater(
          publish(_config(3, registry.snapshotId, matcher: replacement)),
          throwsA(_code('snapshot_mismatch')),
        );
        final second = await publish(
          _config(3, original.snapshotId, matcher: replacement),
        );
        final restored = await publish(
          _config(4, second.snapshotId, matcher: _queries()),
        );
        expect(
          (await repo.activeSnapshot())?['snapshotId'],
          restored.snapshotId,
        );
        final pin = MatcherDocument.fromSnapshot(
          (await repo.snapshot(original.snapshotId))['matcher'],
          {},
        );
        expect(pin.queryTargets['prom']?.uri.toString(), _url);
        expect(restored.matcher.snapshotJson, original.matcher.snapshotJson);
        expect(
          (await session.db.unsafeQuery(
            'SELECT "snapshotId" FROM ingest_query_matcher_snapshot',
          )).map((row) => row[0]),
          unorderedEquals([
            original.snapshotId,
            second.snapshotId,
            restored.snapshotId,
          ]),
        );
      });

      test('invalid_query_configuration_leaves_active_unchanged', () async {
        final before = await publish(_config(1, null));
        for (final (rule, code) in [
          (_rule(target: 'undefined'), 'unknown_query_target'),
          (_rule(timeout: 2001), 'query_timeout_config'),
          (_rule(key: 'correlia.noise_class'), reservedKeyCode),
        ]) {
          await expectLater(
            publish(
              _config(
                2,
                before.snapshotId,
                matcher: _document(targets: {'prom': _target()}, rules: [rule]),
              ),
            ),
            throwsA(_code(code)),
          );
        }
        await expectLater(
          publish(
            _config(2, before.snapshotId, matcher: _queries(ref: 'absent')),
          ),
          throwsA(_code('missing_secret')),
        );
        await expectLater(
          publish(
            _config(2, before.snapshotId, matcher: _queries(ref: 'bad')),
            _secrets('bad', [13, 10]),
          ),
          throwsA(_code('query_bearer_format')),
        );
        await expectLater(
          publish(
            _config(2, before.snapshotId, matcher: _queries(ref: 'text')),
            {'text': _wire(_bearer)},
          ),
          throwsA(_code('credential_encoding')),
        );
        await expectLater(
          publish(
            _config(
              2,
              before.snapshotId,
              matcher: _document(
                targets: {
                  'prom': {
                    ..._target(),
                    'tenant_header': {'Authorization': 'invalid'},
                  },
                },
              ),
            ),
          ),
          throwsA(_code('query_tenant_header')),
        );
        expect((await repo.activeSnapshot())?['snapshotId'], before.snapshotId);
      });

      test(
        'published_matcher_shape_includes_derived_bearer_commitments',
        () async {
          Map<String, Object?> matcher(int count) => _document(
            targets: {
              for (var i = 0; i < count; i++) 't$i': _target(ref: 'shared'),
            },
            rules: [_rule(target: 't0')],
          );
          // The canonical rule and registry contribute 16 nodes before targets.
          // Each target contributes four nodes including its public commitment.
          final full = await publish(
            _config(1, null, matcher: matcher(252)),
            _secrets('shared', _bearer),
          );
          final pinned = await repo.snapshot(full.snapshotId);
          final reloaded = MatcherDocument.fromSnapshot(pinned['matcher'], {});
          expect(reloaded.queryTargets, hasLength(252));
          await expectLater(
            publish(_config(2, full.snapshotId, matcher: matcher(253))),
            throwsA(_code('shape_bound')),
          );
          expect((await repo.activeSnapshot())?['snapshotId'], full.snapshotId);
        },
      );

      test('published_destination_fits_after_percent_encoding', () async {
        String url(int length) =>
            'https://prom.example.com/${'é' * length}/api/v1/query';
        final fit = await publish(
          _config(1, null, matcher: _queries(url: url(300))),
        );
        final pinned = await repo.snapshot(fit.snapshotId);
        final reloaded = MatcherDocument.fromSnapshot(pinned['matcher'], {});
        expect(
          reloaded.queryTargets['prom']!.uri.pathSegments.first,
          'é' * 300,
        );
        await expectLater(
          publish(_config(2, fit.snapshotId, matcher: _queries(url: url(400)))),
          throwsA(_code('query_target_url')),
        );
        expect((await repo.activeSnapshot())?['snapshotId'], fit.snapshotId);
      });

      test('unsafe_query_destinations_are_refused', () async {
        final before = await publish(_config(1, null));
        for (final url in [
          'https://user@prom.example.com/api/v1/query',
          'https://@prom.example.com/api/v1/query',
          'https://prom.example.com/api/v1/query?tenant=2',
          'https://prom.example.com/api/v1/query#fragment',
          'https://prom.example.com/api/v1/query_range',
          'https://prom.example.com/team/../api/v1/query',
          'https://prom.example.com/team/%2E./api/v1/query',
          'https://prom.example.com/%zz/api/v1/query',
          'https://prom.example.com/%FF/api/v1/query',
          'https://prom.example.com/api%2fv1/query',
          'http://prom.example.com/api/v1/query',
        ]) {
          await expectLater(
            publish(_config(2, before.snapshotId, matcher: _queries(url: url))),
            throwsA(_code('query_target_url')),
          );
        }
        await expectLater(
          publish(
            _config(
              2,
              before.snapshotId,
              matcher: _queries(
                url: 'http://127.0.0.1/api/v1/query',
                ref: 'bearer',
              ),
            ),
            _secrets('bearer', _bearer),
          ),
          throwsA(_code('query_bearer_https')),
        );
        expect((await repo.activeSnapshot())?['snapshotId'], before.snapshotId);
      });

      test('a_draft_can_only_use_targets_from_the_active_registry', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        var requests = 0;
        server.listen((request) async {
          requests++;
          await request.drain<void>();
          request.response.write(
            '{"status":"success","data":{"resultType":"scalar","result":[0,"1"]}}',
          );
          await request.response.close();
        });
        await publish(
          _config(
            1,
            null,
            matcher: _queries(
              enabled: false,
              url: 'http://127.0.0.1:${server.port}/api/v1/query',
            ),
          ),
        );
        final client = MatcherQueryClient(arm: (_, _) => () {});
        addTearDown(client.close);
        final simulator = RuleSimulator(
          queryClient: client,
          elapsed: () => Duration.zero,
        );
        for (final (draft, code) in [
          (
            _document(
              targets: {
                'prom': _target(
                  url: 'https://override.example.com/api/v1/query',
                ),
              },
              rules: [_rule()],
            ),
            'draft_target_registry',
          ),
          (
            _document(
              rules: [
                _rule(),
                _rule(id: 'unknown', target: 'unknown'),
              ],
            ),
            'unknown_query_target',
          ),
        ]) {
          final result = await simulator.simulate(
            session,
            eventJson: jsonEncode(eventFixture()),
            draftMatcher: jsonEncode(draft),
          );
          expect(result.error?.code, code);
          expect(
            requests,
            0,
            reason: 'Invalid drafts must not issue any request',
          );
        }

        final active = await simulator.simulate(
          session,
          eventJson: jsonEncode(eventFixture()),
        );
        expect(active.error, isNull);
        expect(active.trace, isEmpty);
        expect(
          active.finalLabels.where((label) => label.key == 'context'),
          isEmpty,
        );
        expect(requests, 0);

        final drafted = await simulator.simulate(
          session,
          eventJson: jsonEncode(eventFixture()),
          draftMatcher: jsonEncode(_document(rules: [_rule()])),
        );
        expect(drafted.error, isNull);
        expect(
          drafted.finalLabels
              .singleWhere((label) => label.key == 'context')
              .value,
          '1',
        );
        expect(requests, 1);
      });

      test('restart_and_rotation_preserve_pinned_bearer', () async {
        const tls = '../correlia_icinga2_notify/test/fixtures';
        final server = await HttpServer.bindSecure(
          InternetAddress.loopbackIPv4,
          0,
          SecurityContext()
            ..useCertificateChain('$tls/server_one.pem')
            ..usePrivateKey('$tls/server_one.key'),
        );
        addTearDown(() => server.close(force: true));
        final received = <String?>[];
        server.listen((request) async {
          await request.drain<void>();
          final bearer = request.headers.value(HttpHeaders.authorizationHeader);
          received.add(bearer);
          final value = bearer == 'Bearer ${ascii.decode(_bearer)}' ? '1' : '2';
          request.response.write(
            jsonEncode({
              'status': 'success',
              'data': {
                'resultType': 'scalar',
                'result': [0, value],
              },
            }),
          );
          await request.response.close();
        });
        Map<String, Object?> config(
          int revision,
          String? expected,
          String ref,
        ) =>
            _config(
                revision,
                expected,
                matcher: _queries(
                  ref: ref,
                  url: 'https://127.0.0.1:${server.port}/api/v1/query',
                ),
              )
              ..['sources'] = [
                {
                  'id': fixture.sourceId,
                  'kind': 'alertmanager',
                  'enabled': true,
                  'credentials': [
                    {'ref': 'ingress', 'type': 'bearer'},
                  ],
                  'output_ids': <Object?>[],
                },
              ];
        final firstConfig = config(1, null, 'first');
        final first = await publish(firstConfig, {
          ..._secrets('first', _bearer),
          'ingress': fixture.token(11),
        });
        final pinOnly = PipelineRepository(
          session,
          elapsedForTest: () => Duration.zero,
        );
        final oldAt = support.now;
        final newAt = oldAt.add(const Duration(seconds: 1));
        Future<void> pin(String name, DateTime at) async {
          await support.seed(session, [
            payload.alert(
              startsAt: at.toIso8601String(),
              labels: {'alertname': name},
            ),
          ], observed: at);
          expect(await pinOnly.pinOne(), isTrue);
        }

        await pin('old', oldAt);
        expect((await publish(firstConfig)).snapshotId, first.snapshotId);
        await expectLater(
          publish(
            config(2, first.snapshotId, 'first'),
            _secrets('first', _rotated),
          ),
          throwsA(_code('reference_rebound')),
        );
        final nextConfig = config(2, first.snapshotId, 'second');
        final second = await publish(nextConfig, _secrets('second', _rotated));
        await pin('new', newAt);

        final root = await Directory.systemTemp.createTemp(
          'correlia-query-bearers-',
        );
        addTearDown(() => root.delete(recursive: true));
        final key = await File(
          '${root.path}/key',
        ).writeAsString(_wire(Uint8List(32)));
        expect(
          (await Process.run('/usr/bin/chmod', ['600', key.path])).exitCode,
          0,
        );
        final configFile = await File(
          '${root.path}/ingest.json',
        ).writeAsString(jsonEncode(nextConfig));
        final startup = IngestStartup(
          pod: session.serverpod,
          role: ProcessRole.worker,
          runMode: 'test',
          environment: {
            'CORRELIA_INGEST_CONFIG': configFile.path,
            'CORRELIA_SECRET_KEY_FILE': key.path,
          },
          querySecurityContextForTest: SecurityContext(withTrustedRoots: false)
            ..setTrustedCertificates('$tls/ca_one.pem'),
          queryElapsedForTest: () => Duration.zero,
        );
        addTearDown(startup.stop);
        await startup.start();
        expect(startup.bootstrap?.snapshotId, second.snapshotId);
        final worker = PipelineRepository(
          session,
          clock: () => newAt,
          elapsedForTest: () => Duration.zero,
          evaluationElapsedForTest: () => Duration.zero,
          queryClient: IngestStartup.queryClientFor(session.serverpod),
        );
        expect(await worker.processOne(), isTrue);
        expect(await worker.processOne(), isTrue);
        expect(received, [
          'Bearer ${ascii.decode(_bearer)}',
          'Bearer ${ascii.decode(_rotated)}',
        ]);
        final retained = await session.db.unsafeQuery(
          'SELECT config_snapshot_id,payload FROM events ORDER BY observed_at',
        );
        expect(retained.map((row) => row[0]), [
          first.snapshotId,
          second.snapshotId,
        ]);
        for (final (index, published, bytes) in [
          (0, first, _bearer),
          (1, second, _rotated),
        ]) {
          expect(
            CloudEvent.decode(
              retained[index][1]! as Uint8List,
            ).event.labels['context'],
            '${index + 1}',
          );
          expect(published.publicJson, isNot(contains(ascii.decode(bytes))));
          expect(published.publicJson, isNot(contains(_wire(bytes))));
        }

        await startup.stop();
        final api = IngestStartup(
          pod: session.serverpod,
          role: ProcessRole.api,
          runMode: 'test',
          environment: {
            'CORRELIA_SECRET_KEY_FILE': key.path,
          },
          querySecurityContextForTest: SecurityContext(withTrustedRoots: false)
            ..setTrustedCertificates('$tls/ca_one.pem'),
          queryElapsedForTest: () => Duration.zero,
        );
        addTearDown(api.stop);
        await api.start();
        expect(api.bootstrap, isNull);
        final simulation = await IngestStartup.simulatorFor(
          session.serverpod,
        ).simulate(session, eventJson: jsonEncode(eventFixture()));
        expect(simulation.error, isNull);
        expect(simulation.trace.single.failureCode, isNull);
        expect(
          simulation.finalLabels
              .singleWhere((label) => label.key == 'context')
              .value,
          '2',
        );
        expect(received, [
          'Bearer ${ascii.decode(_bearer)}',
          'Bearer ${ascii.decode(_rotated)}',
          'Bearer ${ascii.decode(_rotated)}',
        ]);
      });

      test('distinct_bearer_publishes_a_keyed_reuse_digest', () async {
        await publish(
          _config(1, null, matcher: _queries(ref: 'first')),
          _secrets('first', _bearer),
        );
        final digests = await session.db.unsafeQuery(
          'SELECT kind,digest FROM secret_reuse_digest',
        );
        expect(digests.single.toList(), [
          'password',
          testSecretStore.commitments.passwordReuse(_bearer),
        ]);
        final secret = (await session.db.unsafeQuery(
          'SELECT commitment FROM secret_record',
        )).single[0];
        expect(secret, testSecretStore.commitments.plugin('first', _bearer));
      });

      test('historical_bare_digest_blocks_query_bearer', () async {
        final added = await publish(_config(1, null, bare: true), {
          'legacy-bearer': _wire(_bearer),
        });
        final removed = await publish(_config(2, added.snapshotId));
        await expectLater(
          publish(
            _config(3, removed.snapshotId, matcher: _queries(ref: 'first')),
            _secrets('first', _bearer),
          ),
          throwsA(_code('password_reuse')),
        );
        expect(
          (await repo.activeSnapshot())?['snapshotId'],
          removed.snapshotId,
        );
      });

      test('removed_query_bearer_blocks_new_bare_digest', () async {
        final added = await publish(
          _config(1, null, matcher: _queries(ref: 'first')),
          _secrets('first', _bearer),
        );
        final removed = await publish(_config(2, added.snapshotId));
        await expectLater(
          publish(_config(3, removed.snapshotId, bare: true), {
            'legacy-bearer': _wire(_bearer),
          }),
          throwsA(_code('password_reuse')),
        );
        expect(
          (await repo.activeSnapshot())?['snapshotId'],
          removed.snapshotId,
        );
      });

      test('same_publish_conflict_and_pending_inventory', () async {
        final query = _queries(ref: 'first');
        final bytes = _secrets('first', _bearer);
        await expectLater(
          publish(_config(1, null, matcher: query, bare: true), {
            ...bytes,
            'legacy-bearer': _wire(_bearer),
          }),
          throwsA(_code('password_reuse')),
        );
        await session.db.unsafeExecute(
          'UPDATE secret_reuse_backfill SET complete=false WHERE singleton=1',
        );
        await expectLater(
          publish(_config(1, null, matcher: query), bytes),
          throwsA(_code('reuse_inventory_pending')),
        );
        expect(await repo.activeSnapshot(), isNull);
      });

      test('version_three_waits_for_version_two_inventory', () async {
        final step = schemaSteps.singleWhere((step) => step.version == 19);
        await session.db.unsafeSimpleExecute(
          '''DELETE FROM correlia_schema_versions WHERE version IN (19, 20);
        DROP TABLE ingest_query_matcher_snapshot;
        ALTER TABLE raw_inbox DROP COLUMN lease_token, DROP COLUMN lease_until;''',
        );
        await session.db.unsafeSimpleExecute(
          schemaSteps.singleWhere((step) => step.version == 10).sql,
        );
        final witness = await PostgresLockWitness.start(session);
        addTearDown(witness.close);
        final release = ContentionGate();
        final ready = Completer<LockActor>();
        final incoming = Completer<LockActor>();
        final author = builder.build();
        final old = release.run(
          () => _versionTwoPublish(
            author,
            hold: (tx) async {
              ready.complete(await pooledLockActor(author, tx));
              await release.future;
            },
          ),
        );
        final blocker = await Future.any([
          ready.future,
          old.then<LockActor>(
            (_) => throw StateError('Publisher did not wait'),
          ),
        ]);
        final installer = builder.build();
        final cutoff = release.run(
          () => applySchemaSteps(
            installer,
            [step],
            stepTimeoutInSecondsForTest: const Duration(minutes: 5).inSeconds,
            beforeStepForTest: (tx, _) async => incoming.complete(
              await pooledLockActor(
                installer,
                tx,
                waiter: SqlTimeouts.schemaStep,
              ),
            ),
          ),
        );
        try {
          final waiter = await Future.any([
            incoming.future,
            cutoff.then<LockActor>(
              (_) => throw StateError('Schema step did not wait'),
            ),
          ]);
          await witness.blockedBy(
            waiter,
            blocker,
            cutoff,
            statement: 'pg_advisory_xact_lock($_publicationLock)',
            advisory: true,
          );
        } finally {
          await release.join();
        }
        await old;
        await cutoff;
        await expectLater(
          publish(
            _config(72, null, matcher: _queries(ref: 'first')),
            _secrets('first', _bearer),
          ),
          throwsA(_code('password_reuse')),
        );
      });

      test('publisher_two_is_fenced_after_query_bearer', () async {
        await publish(
          _config(1, null, matcher: _queries(ref: 'first')),
          _secrets('first', _bearer),
        );
        await expectLater(_versionTwoPublish(session), throwsA(_fenced));
        expect((await repo.activeSnapshot())?['revision'], 1);
        expect(
          await session.db.unsafeQuery(
            "SELECT 1 FROM secret_reuse_digest WHERE kind='bare'",
          ),
          isEmpty,
        );
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    ephemeralDatabase: false,
    configOverride: cluster.override,
    testGroupTagsOverride: ['db'],
  );
}
