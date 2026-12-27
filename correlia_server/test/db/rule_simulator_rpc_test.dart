@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:correlia_client/correlia_client.dart' as rpc;
import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/feed/feed_runtime.dart';
import 'package:correlia_server/src/generated/protocol.dart' show PersonRole;
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/ingest/ingest_startup.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:correlia_server/src/simulator/rule_simulator.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/icinga2_pipeline.dart' show clearPipelineTables;
import '../support/counting_session.dart';
import '../support/ingest_schema.dart';
import '../support/secret_fixture.dart';
import '../support/sign_in_fixture.dart';
import '../support/storage_budget.dart';
import '../support/team_fixture.dart';
import '../unit/correlation/fixture.dart';
import '../unit/event/fixture.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;
import 'ingest_config_test.dart' as fixture;
import 'pipeline_test.dart' as support;

const _outA = fixture.outputId;
const _outB = '33333333-3333-4333-8333-333333333333';

Map<String, Object?> _matcher(List<Map<String, Object?>> rules) => {
  'language': 'matcher',
  'version': 1,
  'rules': rules,
};

Map<String, Object?> _rule(
  String id,
  List<Map<String, Object?>> actions,
) => {
  'id': id,
  'when': {'field': 'summary', 'op': 'exists'},
  'actions': actions,
};

Future<void> _publish(
  Session session,
  Object matcher, {
  Object? correlation,
}) async {
  final repository = IngestConfigRepository(
    session,
    secretStore: testSecretStore,
  );
  final active = await repository.activeSnapshot();
  await repository.publishConfig(
    {
      'format_version': 2,
      'revision': ((active?['revision'] as int?) ?? 0) + 1,
      'expected_active_snapshot': active?['snapshotId'],
      'sources': [
        {
          'id': fixture.sourceId,
          'kind': 'alertmanager',
          'enabled': true,
          'credentials': [
            {'type': 'bearer', 'ref': 'token'},
          ],
          'output_ids': [_outA],
        },
      ],
      'outputs': [
        for (final id in [_outA, _outB])
          {
            'id': id,
            'kind': 'webhook',
            'url': 'http://127.0.0.1:9099/events',
            'signing_key_ref': 'key',
          },
      ],
      'matcher': matcher,
      'correlation': ?correlation,
    },
    {'token': fixture.token(1), 'key': fixture.token(2)},
    runMode: 'test',
    clock: () => support.now,
  );
}

/// Every table a simulation must leave alone, as comparable text.
Future<Map<String, List<String>>> _state(Session session) async {
  const tables = {
    'events': 'events',
    'outbox': 'outbox',
    'raw_inbox': 'raw_inbox',
    'snapshots': 'ingest_config_snapshot',
    'active': 'ingest_active_config',
    'keys': 'observation_keys',
    'alerts': 'alerts',
    'activity': 'activity',
    'failures': 'matcher_failure',
  };
  return {
    for (final MapEntry(:key, :value) in tables.entries)
      key: [
        for (final row in await session.db.unsafeQuery(
          'SELECT to_jsonb(t)::text FROM $value t ORDER BY 1',
        ))
          row[0]! as String,
      ],
  };
}

Future<int> _sessionLogs(Session session, String endpoint) async =>
    (await session.db.unsafeQuery(
          'SELECT count(*) FROM serverpod_session_log WHERE endpoint=@e',
          parameters: QueryParameters.named({'e': endpoint}),
        )).single[0]!
        as int;

