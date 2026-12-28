import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/matcher/matcher_regex_worker.dart';
import 'package:correlia_server/src/pipeline/pipeline.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../db/ingest_config_test.dart' as fixture;
import '../db/pipeline_test.dart' as support;
import '../unit/correlation/fixture.dart';
import '../unit/ingest/alertmanager_decoder_test.dart' as payload;
import 'incident_fixture.dart';
import 'secret_fixture.dart';

typedef Fields = Map<String, Object?>;

Fields problem(
  String name,
  int t, {
  bool clear = false,
  Map<String, String> labels = const {},
}) {
  String stamp(int offset) =>
      support.now.add(Duration(seconds: offset)).toIso8601String();
  return payload.alert(
    labels: {'alertname': name, 'severity': 'warning', 'grp': 'one', ...labels},
    startsAt: stamp(clear ? t - 1 : t),
    status: clear ? 'resolved' : 'firing',
    endsAt: clear ? stamp(t) : '0001-01-01T00:00:00Z',
    annotations: {'summary': name},
  );
}

const matchName = {
  'field': 'labels.alertname',
  'op': 'regex',
  'value': 'node',
};

/// Forces expiry of a requested regex call, independently of isolate startup.
MatcherRegexWorker controlledRegex({
  bool Function()? expire,
  void Function()? completed,
}) {
  final worker = MatcherRegexWorker(
    elapsed: () => Duration.zero,
    arm: (delay, fire) {
      if (delay <= const Duration(milliseconds: 20)) {
        if (expire?.call() ?? false) scheduleMicrotask(fire);
        return () => completed?.call();
      }
      return () {};
    },
  );
  addTearDown(worker.close);
  return worker;
}

/// Drives real raw pin and processing transactions on a controlled clock.
final class IncidentPipeline {
  IncidentPipeline(this.session) : h = IncidentHarness(session);
  final Session session;
  final IncidentHarness h;
  DateTime now = support.now;
  DateTime clock() => now;
  int revision = 0;
  String? pin;

  Future<String> publish(
    List<Fields> rules, {
    Fields? matcher,
    bool routed = false,
    List<String> subscribers = const [],
    List<String> excluded = const [],
    List<Fields>? outputs,
    Fields? operations,
    Map<String, String> additionalSecrets = const {},
    Future<void> Function(Transaction)? beforeInventoryForTest,
    Duration? publicationHangGuard,
  }) async {
    final result =
        await IngestConfigRepository(
          session,
          secretStore: testSecretStore,
          beforeInventoryForTest: beforeInventoryForTest,
          activeLockHangGuardForTest: publicationHangGuard,
        ).publishConfig(
          {
            'format_version': 2,
            'revision': ++revision,
            'expected_active_snapshot': pin,
            'sources': [
              {
                'id': fixture.sourceId,
                'kind': 'alertmanager',
                'enabled': true,
                'credentials': [
                  {'ref': 'token', 'type': 'bearer'},
                ],
                'output_ids': [if (routed) fixture.outputId],
                if (excluded.isNotEmpty) 'excluded_identity_labels': excluded,
              },
            ],
            'outputs':
                outputs ??
                [
                  if (routed || subscribers.isNotEmpty)
                    {
                      'id': fixture.outputId,
                      'kind': 'webhook',
                      'url': 'http://127.0.0.1:9099/events',
                      'signing_key_ref': 'key',
                    },
                ],
            if (subscribers.isNotEmpty) 'incident_output_ids': subscribers,
            if (rules.isNotEmpty) 'correlation': correlationSection(rules),
            'matcher': ?matcher,
            'pipeline_operations': ?operations,
          },
          {
            'token': fixture.token(1),
            if (routed || subscribers.isNotEmpty || outputs != null)
              'key': fixture.token(2),
            ...additionalSecrets,
          },
          runMode: 'test',
          clock: clock,
        );
    return pin = result.snapshotId;
  }

  PipelineRepository worker({
    MatcherRegexWorker? regex,
    Duration Function()? elapsed,
  }) => PipelineRepository(
    session,
    clock: clock,
    retryDelay: (_) => Duration.zero,
    elapsedForTest: elapsed ?? () => Duration.zero,
    regexWorker: regex,
  );

