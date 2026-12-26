@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:correlia_server/src/state/write_pages.dart' show statePageSize;
import 'package:serverpod/serverpod.dart' show QueryParameters;
import 'package:test/test.dart';

import '../support/counting_session.dart';
import '../support/icinga2_pipeline.dart'
    show icinga2DbSourceId, processIcinga2;
import '../support/icinga2_stream_pipeline.dart';
import '../support/incident_fixture.dart';
import '../support/incident_operator_pipeline.dart';
import '../support/test_people.dart';
import '../support/incident_pipeline.dart';
import '../support/storage_budget.dart';
import '../support/team_fixture.dart';
import '../unit/correlation/fixture.dart'
    show correlationRule, correlationSection;

Future<int> _alert(OperatorPipeline f, String name) => f.alertId(name);

Future<int> _active(OperatorPipeline f, int alert, {String rule = 'r'}) async =>
    (await f.session.db.unsafeQuery(
          '''
      SELECT incident_id FROM incident_alerts WHERE alert_id=@alert AND rule_id=@rule AND active
    ''',
          parameters: QueryParameters.named({'alert': alert, 'rule': rule}),
        )).single[0]
        as int;

Future<Fields> _incident(OperatorPipeline f, int id) async =>
    (await f.p.incidents()).singleWhere((i) => i['id'] == id);

Future<Map<String, Object?>> _pair(
  OperatorPipeline f,
  int from,
  int to,
  int key, {
  bool link = false,
  int? seen,
}) async => {
  ...await f.request(from, key, seen: seen),
  if (link) 'relatedIncidentId': '$to' else 'targetIncidentId': '$to',
  if (link)
    'relatedExpectedVersion': '${await f.version(to)}'
  else
    'targetExpectedVersion': '${await f.version(to)}',
};

Future<Map<String, Object?>> _split(
  OperatorPipeline f,
  int id,
  int alert,
  int key,
) async => {
  ...await f.request(id, key),
  'alertId': '$alert',
};

Future<void> _assertEffects(
  OperatorPipeline f,
  List<(int, String, int?)> expected,
) async {
  final rows = await f.ledger();
  expect(
    rows.map(
      (r) => (r['entity_id'], r['change_kind'], r['related_incident_id']),
    ),
    expected,
  );
  for (final row in rows) {
    expect(row['actor_ref'], f.person.actor);
    expect(row['cause_event_id'], isNull);
    expect(row['cause_raw_id'], isNull);
  }
  expect(await f.p.scalar('SELECT count(*) FROM outbox'), 0);
}

/// Makes the caller an installation viewer with exactly these team [roles].
Future<void> _become(OperatorPipeline f, Map<String, String> roles) async {
  await f.session.db.unsafeSimpleExecute(
    "UPDATE person SET role='viewer'; DELETE FROM team_member",
  );
  for (final MapEntry(key: team, value: role) in roles.entries) {
    await f.session.db.unsafeExecute(teamGrant(f.person.id, team, role));
  }
}

Future<Map<int, Object?>> _teams(OperatorPipeline f) async => {
  for (final row in await f.p.incidents()) row['id'] as int: row['team_id'],
};

Fields _problem(
  String name,
  int t, {
  String group = 'one',
  bool clear = false,
  String severity = 'warning',
  String? host,
  String? zone,
}) => problem(
  name,
  t,
  clear: clear,
  labels: {'grp': group, 'severity': severity, 'host': ?host, 'zone': ?zone},
);

Future<(OperatorPipeline, int, int)> _twoGroups({int count = 10}) async {
  final f = await OperatorPipeline.open();
  await f.p.publish([incidentRule('r', count: count)]);
  await f.commit([_problem('a', 1), _problem('b', 1, group: 'two')], 1);
  return (
    f,
    await _active(f, await _alert(f, 'a')),
    await _active(f, await _alert(f, 'b')),
  );
}