void main() {
  withServerpod(
    'Rule simulator RPC',
    (builder, _) {
      late Session session;
      late rpc.Client client;
      late String token;

      setUp(() async {
        session = builder.build();
        await initializeIngestSchema(session);
        await clearPipelineTables(session);
        await _publish(
          session,
          _matcher([
            _rule('active', [
              {'type': 'set_label', 'key': 'active', 'value': '1'},
            ]),
          ]),
        );
        final caller = await signedInCaller(
          session,
          PersonRole.incidentOperator,
        );
        client = caller.client;
        token = caller.token;
      });

      test('existing RPC callers see no correlation fields', () async {
        await _publish(
          session,
          _matcher([]),
          correlation: correlationSection([
            correlationRule('enabled', {'kind': 'same_host'}),
          ]),
        );
        final result = await client.ruleSimulator.simulate(
          eventJson: jsonEncode(eventFixture()),
        );
        expect(result.error, isNull);
        expect(result.notes, contains('No rules are active.'));
        expect(result.toJson(), isNot(contains('correlation')));
      });

      test('empty active and draft sections report their source', () async {
        await _publish(session, _matcher([]));
        final pasted = jsonEncode(eventFixture());
        final active = await client.ruleSimulator.simulate(
          eventJson: pasted,
          includeCorrelation: true,
        );
        expect(active.error, isNull);
        expect(active.correlation!.source, 'active');
        expect(active.correlation!.rules, isEmpty);
        expect(active.notes, contains('No matcher rules are active.'));

        await _publish(
          session,
          _matcher([]),
          correlation: correlationSection([
            correlationRule('published', {
              'kind': 'fields',
              'fields': ['labels.site'],
            }),
          ]),
        );
        final draft = await client.ruleSimulator.simulate(
          eventJson: pasted,
          draftCorrelation: jsonEncode(correlationSection([])),
        );
        expect(draft.error, isNull);
        expect(draft.correlation!.source, 'draft');
        expect(draft.correlation!.rules, isEmpty);
      });

      test(
        'active preview groups current enrichment and preserves stored evidence',
        () async {
          await support.seed(session, [
            payload.alert(
              startsAt: support.now.toIso8601String(),
              labels: {'alertname': 'Example'},
            ),
          ]);
          final worker = PipelineRepository(
            session,
            clock: () => support.now,
            elapsedForTest: () => Duration.zero,
          );
          expect(await worker.pinOne(), isTrue);
          expect(await worker.processOne(), isTrue);
          final old = (await IngestConfigRepository(
            session,
          ).activeSnapshot())?['snapshotId'];
          await _publish(
            session,
            _matcher([
              _rule('updated', [
                {'type': 'set_label', 'key': 'site', 'value': 'new'},
              ]),
            ]),
            correlation: correlationSection([
              correlationRule('site', {
                'kind': 'same_labels',
                'keys': ['site'],
              }),
            ]),
          );
          final event = (await session.db.unsafeQuery(
            'SELECT event_id::text, observed_at FROM events',
          )).single;
          final result = await client.ruleSimulator.simulate(
            eventId: event[0]! as String,
            observedAt: (event[1]! as DateTime).toUtc().toIso8601String(),
            includeCorrelation: true,
          );
          expect(result.error, isNull);
          expect(result.storedSnapshotId, old);
          expect(result.snapshotId, isNot(old));
          expect(labelMap(result.storedLabels!), containsPair('active', '1'));
          expect(labelMap(result.storedLabels!), isNot(contains('site')));
          expect(result.correlation!.source, 'active');
          expect(result.correlation!.rules.single.parts.single.value, 'new');
        },
      );

      test('refused_outside_the_local_console_policy', () async {
        FeedRuntime.role = ProcessRole.worker;
        // No input at all: the policy is checked before the input is, so the
        // refusal is the access error and not an invalid-input result.
        await expectLater(
          client.ruleSimulator.simulate(),
          throwsA(isA<rpc.ConsoleAccessDeniedException>()),
        );
        await expectLater(
          client.ruleSimulator.simulate(eventJson: jsonEncode(eventFixture())),
          throwsA(isA<rpc.ConsoleAccessDeniedException>()),
        );
        FeedRuntime.role = ProcessRole.api;
        final allowed = await client.ruleSimulator.simulate(
          eventJson: jsonEncode(eventFixture()),
        );
        expect(allowed.error, isNull);
        expect(allowed.trace.single.ruleId, 'active');
      });

      test('an_unpaired_surrogate_in_the_rpc_input_is_refused', () async {
        // The Dart client cannot send a lone surrogate, but any HTTP client
        // can: the escape below decodes to one in the `eventJson` argument.
        final fixture = eventFixture();
        (fixture['data']! as Map<String, Object?>)['summary'] = 'beforeMARK';
        final body = jsonEncode({
          'eventJson': jsonEncode(fixture),
        }).replaceFirst('MARK', r'\ud800');
        expect(body, contains(r'\ud800'));
        final http = HttpClient();
        addTearDown(http.close);
        final request = await http.postUrl(
          Uri.parse(
            'http://127.0.0.1:${session.serverpod.server.port}/ruleSimulator/simulate',
          ),
        );
        request.headers.contentType = ContentType.json;
        request.headers.set('Authorization', 'Bearer $token');
        request.write(body);
        final response = await request.close();
        expect(response.statusCode, 200);
        final result =
            jsonDecode(await utf8.decodeStream(response))
                as Map<String, Object?>;
        expect(result['error'], {
          ...?result['error'] as Map<String, Object?>?,
          'code': 'invalid_unicode',
          'field': 'eventJson',
        });
        expect(result['trace'], isEmpty);
      });

      test('the_endpoint_writes_no_session_log', () async {
        // Control: this configuration persists a session log for a call to an
        // endpoint that logs, so an absent row for the simulator means
        // something.
        const logging = 'alertConsole';
        // The test run mode logs only slow or failed sessions by default.
        final settings = session.serverpod.runtimeSettings;
        await session.serverpod.updateRuntimeSettings(
          settings.copyWith(
            logSettings: settings.logSettings.copyWith(logAllSessions: true),
          ),
        );
        expect(await _sessionLogs(session, logging), 0);
        await client.alertConsole.snapshot();
        await _waitForLogs(session, logging, 1);

        final result = await client.ruleSimulator.simulate(
          eventJson: jsonEncode(eventFixture()),
        );
        expect(result.error, isNull);
        expect(result.trace, isNotEmpty);

        // A later call to the logging endpoint is persisted after the
        // simulator's session closed, so a missing simulator row is not just a
        // log that has not been flushed yet.
        await client.alertConsole.snapshot();
        await _waitForLogs(session, logging, 2);
        expect(await _sessionLogs(session, 'ruleSimulator'), 0);
      });

      test('a_label_key_that_names_a_model_reaches_the_client', () async {
        // `__className__` is a valid label key, and its value names a model
        // the client knows: the labels must still decode as labels.
        await support.seed(session, [
          payload.alert(
            startsAt: '2026-11-10T12:00:00Z',
            labels: {'alertname': 'Example', '__className__': 'RuleTrace'},
          ),
        ]);
        final worker = PipelineRepository(
          session,
          clock: () => support.now,
          elapsedForTest: () => Duration.zero,
        );
        expect(await worker.pinOne(), isTrue);
        expect(await worker.processOne(), isTrue);
        final event = (await session.db.unsafeQuery(
          'SELECT event_id::text, observed_at FROM events',
        )).single;
        final result = await client.ruleSimulator.simulate(
          eventId: event[0]! as String,
          observedAt: (event[1]! as DateTime).toUtc().toIso8601String(),
          draftMatcher: jsonEncode(
            _matcher([
              _rule('draft', [
                {
                  'type': 'set_label',
                  'key': '__className__',
                  'value': 'SimulationError',
                },
              ]),
            ]),
          ),
        );
        expect(result.error, isNull);
        expect(
          labelMap(result.storedLabels!),
          containsPair('__className__', 'RuleTrace'),
        );
        expect(
          labelMap(result.finalLabels),
          containsPair('__className__', 'SimulationError'),
        );
        expect(
          labelMap(result.finalLabelOrigins),
          containsPair('__className__', 'matcher'),
        );
        expect(
          labelMap(result.storedLabelOrigins!),
          isA<Map<String, String>>(),
        );
      });

      test('stored draft preview writes no durable state', () async {
        await support.seed(session, [
          payload.alert(
            startsAt: '2026-11-10T12:00:00Z',
            labels: {'alertname': 'Example'},
          ),
        ]);
        final worker = PipelineRepository(
          session,
          clock: () => support.now,
          elapsedForTest: () => Duration.zero,
        );
        expect(await worker.pinOne(), isTrue);
        expect(await worker.processOne(), isTrue);
        final event = (await session.db.unsafeQuery(
          'SELECT event_id::text, observed_at FROM events',
        )).single;
        final before = await _state(session);
        final beforeLogs = await _sessionLogs(session, 'ruleSimulator');
        expect(before['events'], hasLength(1));
        expect(before['outbox'], isNotEmpty);

        final result = await client.ruleSimulator.simulate(
          eventId: event[0]! as String,
          observedAt: (event[1]! as DateTime).toUtc().toIso8601String(),
          draftMatcher: jsonEncode(
            _matcher([
              _rule('draft', [
                {'type': 'set_label', 'key': 'draft', 'value': 'yes'},
                {'type': 'route', 'output_id': _outB},
              ]),
            ]),
          ),
          draftCorrelation: jsonEncode(
            correlationSection([
              correlationRule('draft-label', {
                'kind': 'same_labels',
                'keys': ['draft'],
              }),
            ]),
          ),
        );
        expect(result.error, isNull);
        expect(result.ruleSource, 'draft');
        expect(labelMap(result.finalLabels), containsPair('draft', 'yes'));
        expect(result.addedRoutes, [_outB]);
        expect(result.correlation!.source, 'draft');
        expect(result.correlation!.rules.single.parts.single.value, 'yes');
        expect(await _state(session), before);
        expect(await _sessionLogs(session, 'ruleSimulator'), beforeLogs);
      });

      test('TR30 No diagnostic oracle', () async {
        await session.db.unsafeSimpleExecute('TRUNCATE team CASCADE');
        await support.seed(session, [
          payload.alert(
            startsAt: support.now.toIso8601String(),
            labels: {'alertname': 'Hidden', 'team': 'red'},
          ),
        ]);
        final worker = PipelineRepository(
          session,
          clock: () => support.now,
          elapsedForTest: () => Duration.zero,
        );
        expect(await worker.pinOne(), isTrue);
        expect(await worker.processOne(), isTrue);

        var queries = 0;
        final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => target.close(force: true));
        target.listen((request) async {
          queries++;
          await request.drain<void>();
          request.response.write(
            '{"status":"success","data":{"resultType":"scalar","result":[0,"2.0"]}}',
          );
          await request.response.close();
        });
        final rules = _matcher([
          _rule('query', [
            {'type': 'query', 'target': 'prom', 'expr': 'up', 'key': 'sample'},
          ]),
        ]);
        await _publish(session, {
          ...rules,
          'query_targets': {
            'prom': {'url': 'http://127.0.0.1:${target.port}/api/v1/query'},
          },
        });
        final startup = IngestStartup(
          pod: session.serverpod,
          role: ProcessRole.api,
          runMode: 'test',
          environment: const {},
          queryElapsedForTest: () => Duration.zero,
        );
        addTearDown(startup.stop);
        await startup.start();

        final event = (await session.db.unsafeQuery(
          'SELECT event_id::text,observed_at FROM events',
        )).single;
        final id = event[0]! as String;
        final observed = (event[1]! as DateTime).toUtc().toIso8601String();
        final correlation = jsonEncode(correlationSection([]));
        Future<List<rpc.RuleSimulationResult>> answers(String id) => [
          client.ruleSimulator.simulate(eventId: id, observedAt: observed),
          client.ruleSimulator.simulate(
            eventId: id,
            observedAt: observed,
            disposition: 'ready',
            includeCorrelation: true,
          ),
          client.ruleSimulator.simulate(
            eventId: id,
            observedAt: observed,
            draftMatcher: jsonEncode(rules),
            draftCorrelation: correlation,
          ),
          client.ruleSimulator.simulate(
            eventId: id,
            observedAt: observed,
            draftMatcher: '{}',
          ),
        ].wait;
        final reader = teamReader(
          await addReader(session, role: PersonRole.incidentOperator),
        );
        Future<int> evidenceReads() async {
          final counted = CountingSession(
            session,
            include: (sql) =>
                sql.contains('raw_inbox') ||
                sql.contains('ingest_config_snapshot') ||
                sql.contains('ingest_active_config'),
          );
          try {
            await RuleSimulator().simulate(
              counted,
              reader: reader,
              eventId: id,
              observedAt: observed,
            );
          } finally {
            await counted.close();
          }
          return counted.statements;
        }

        Future<void> check(String? code, {required bool query}) async {
          await session.db.unsafeExecute('UPDATE alerts SET team_id=NULL');
          queries = 0;
          final visible = await answers(id);
          for (final result in visible.take(3)) {
            expect(result.error?.code, code);
          }
          expect(visible.last.error?.code, isNot('event_not_found'));
          expect(queries, query ? 3 : 0);
          expect(await evidenceReads(), greaterThan(0));

          await session.db.unsafeExecute("UPDATE alerts SET team_id='red'");
          queries = 0;
          final hidden = await answers(id);
          final absent = await answers(const Uuid().v4());
          expect(
            [for (final result in hidden) result.toJson()],
            [for (final result in absent) result.toJson()],
          );
          for (final result in hidden) {
            expect(
              (result.error?.code, result.error?.field),
              ('event_not_found', 'eventId'),
            );
          }
          expect(queries, 0);
          expect(await evidenceReads(), 0);
        }

        await session.db.unsafeExecute("INSERT INTO team VALUES ('red','Red')");
        await check(null, query: true);
        await session.db.seedStorageExecute(
          'UPDATE raw_inbox SET body=@body',
          parameters: QueryParameters.named({
            'body': Uint8List.fromList(
              utf8.encode(
                jsonEncode(
                  payload.groupOf([
                    payload.alert(
                      startsAt: support.now.toIso8601String(),
                      labels: {'alertname': 'Other'},
                    ),
                  ]),
                ),
              ),
            ),
          }),
        );
        await check('ambiguous_member', query: false);
        await session.db.unsafeExecute(
          "UPDATE events SET config_snapshot_id='gone'",
        );
        await check('raw_unavailable', query: false);
        await session.db.seedStorageExecute('DELETE FROM raw_inbox');
        await check('raw_unavailable', query: false);
      });

      test('TR31 Internal notices', () async {
        await session.db.unsafeSimpleExecute('TRUNCATE team CASCADE');
        await support.seed(session, [
          payload.alert(
            startsAt: support.now.toIso8601String(),
            labels: {'alertname': 'Notice'},
          ),
        ]);
        final worker = PipelineRepository(
          session,
          clock: () => support.now,
          elapsedForTest: () => Duration.zero,
        );
        expect(await worker.pinOne(), isTrue);
        expect(await worker.processOne(), isTrue);
        final admin = await signedInCaller(session, PersonRole.admin);
        final event = (await session.db.unsafeQuery(
          'SELECT event_id::text,observed_at FROM events',
        )).single;
        Future<rpc.RuleSimulationResult> ask(rpc.Client by, String id) =>
            by.ruleSimulator.simulate(
              eventId: id,
              observedAt: (event[1]! as DateTime).toUtc().toIso8601String(),
            );
        final id = event[0]! as String;
        expect((await ask(client, id)).error, isNull);
        await session.db.unsafeExecute(
          'UPDATE events '
          'SET raw_observed_at=NULL,raw_id=NULL,system_activity_id=1',
        );
        final refused = await ask(client, id);
        expect(refused.error?.code, 'event_not_found');
        expect(
          refused.toJson(),
          (await ask(client, const Uuid().v4())).toJson(),
        );
        final allowed = await ask(admin.client, id);
        expect(allowed.error?.code, 'raw_unavailable');
        expect(allowed.trace, isEmpty);
      });

      test('published_query_and_draft_agree_without_simulation_writes', () async {
        final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => target.close(force: true));
        final observed = support.now.subtract(const Duration(minutes: 1));
        final sourceTime = observed.subtract(const Duration(minutes: 2));
        final expectedTime = EventTimestamp.parse(
          observed.toIso8601String(),
        ).toRfc3339();
        final requested = <(String, String?)>[];
        target.listen((request) async {
          final form = Uri.splitQueryString(
            await utf8.decoder.bind(request).join(),
          );
          final expr = form['query']!;
          requested.add((expr, form['time']));
          request.response.write(
            expr == 'up'
                ? '{"status":"success","data":{"resultType":"scalar","result":[0,"2.0"]}}'
                : '{"status":"error"}',
          );
          await request.response.close();
        });
        final rules = [
          _rule('query', [
            {'type': 'query', 'target': 'prom', 'expr': 'up', 'key': 'sample'},
          ]),
          _rule('bad', [
            {
              'type': 'query',
              'target': 'prom',
              'expr': 'bad',
              'key': 'missing',
            },
          ]),
        ];
        await _publish(session, {
          ..._matcher(rules),
          'query_targets': {
            'prom': {'url': 'http://127.0.0.1:${target.port}/api/v1/query'},
          },
        });
        final startup = IngestStartup(
          pod: session.serverpod,
          role: ProcessRole.api,
          runMode: 'test',
          environment: const {},
          queryElapsedForTest: () => Duration.zero,
        );
        addTearDown(startup.stop);
        await startup.start();
        await support.seed(session, [
          payload.alert(
            startsAt: sourceTime.toIso8601String(),
            labels: {'alertname': 'query'},
          ),
        ], observed: observed);
        final worker = PipelineRepository(
          session,
          clock: () => support.now,
          elapsedForTest: () => Duration.zero,
          evaluationElapsedForTest: () => Duration.zero,
          queryClient: IngestStartup.queryClientFor(session.serverpod),
        );
        expect(await worker.pinOne(), isTrue);
        expect(await worker.processOne(), isTrue);
        final expected = [('up', expectedTime), ('bad', expectedTime)];
        expect(requested, expected, reason: 'Worker query time');
        requested.clear();
        final stored =
            (await session.db.unsafeQuery(
                  'SELECT payload FROM events',
                )).single[0]!
                as Uint8List;
        final processed = CloudEvent.decode(stored).event;
        expect(processed.labels['sample'], '2.0');
        final before = await _state(session);
        expect(before['failures'], isNotEmpty);

        final pod = session.serverpod;
        final settings = pod.runtimeSettings;
        addTearDown(() => pod.updateRuntimeSettings(settings));
        await pod.updateRuntimeSettings(
          settings.copyWith(
            logSettings: settings.logSettings.copyWith(logAllSessions: true),
          ),
        );
        const logging = 'alertConsole';
        final control = await _sessionLogs(session, logging);
        final simulationLogs = await _sessionLogs(session, 'ruleSimulator');
        await client.alertConsole.snapshot();
        await _waitForLogs(session, logging, control + 1);

        final active = await client.ruleSimulator.simulate(
          eventId: processed.eventId,
          observedAt: processed.observedAt.toRfc3339(),
        );
        final draft = await client.ruleSimulator.simulate(
          eventId: processed.eventId,
          observedAt: processed.observedAt.toRfc3339(),
          draftMatcher: jsonEncode(_matcher(rules)),
        );
        expect(active.ruleSource, 'active');
        expect(draft.ruleSource, 'draft');
        expect(draft.snapshotId, active.snapshotId);
        for (final result in [active, draft]) {
          expect(result.error, isNull);
          expect(
            labelMap(result.finalLabels)['sample'],
            processed.labels['sample'],
          );
          expect(
            labelMap(result.finalLabelOrigins)['sample'],
            labelMap(result.storedLabelOrigins!)['sample'],
          );
          expect(
            labelMap(result.finalLabelOrigins),
            containsPair('sample', 'matcher'),
          );
          expect(result.trace.last.failureCode, 'query_result');
        }
        expect(requested, [
          ...expected,
          ...expected,
        ], reason: 'Active and draft query time');
        expect(await _state(session), before);
        await client.alertConsole.snapshot();
        await _waitForLogs(session, logging, control + 2);
        expect(await _sessionLogs(session, 'ruleSimulator'), simulationLogs);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}

/// Polls the session log table until [endpoint] has [count] rows.
///
/// Serverpod writes a session's log when the session closes, which can be
/// after the response; the loop reads the table and never sleeps.
Future<void> _waitForLogs(Session session, String endpoint, int count) async {
  for (var i = 0; i < 100000; i++) {
    if (await _sessionLogs(session, endpoint) >= count) return;
  }
  fail('no session log row for $endpoint');
}

/// [labels] as a map, as the client receives them.
Map<String, String> labelMap(List<rpc.SimulatedLabel> labels) => {
  for (final label in labels) label.key: label.value,
};