  Future<void> seed(
    List<Fields> alerts, {
    int at = 0,
    PipelineRepository? owner,
  }) async {
    now = support.now.add(Duration(seconds: at));
    await support.seed(session, alerts, observed: now);
    expect(await (owner ?? worker()).pinOne(), isTrue);
  }

  Future<void> commit(
    List<Fields> alerts, {
    int at = 0,
    PipelineRepository? owner,
  }) async {
    final w = owner ?? worker();
    await seed(alerts, at: at, owner: w);
    expect(await w.processOne(), isTrue);
    expect(
      await scalar("SELECT count(*) FROM raw_inbox WHERE status!='done'"),
      0,
    );
  }

  Future<Object?> scalar(String sql) async =>
      (await session.db.unsafeQuery(sql)).single[0];
  Future<List<Fields>> rows(String sql) async => [
    for (final r in await session.db.unsafeQuery(sql)) r.toColumnMap(),
  ];
  Future<List<Fields>> incidents() =>
      rows('SELECT * FROM incidents ORDER BY id');
  Future<Fields> outcome() async =>
      jsonDecode(
            await scalar(
                  'SELECT outcome_json FROM raw_inbox ORDER BY observed_at DESC LIMIT 1',
                )
                as String,
          )
          as Fields;
  Future<List<CanonicalEvent>> events() async => [
    for (final row in await rows(
      'SELECT payload FROM events ORDER BY observed_at,source_time',
    ))
      CloudEvent.decode(row['payload'] as Uint8List).event,
  ];

  /// Checks version continuity, causal references, crossing work and deliveries.
  Future<void> ledger(
    List<String> kinds, {
    int copies = 0,
    bool eachEffect = false,
  }) async {
    final rows = await this.rows(
      '''SELECT a.entity_id,a.entity_version,a.change_kind,e.event_id IS NOT NULL AS cause,
      n.version IS NOT NULL AS work FROM activity a
      LEFT JOIN events e ON e.event_id=a.cause_event_id AND e.raw_id=a.cause_raw_id
      LEFT JOIN incident_notification_intents n ON n.incident_id=a.entity_id AND n.version=a.entity_version
        AND n.cause_event_id=a.cause_event_id AND n.kind=a.change_kind
      WHERE a.entity_kind='incident' ORDER BY a.id''',
    );
    expect(rows.map((r) => r['change_kind']), kinds);
    final versions = <Object?, int>{};
    for (final r in rows) {
      final id = r['entity_id'];
      expect(r['entity_version'], versions[id] = (versions[id] ?? 0) + 1);
      expect(r['work'], r['change_kind'] == 'threshold_crossed');
      if (![
        'closed',
        'acknowledged',
        'unacknowledged',
      ].contains(r['change_kind'])) {
        expect(r['cause'], isTrue);
      }
    }
    expect(
      await scalar('SELECT count(*) FROM incident_notification_intents'),
      kinds.where((k) => k == 'threshold_crossed').length,
    );
    expect(
      await scalar('SELECT count(*) FROM outbox WHERE message_id IS NOT NULL'),
      copies,
    );
    if (eachEffect) {
      final verified = await this.rows('''WITH copies AS (
        SELECT o.message_id,o.event_id,e.raw_id,convert_from(o.payload,'UTF8')::jsonb AS msg
        FROM outbox o JOIN events e ON
          (o.event_observed_at,o.event_id,o.event_disposition)=(e.observed_at,e.event_id,e.disposition)
        WHERE o.message_id IS NOT NULL
      ) SELECT a.change_kind FROM activity a JOIN copies o
        ON o.raw_id=a.cause_raw_id AND o.event_id=a.cause_event_id
        AND o.event_id::text=o.msg->'data'->>'cause_event_id'
        AND o.message_id::text=o.msg->>'id'
        AND a.entity_id::text=o.msg->'data'->>'incident_id'
        AND a.entity_version::text=o.msg->'data'->>'version'
        AND a.change_kind=o.msg->'data'->>'change_kind'
        WHERE a.entity_kind='incident' ORDER BY a.id''');
      expect(
        verified.map((r) => r['change_kind']),
        kinds.where(
          (k) => !['acknowledged', 'unacknowledged', 'closed'].contains(k),
        ),
      );
    }
    await h.expectCountersMatch();
  }
}