void main() {
  test('A stale side prevents the entire action', () async {
    final (f, source, target) = await _twoGroups();
    final merge = await _pair(f, source, target, 1);
    final link = await _pair(f, source, target, 2, link: true);
    await f.action('acknowledge', await f.request(source, 3));
    final before = await f.p.incidents();
    await expectLater(
      f.action('merge', merge),
      operatorRefuses('stale_version'),
    );
    await expectLater(f.action('link', link), operatorRefuses('stale_version'));
    expect(await f.p.incidents(), before);
    expect(await f.p.scalar('SELECT count(*) FROM incident_links'), 0);
    expect(await f.p.scalar('SELECT count(*) FROM incident_notes'), 0);
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_operator_requests'),
      1,
    );
    await _assertEffects(f, [(source, 'acknowledged', null)]);
  });

  test('Missing and closed incidents produce specific results', () async {
    final (f, source, target) = await _twoGroups();
    await expectLater(
      f.action('acknowledge', await f.request(99999, 1, seen: 1)),
      operatorRefuses('not_found'),
    );
    final seen = await f.version(source);
    await f.action('close', await f.request(source, 2));
    await expectLater(
      f.action('acknowledge', await f.request(source, 3, seen: seen)),
      operatorRefuses('incident_closed'),
    );
    await expectLater(
      f.action('close', await f.request(source, 4, seen: seen)),
      operatorRefuses('already_closed'),
    );
    await expectLater(
      f.action('link', {
        ...await f.request(target, 5),
        'relatedIncidentId': '$target',
        'relatedExpectedVersion': '1',
      }),
      operatorRefuses('invalid_input'),
    );
    expect(
      await f.p.scalar('SELECT count(*) FROM incident_operator_requests'),
      1,
    );
    await _assertEffects(f, [(source, 'closed', null)]);
  });

  test('Merge across keys uses the chosen target', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([incidentRule('r', cap: 60)]);
    await f.commit([_problem('a', 1), _problem('aa', 1)], 1);
    final a = await _alert(f, 'a');
    final source = await _active(f, a);
    await f.p.publish([incidentRule('r', cap: 120, count: 3)]);
    await f.commit([_problem('b', 2, group: 'two')], 2);
    final target = await _active(f, await _alert(f, 'b'));
    await f.action('addNote', {
      ...await f.request(source, 1),
      'body': 'source only',
    });
    await f.action('acknowledge', await f.request(target, 2));
    await f.session.db.unsafeExecute('''
      INSERT INTO incident_alerts(incident_id,alert_id,rule_id,active,severity,first_joined_seconds,first_joined_nanos,
        last_joined_seconds,last_joined_nanos,left_seconds,left_nanos,join_seq)
      VALUES (@t,@a,'r',false,'warning',1,10,1,10,2,0,nextval('incident_join_seq'))
    ''', parameters: QueryParameters.named({'t': target, 'a': a}));
    final before = await f.p.incidents();
    await f.instant(3);
    final result = await f.action('merge', await _pair(f, source, target, 3));
    expect(result.incidentId, '$source');
    expect(result.relatedIncidentId, '$target');
    final src = await _incident(f, source), dst = await _incident(f, target);
    expect(
      (
        src['status'],
        src['merged_into_id'],
        src['active_members'],
        src['admission_end'],
      ),
      ('closed', target, 0, 'close'),
    );
    expect(
      (dst['status'], dst['active_members'], dst['admission_open']),
      ('open', 3, true),
    );
    final after = [src, dst];
    for (final (index, row) in before.indexed) {
      for (final field in [
        'owner_ref',
        'max_open_seconds',
        'observation_count',
        'snapshot_id',
        'opened_seconds',
        'group_digest',
      ]) {
        expect(after[index][field], row[field], reason: field);
      }
    }
    final history = await f.p.rows(
      'SELECT incident_id,active,first_joined_seconds,left_after_close FROM incident_alerts WHERE alert_id=$a ORDER BY incident_id',
    );
    expect(history.first['active'], false);
    expect(history.first['left_after_close'], false);
    expect(history.last['active'], true);
    expect(history.last['first_joined_seconds'], 1);
    expect(await f.p.scalar('SELECT incident_id FROM incident_notes'), source);
    expect(
      await f.p.scalar(
        'SELECT version FROM incident_notification_intents WHERE incident_id=$target',
      ),
      dst['version'],
    );
    final effects = await f.ledger();
    expect(effects.skip(2).map((r) => r['occurred_at']), everyElement(f.p.now));
    await _assertEffects(f, [
      (source, 'note_added', null),
      (target, 'acknowledged', null),
      (source, 'merged_out', target),
      (target, 'merged_in', source),
      (target, 'threshold_crossed', null),
    ]);
  });

  test('A merge transfers multiple membership pages once', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([
      incidentRule('r', unit: 'distinct_hosts', hostField: 'labels.host'),
    ]);
    const quantity = statePageSize + 1;
    await f.commit([
      for (var n = 0; n < quantity; n++) _problem('bulk-$n', 1, host: 'shared'),
      _problem('destination', 1, group: 'two', host: 'shared'),
    ], 1);
    final source = await _active(f, await f.alertId('bulk-0'));
    final target = await _active(f, await f.alertId('destination'));
    await f.action('merge', await _pair(f, source, target, 1));
    expect((await _incident(f, source))['active_members'], 0);
    expect((await _incident(f, source))['distinct_hosts'], 0);
    expect((await _incident(f, target))['active_members'], quantity + 1);
    expect((await _incident(f, target))['distinct_hosts'], 1);
    expect(
      await f.p.scalar('SELECT members FROM incident_hosts'),
      quantity + 1,
    );
    expect(
      await f.p.scalar(
        'SELECT count(*) FROM incident_alerts WHERE incident_id=$source AND NOT active',
      ),
      quantity,
    );
    expect(
      await f.p.scalar(
        'SELECT count(*) FROM incident_alerts WHERE incident_id=$target AND active',
      ),
      quantity + 1,
    );
    await _assertEffects(f, [
      (source, 'merged_out', target),
      (target, 'merged_in', source),
    ]);
  });

  test('A merge batches missing-fence evidence by member page', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([
      incidentRule('r', unit: 'distinct_hosts', hostField: 'labels.host'),
    ]);
    const quantity = statePageSize + 1;
    await f.commit([
      for (var n = 0; n < quantity; n++)
        _problem('bulk-$n', 1, host: 'shared', zone: 'retained'),
    ], 1);
    final source = (await f.ids()).single;
    await f.session.db.unsafeExecute('''
      UPDATE alerts SET "fenceEventId"='14386c67-f293-4c54-ba24-f6c910883317'
    ''');
    await f.p.publish([
      incidentRule('r', unit: 'distinct_hosts', hostField: 'labels.zone'),
    ]);
    await f.commit([
      _problem('destination', 2, group: 'two', host: 'target', zone: 'target'),
    ], 2);
    final target = await _active(f, await f.alertId('destination'));
    final from = (id: source, version: await f.version(source));
    final to = (id: target, version: await f.version(target));
    final measured = CountingSession(
      f.session,
      include: (sql) => sql.contains('events_effective_source_time'),
    );
    addTearDown(measured.close);
    await measured.db.transaction((tx) async {
      final writer = IncidentWriter(measured, beforeQuery: () async {});
      await writer.changeMembership(
        tx,
        MergeIncidents(from, to),
        actor: OperatorActor(f.person.actor),
        now: f.p.now,
      );
    });
    final merged = await _incident(f, target);
    expect(merged['active_members'], quantity + 1);
    expect(merged['distinct_hosts'], 2);
    expect(
      (await f.p.rows(
        'SELECT members FROM incident_hosts ORDER BY members',
      )).map((r) => r['members']),
      [1, quantity],
    );
    expect(measured.statements, 2, reason: 'One fallback read per member page');
    await _assertEffects(f, [
      (source, 'merged_out', target),
      (target, 'merged_in', source),
    ]);
  });

  test('A merge finds the newest nanosecond on the next evidence page', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([
      incidentRule('r', unit: 'distinct_hosts', hostField: 'labels.host'),
    ]);
    await f.commit([_problem('source', 1, host: 'initial', zone: 'first')], 1);
    final original = (await f.p.events()).single;
    final alert = await _alert(f, 'source');
    final source = await _active(f, alert);

    // PostgreSQL sorts these by receipt within one source microsecond.
    // The highest source nanosecond sorts last and must win on the next page.
    final sourceTime = original.sourceTime!;
    final observed = DateTime.parse(original.observedAt.toRfc3339());
    final ids = [original.eventId];
    for (final (offset, host) in [(1, 'second'), (2, 'winner')]) {
      final receipt = observed.subtract(Duration(microseconds: offset));
      final nanos = EventTimestamp.fromParts(
        sourceTime.seconds,
        sourceTime.nanos + offset,
      );
      final event = CanonicalEvent.create(
        source: original.source,
        kind: original.kind,
        status: original.status,
        severity: original.severity,
        summary: original.summary,
        identityFields: original.identityFields,
        dedupKey: original.dedupKey,
        observationKey: ObservationKey.native('tied-evidence-$offset'),
        observedAt: EventTimestamp.parse(receipt.toIso8601String()),
        processedAt: original.processedAt,
        raw: original.raw,
        pipeline: original.pipeline,
        labels: {...original.labels, 'zone': host},
        sourceTime: nanos,
        reportedSourceTime: nanos.toRfc3339(),
      );
      expect(event.fingerprint, original.fingerprint);
      ids.add(event.eventId);
      await storeFixturePayload(
        f.session,
        '''
        INSERT INTO events (observed_at,event_id,disposition,raw_observed_at,raw_id,
          source_id,config_snapshot_id,source_time,payload,state_outcome,effective_source_time)
        SELECT @receipt,@id::uuid,disposition,raw_observed_at,raw_id,
          source_id,config_snapshot_id,source_time,@payload,state_outcome,effective_source_time
        FROM events WHERE event_id=@original::uuid
      ''',
        parameters: QueryParameters.named({
          'receipt': receipt,
          'id': event.eventId,
          'original': original.eventId,
          'payload': CloudEvent(event: event).toJsonBytes(),
        }),
      );
    }
    expect(
      await f.p.scalar(
        'SELECT count(DISTINCT events_effective_source_time(events)) FROM events',
      ),
      1,
    );
    expect(
      (await f.p.rows(
        'SELECT event_id::text FROM events ORDER BY observed_at DESC',
      )).map((row) => row['event_id']),
      ids,
    );

    await f.session.db.unsafeExecute('''
      UPDATE alerts SET "fenceEventId"='14386c67-f293-4c54-ba24-f6c910883317' WHERE id=$alert
    ''');
    await f.p.publish([
      incidentRule('r', unit: 'distinct_hosts', hostField: 'labels.zone'),
    ]);
    await f.commit([
      _problem('destination', 2, group: 'two', host: 'target', zone: 'winner'),
    ], 2);
    final target = await _active(f, await _alert(f, 'destination'));
    await f.action('merge', await _pair(f, source, target, 1));
    expect(await _active(f, alert), target);
    expect((await _incident(f, target))['active_members'], 2);
    expect((await _incident(f, target))['distinct_hosts'], 1);
    expect(await f.p.scalar('SELECT members FROM incident_hosts'), 2);
    await _assertEffects(f, [
      (source, 'merged_out', target),
      (target, 'merged_in', source),
    ]);
  });

  test('A merged group keeps normal admission', () async {
    final (f, source, target) = await _twoGroups();
    final a = await _alert(f, 'a');
    await f.action('merge', await _pair(f, source, target, 1));
    await f.commit([_problem('new', 2), _problem('a', 2)], 2);
    final successor = await _active(f, await _alert(f, 'new'));
    expect(successor, isNot(anyOf(source, target)));
    expect(await _active(f, a), target);
    await f.commit([_problem('a', 3, clear: true)], 3);
    await f.commit([_problem('a', 4)], 4);
    expect(await _active(f, a), target);
    expect((await _incident(f, source))['status'], 'closed');
    expect(
      await f.p.scalar(
        "SELECT count(*) FROM incident_alerts WHERE alert_id=$a AND active",
      ),
      1,
    );
    await _assertEffects(f, [
      (source, 'merged_out', target),
      (target, 'merged_in', source),
    ]);
  });

  test('A merge cannot change rules or reopen an incident', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([incidentRule('r'), incidentRule('other')]);
    await f.commit([_problem('a', 1), _problem('b', 1, group: 'two')], 1);
    final a = await _alert(f, 'a'), b = await _alert(f, 'b');
    final source = await _active(f, a),
        other = await _active(f, b, rule: 'other'),
        target = await _active(f, b);
    await expectLater(
      f.action('merge', await _pair(f, source, other, 1, seen: 999)),
      operatorRefuses('incompatible_rule'),
    );
    await f.commit([_problem('a', 2, clear: true)], 2);
    await expectLater(
      f.action('merge', await _pair(f, source, target, 2, seen: 999)),
      operatorRefuses('incident_not_open'),
    );
    await f.action('close', await f.request(source, 3));
    await expectLater(
      f.action('merge', await _pair(f, source, target, 4, seen: 999)),
      operatorRefuses('incident_not_open'),
    );
    await f.action('link', await _pair(f, source, other, 5, link: true));
    await _assertEffects(f, [
      (source, 'closed', null),
      ...([
        source,
        other,
      ]..sort()).map((id) => (id, 'linked', id == source ? other : source)),
    ]);
    expect(await f.p.scalar('SELECT reason FROM incident_links'), 'manual');
  });

  test('Host policy changes while some evidence has expired', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([
      incidentRule('r', unit: 'distinct_hosts', hostField: 'labels.host'),
    ]);
    await f.commit([
      _problem('a', 1, host: 'host-1', zone: 'shared'),
      _problem('b', 1, host: 'host-2', zone: 'new'),
      _problem('c', 1, host: 'host-3', zone: 'expired'),
    ], 1);
    final source = await _active(f, await _alert(f, 'a'));
    final c = (await f.p.events()).singleWhere(
      (e) => e.labels['alertname'] == 'c',
    );
    final b = await f.alertId('b');
    // A silent confirmation retains membership and advances the fence without
    // retaining an event under its new ID.
    await f.session.db.unsafeExecute('''
      UPDATE alerts SET "fenceEventId"='14386c67-f293-4c54-ba24-f6c910883317' WHERE id=$b
    ''');
    await f.session.db.unsafeSimpleExecute(
      "DELETE FROM events WHERE event_id='${c.eventId}'; SELECT correlia_storage_settle('reclaim')",
    );
    await f.p.publish([
      incidentRule('r', unit: 'distinct_hosts', hostField: 'labels.zone'),
    ]);
    await f.commit([
      _problem('d', 2, group: 'two', host: 'host-4', zone: 'shared'),
    ], 2);
    final target = await _active(f, await _alert(f, 'd'));
    await f.action('merge', await _pair(f, source, target, 1));
    expect((await _incident(f, target))['distinct_hosts'], 2);
    expect((await _incident(f, target))['active_members'], 4);
    expect((await _incident(f, target))['observation_count'], 1);
    expect((await _incident(f, source))['observation_count'], 3);
    expect(
      (await f.p.rows(
        'SELECT members FROM incident_hosts ORDER BY members',
      )).map((r) => r['members']),
      [1, 2],
    );
    expect(
      await f.p.scalar(
        'SELECT count(*) FROM incident_alerts WHERE active AND host_key IS NULL',
      ),
      1,
    );
    expect(
      await f.p.scalar(
        "SELECT count(*) FROM events WHERE event_id='${c.eventId}'",
      ),
      0,
    );
    await f.commit([_problem('c', 3, host: 'host-3', zone: 'expired')], 3);
    expect((await _incident(f, target))['distinct_hosts'], 3);
    await _assertEffects(f, [
      (source, 'merged_out', target),
      (target, 'merged_in', source),
    ]);
  });

  test(
    'A host-policy merge finds stream evidence after a silent confirmation',
    () async {
      final f = await OperatorPipeline.open();
      Fields policy(String selector) => correlationSection([
        correlationRule(
          'r',
          {'kind': 'same_host'},
          threshold: {
            'count': 10,
            'unit': 'distinct_hosts',
            'host_field': selector,
          },
        ),
      ]);
      final first = await publishStreamDb(
        f.session,
        routed: false,
        clock: f.p.clock,
        correlation: policy('identity_fields.service'),
      );
      await f.instant(1);
      final checkTime = f.p.now.subtract(const Duration(minutes: 1));
      await seedStreamDb(
        f.session,
        first,
        [
          streamDbCheck(checkTime, host: 'source', service: 'a'),
          streamDbCheck(checkTime, host: 'source', service: 'b'),
        ],
        observed: f.p.now,
        receipts: [
          f.p.now.subtract(const Duration(milliseconds: 2)),
          f.p.now.subtract(const Duration(milliseconds: 1)),
        ],
      );
      await processIcinga2(f.session, f.p.now);
      final source = (await f.ids()).single;
      expect(
        await f.p.scalar(
          'SELECT count(*) FROM events WHERE observed_at<>raw_observed_at',
        ),
        2,
      );
      expect((await _incident(f, source))['distinct_hosts'], 2);

      await f.instant(2);
      await f.session.db.unsafeExecute('''
      INSERT INTO icinga2_sync_progress(sync_id,source_id,phase,rows_admitted,started_at)
      VALUES ('$streamDbSyncId','$icinga2DbSourceId','reading',1,correlia_now())
    ''');
      await seedStreamDb(
        f.session,
        first,
        [
          streamDbCheck(
            checkTime.add(const Duration(seconds: 30)),
            host: 'source',
            service: 'b',
            sync: true,
          ),
        ],
        observed: f.p.now,
        sync: true,
      );
      await processIcinga2(f.session, f.p.now);
      expect(await f.p.scalar('SELECT count(*) FROM events'), 2);
      expect(
        await f.p.scalar('''
      SELECT count(*) FROM alerts a WHERE NOT EXISTS (SELECT 1 FROM events e WHERE e.event_id=a."fenceEventId"::uuid)
    '''),
        1,
      );

      final second = await publishStreamDb(
        f.session,
        revision: 2,
        expectedActiveSnapshot: first,
        routed: false,
        clock: f.p.clock,
        correlation: policy('identity_fields.host'),
      );
      await f.instant(3);
      await seedStreamDb(f.session, second, [
        streamDbCheck(checkTime, host: 'target', service: 'c'),
      ], observed: f.p.now);
      await processIcinga2(f.session, f.p.now);
      final target = (await f.ids()).last;
      await f.action('merge', await _pair(f, source, target, 1));
      expect((await _incident(f, target))['active_members'], 3);
      expect((await _incident(f, target))['distinct_hosts'], 2);
      expect(
        (await f.p.rows(
          'SELECT members FROM incident_hosts ORDER BY members',
        )).map((r) => r['members']),
        [1, 2],
      );
      expect(await f.p.scalar('SELECT count(*) FROM events'), 3);
      await _assertEffects(f, [
        (source, 'merged_out', target),
        (target, 'merged_in', source),
      ]);
    },
  );

  test('Active severity is recalculated', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([incidentRule('r')]);
    await f.commit([
      _problem('a', 1, severity: 'critical'),
      _problem('b', 1),
      _problem('c', 1, group: 'two', severity: 'info'),
    ], 1);
    final a = await _alert(f, 'a'),
        source = await _active(f, await _alert(f, 'b')),
        target = await _active(f, await _alert(f, 'c'));
    await f.action('merge', await _pair(f, source, target, 1));
    expect((await _incident(f, source))['current_severity'], isNull);
    expect((await _incident(f, source))['peak_severity'], 'critical');
    expect((await _incident(f, target))['current_severity'], 'critical');
    await f.commit([_problem('a', 2, clear: true, severity: 'critical')], 2);
    expect((await _incident(f, target))['current_severity'], 'warning');
    expect((await _incident(f, target))['peak_severity'], 'critical');
    expect(
      await f.p.scalar(
        'SELECT count(*) FROM incident_alerts WHERE alert_id=$a AND active',
      ),
      0,
    );
    await _assertEffects(f, [
      (source, 'merged_out', target),
      (target, 'merged_in', source),
    ]);
  });

  test('Split a firing alert and keep the original group', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([incidentRule('r', count: 1, cap: 600)]);
    await f.commit([_problem('a', 1), _problem('b', 1)], 1);
    final source = (await f.ids()).single, a = await _alert(f, 'a');
    await f.action('acknowledge', await f.request(source, 1));
    await f.instant(2);
    final result = await f.action('split', await _split(f, source, a, 2));
    final child = int.parse(result.relatedIncidentId!);
    final split = await _incident(f, child);
    expect(
      (
        split['split_from_id'],
        split['admission_end'],
        split['observation_count'],
        split['owner_ref'],
      ),
      (source, 'split', 0, null),
    );
    expect(split['opened_seconds'], f.p.now.millisecondsSinceEpoch ~/ 1000);
    expect((await _incident(f, source))['owner_ref'], f.person.actor);
    await _assertEffects(f, [
      (source, 'acknowledged', null),
      (source, 'split_out', child),
      (child, 'split_opened', source),
      (child, 'threshold_crossed', null),
    ]);
    expect((await f.ledger())[2]['entity_version'], 1);
    expect((await f.ledger())[3]['entity_version'], 2);
    await f.commit([_problem('a', 3), _problem('c', 3)], 3);
    expect(await _active(f, a), child);
    expect(await _active(f, await _alert(f, 'c')), source);
    expect(
      await f.p.scalar(
        'SELECT count(*) FROM incident_notification_intents WHERE incident_id=$child',
      ),
      1,
    );
  });

  test('A split child does not take over succession after it clears', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([incidentRule('r', reopen: 0)]);
    await f.commit([_problem('a', 1), _problem('b', 1)], 1);
    final source = (await f.ids()).single, a = await _alert(f, 'a');
    final result = await f.action('split', await _split(f, source, a, 1));
    final child = int.parse(result.relatedIncidentId!);
    await f.commit([
      _problem('a', 2, clear: true),
      _problem('b', 2, clear: true),
    ], 2);
    await f.commit([_problem('a', 3)], 3);
    final next = await _active(f, a);
    expect(next, isNot(anyOf(source, child)));
    expect((await _incident(f, child))['status'], 'resolved');
    expect(
      await f.p.scalar(
        'SELECT predecessor_id FROM incident_links WHERE successor_id=$next',
      ),
      source,
    );
    await _assertEffects(f, [
      (source, 'split_out', child),
      (child, 'split_opened', source),
    ]);
  });

  test('Refuse a split with no valid division', () async {
    final (f, source, target) = await _twoGroups();
    final a = await _alert(f, 'a'), b = await _alert(f, 'b');
    await expectLater(
      f.action('split', await _split(f, source, b, 1)),
      operatorRefuses('member_not_active'),
    );
    await expectLater(
      f.action('split', await _split(f, source, a, 2)),
      operatorRefuses('last_active_member'),
    );
    await f.commit([_problem('a', 2, clear: true)], 2);
    await expectLater(
      f.action('split', await _split(f, source, a, 3)),
      operatorRefuses('incident_not_open'),
    );
    await f.action('close', await f.request(target, 4));
    await expectLater(
      f.action('split', await _split(f, target, b, 5)),
      operatorRefuses('incident_not_open'),
    );
    expect(await f.ids(), [source, target]);
    expect(await f.p.scalar('SELECT count(*) FROM incident_links'), 0);
    await _assertEffects(f, [(target, 'closed', null)]);
  });

  test('Related incidents can be linked without moving alerts', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([incidentRule('r'), incidentRule('other')]);
    await f.commit([_problem('a', 1)], 1);
    final a = await _alert(f, 'a'),
        source = await _active(f, await _alert(f, 'a'));
    final target = await _active(f, a, rule: 'other');
    await f.action('close', await f.request(source, 1));
    final before = await f.p.incidents();
    final args = await _pair(f, source, target, 2, link: true);
    final first = await f.action('link', args);
    final swapped = {
      ...args,
      'incidentId': '$target',
      'expectedVersion': args['relatedExpectedVersion'],
      'relatedIncidentId': '$source',
      'relatedExpectedVersion': args['expectedVersion'],
    };
    expect((await f.action('link', swapped)).toJson(), first.toJson());
    await f.action('link', await _pair(f, target, source, 3, link: true));
    final after = await f.p.incidents();
    for (final (index, i) in before.indexed) {
      expect(after[index], {...i, 'version': (i['version'] as int) + 1});
    }
    expect(await f.p.scalar('SELECT reason FROM incident_links'), 'manual');
    await _assertEffects(f, [
      (source, 'closed', null),
      ...([
        source,
        target,
      ]..sort()).map((id) => (id, 'linked', id == source ? target : source)),
    ]);
  });

  test('Existing links keep their original reason', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([incidentRule('r', cap: 1)]);
    await f.commit([_problem('a', 1)], 1);
    await f.commit([_problem('b', 2)], 2);
    final [predecessor, successor] = await f.ids();
    final before = await f.p.incidents();
    await f.action(
      'link',
      await _pair(f, successor, predecessor, 1, link: true),
    );
    expect(
      await f.p.rows(
        'SELECT predecessor_id,successor_id,reason FROM incident_links',
      ),
      [
        {
          'predecessor_id': predecessor,
          'successor_id': successor,
          'reason': 'cap',
        },
      ],
    );
    expect(await f.p.incidents(), before);
    final result = await f
        .action('split', await _split(f, predecessor, await _alert(f, 'a'), 2))
        .then<Object>((r) => r, onError: (Object e) => e);
    expect(
      result,
      isA<IncidentOperatorException>().having(
        (e) => e.code,
        'code',
        'last_active_member',
      ),
    );
    await _assertEffects(f, []);
  });

  test('A link cannot cross tenants', () async {
    final (f, source, target) = await _twoGroups();
    await f.session.db.unsafeExecute(
      "UPDATE incidents SET tenant='other' WHERE id=$target",
    );
    await expectLater(
      f.action('link', await _pair(f, source, target, 1, link: true)),
      operatorRefuses('incompatible_tenant'),
    );
    expect(await f.p.scalar('SELECT count(*) FROM incident_links'), 0);
    await _assertEffects(f, []);
  });

  test('Operator moves and notes carry metadata only', () async {
    final (f, source, target) = await _twoGroups();
    await f.instant(2);
    final note = await f.action('addNote', {
      ...await f.request(source, 1),
      'body': 'private memo',
    });
    final linked = await f.action(
      'link',
      await _pair(f, source, target, 2, link: true),
    );
    final merged = await f.action('merge', await _pair(f, source, target, 3));
    final effects = await f.ledger();
    expect(effects.map((e) => e['occurred_at']), everyElement(f.p.now));
    expect(effects.first['entity_version'].toString(), note.noteId);
    expect(
      effects
          .singleWhere(
            (e) => e['change_kind'] == 'linked' && e['entity_id'] == source,
          )['entity_version']
          .toString(),
      linked.version,
    );
    expect(
      effects
          .singleWhere((e) => e['change_kind'] == 'merged_in')['entity_version']
          .toString(),
      merged.relatedVersion,
    );
    expect(effects.toString(), isNot(contains('private memo')));
    await _assertEffects(f, [
      (source, 'note_added', null),
      ...([
        source,
        target,
      ]..sort()).map((id) => (id, 'linked', id == source ? target : source)),
      (source, 'merged_out', target),
      (target, 'merged_in', source),
    ]);
  });

  test('Private notes stay with their incident', () async {
    final (f, source, target) = await _twoGroups();
    await f.action('addNote', {
      ...await f.request(source, 1),
      'body': 'before move',
    });
    await f.action('merge', await _pair(f, source, target, 2));
    await f.instant(3);
    await f.action('addNote', {
      ...await f.request(source, 3),
      'body': 'after move',
    });
    final notes = await f.client.incidentOperator.listNotes(
      incidentId: '$source',
    );
    expect(notes.notes.map((n) => (n.actor, n.body)), [
      (f.person.actor, 'before move'),
      (f.person.actor, 'after move'),
    ]);
    expect(notes.notes.last.createdAt, f.p.now);
    expect(
      (await f.client.incidentOperator.listNotes(incidentId: '$target')).notes,
      isEmpty,
    );
    await _assertEffects(f, [
      (source, 'note_added', null),
      (source, 'merged_out', target),
      (target, 'merged_in', source),
      (source, 'note_added', null),
    ]);
    expect((await f.ledger()).toString(), isNot(contains('after move')));
  });

  test('I13 Two authorized teams', () async {
    final (f, source, target) = await _twoGroups();
    await f.session.db.unsafeExecute(teamIncident(source, 'red'));
    await f.session.db.unsafeExecute(teamIncident(target, 'blue'));
    final teams = {source: 'red', target: 'blue'};
    Future<List<Object?>> state() async => [
      await f.p.incidents(),
      for (final table in ['incident_alerts', 'incident_links', 'outbox'])
        await f.p.rows('SELECT t::text FROM $table t ORDER BY 1'),
    ];
    final before = await state();
    for (final (from, to) in [(source, target), (target, source)]) {
      for (final (roles, code) in [
        ({'red': 'operator', 'blue': 'viewer'}, 'operator_access_denied'),
        ({'red': 'viewer', 'blue': 'operator'}, 'operator_access_denied'),
        ({'red': 'operator'}, 'not_found'),
        ({'blue': 'operator'}, 'not_found'),
      ]) {
        await _become(f, roles);
        for (final link in [true, false]) {
          await expectLater(
            f.action(
              link ? 'link' : 'merge',
              await _pair(f, from, to, 1, link: link),
            ),
            operatorRefuses(code),
            reason: '$roles',
          );
        }
      }
    }
    expect(await state(), before);

    await _become(f, {'red': 'operator', 'blue': 'operator'});
    await f.action('addNote', {...await f.request(source, 1), 'body': 'red'});
    await f.action('link', await _pair(f, source, target, 2, link: true));
    expect(await _teams(f), teams);
    await f.action('merge', await _pair(f, source, target, 3));
    expect(await _teams(f), teams);
    expect((await _incident(f, source))['status'], 'closed');
    expect((await _incident(f, target))['active_members'], 2);

    // The pipeline's own updates leave the team alone too.
    await f.commit([
      _problem('a', 3, clear: true),
      _problem('b', 3, group: 'two', clear: true),
    ], 3);
    expect((await _incident(f, target))['status'], 'resolved');
    await f.commit([_problem('b', 4, group: 'two')], 4);
    expect((await _incident(f, target))['status'], 'open');
    expect(await _teams(f), teams);

    await _become(f, {'red': 'operator'});
    final notes = await f.client.incidentOperator.listNotes(
      incidentId: '$source',
    );
    expect(notes.notes.single.body, 'red');
  });

  test('I14 Split inherits the source', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([incidentRule('r', count: 10)]);
    await f.commit([
      for (final (name, group, zone) in [
        ('a', 'one', 'x'),
        ('b', 'one', 'y'),
        ('c', 'two', 'x'),
        ('d', 'two', 'y'),
      ])
        _problem(name, 1, group: group, zone: zone),
    ], 1);
    final [red, plain] = await f.ids();
    await f.session.db.unsafeExecute(teamIncident(red, 'red'));
    final children = <String, String>{};
    for (final (serial, (name, source)) in [('a', red), ('c', plain)].indexed) {
      await f.session.db.unsafeExecute(
        teamGrant(f.person.id, 'red', 'operator'),
      );
      await f.action('addNote', {
        ...await f.request(source, serial + 1),
        'body': 'stays',
      });
      final split = await f.action(
        'split',
        await _split(f, source, await _alert(f, name), serial + 3),
      );
      children[name] = split.relatedIncidentId!;
    }
    final [fromRed, fromPlain] = [
      for (final id in children.values) int.parse(id),
    ];
    expect(await _teams(f), {
      red: 'red',
      plain: null,
      fromRed: 'red',
      fromPlain: null,
    });
    Future<int> notes(int id) async =>
        (await f.client.incidentOperator.listNotes(
          incidentId: '$id',
        )).notes.length;
    expect([for (final id in await f.ids()) await notes(id)], [1, 1, 0, 0]);

    // An installation operator without a role in the team cannot use its child.
    await f.session.db.unsafeExecute('DELETE FROM team_member');
    await expectLater(notes(fromRed), operatorRefuses('not_found'));
    expect(await notes(fromPlain), 0);
    await _become(f, {'red': 'operator'});
    expect(await notes(fromRed), 0);
    await expectLater(
      notes(fromPlain),
      operatorRefuses('operator_access_denied'),
    );
  });
}
