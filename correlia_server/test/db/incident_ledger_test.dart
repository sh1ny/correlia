@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';

void main() {
  withServerpod(
    'incident ledger',
    (builder, _) {
      late IncidentHarness h;

      setUp(() async {
        final session = builder.build();
        await IncidentHarness.reset(session);
        h = IncidentHarness(session);
      });

      tearDown(() async => h.expectCountersMatch());

      test('opening_and_crossing_at_once', () async {
        h.publish([incidentRule('r', count: 1)]);
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        expect(await h.ledger(id), [(1, 'opened'), (2, 'threshold_crossed')]);
        final entries = await h.rows(
          '''SELECT actor_kind, actor_ref, cause_event_id::text AS event,
cause_raw_id::text AS raw FROM activity WHERE entity_kind = 'incident'
ORDER BY id''',
        );
        for (final entry in entries) {
          expect(entry['actor_kind'], 'pipeline');
          expect(entry['actor_ref'], isNull);
          expect(entry['event'], h.lastEventId);
          expect(entry['raw'], h.lastRawId);
        }
      });

      test('every_change_kind_names_its_actor_and_cause', () async {
        h.publish([incidentRule('r', count: 2, cap: 300, reopen: 300)]);
        LedgerEntry pipelineEntry(int version, String kind) =>
            (version, kind, 'pipeline', null, h.lastEventId, h.lastRawId);
        Future<void> step(
          int id,
          Future<Object?> Function() action,
          List<String> kinds, {
          String? operator,
        }) async {
          final before = await h.entries(id);
          final version = (await h.incident(id))['version'] as int;
          expect(before.last.$1, version);
          await action();
          expect(await h.entries(id), [
            ...before,
            for (final (i, kind) in kinds.indexed)
              operator == null
                  ? pipelineEntry(version + i + 1, kind)
                  : (version + i + 1, kind, 'operator', operator, null, null),
          ], reason: kinds.join(', '));
          expect((await h.incident(id))['version'], version + kinds.length);
        }

        await h.fire('x', t: 0);
        final a = (await h.incidentIds()).single;
        expect(await h.entries(a), [pipelineEntry(1, 'opened')]);
        await step(a, () => h.fire('y', t: 1), [
          'member_joined',
          'threshold_crossed',
        ]);
        await step(
          a,
          () => h.fire('y', t: 2, severity: EventSeverity.critical),
          ['severity_changed'],
        );
        await step(a, () => h.clear('y', t: 3), ['member_left']);
        await step(a, () => h.fire('y', t: 4), ['member_rejoined']);
        await step(a, () => h.clear('x', t: 5), ['member_left']);
        await step(a, () => h.clear('y', t: 6), ['resolved']);
        await step(a, () => h.fire('z', t: 7), ['reopened']);
        await step(
          a,
          () => h.acknowledge(a, 'operator-a'),
          ['acknowledged'],
          operator: 'operator-a',
        );
        await step(
          a,
          () => h.unacknowledge(a, 'operator-b'),
          ['unacknowledged'],
          operator: 'operator-b',
        );
        await step(a, () => h.fire('w', t: 400), ['admission_ended']);
        final [_, b] = await h.incidentIds();
        expect(await h.entries(b), [pipelineEntry(1, 'opened')]);
        await step(
          a,
          () => h.close(a, actor: 'operator-c'),
          ['closed'],
          operator: 'operator-c',
        );
      });

      test('a_failed_change_leaves_no_entry', () async {
        await h.fire('x', t: 0);
        await h.fire('y', t: 1);
        final id = (await h.incidentIds()).single;
        final before = await h.rows('SELECT count(*) AS n FROM activity');
        await expectLater(
          h.close(id, version: 1),
          throwsA(
            isA<IncidentWriteError>().having(
              (e) => e.code,
              'code',
              'stale_version',
            ),
          ),
        );
        // The refusal reads the incident row and writes nothing.
        expect(h.operation!.last, 1);
        expect(await h.rows('SELECT count(*) AS n FROM activity'), before);
        expect(await h.ledger(id), [(1, 'opened'), (2, 'member_joined')]);
        expect(await h.status(id), 'open');
      });

      test('a_rolled_back_change_leaves_no_state_or_entry', () async {
        h.publish([incidentRule('r', count: 1)]);
        final x = await h.firing('x', t: 0);
        const entriesSql =
            "SELECT count(*) FROM activity WHERE entity_kind = 'incident'";
        int? inside;
        await expectLater(
          h.applyAll(
            [x],
            beforeCommit: (s, tx) async {
              final rows = await s.db.unsafeQuery(entriesSql, transaction: tx);
              inside = rows.single[0] as int;
              throw StateError('roll back');
            },
          ),
          throwsStateError,
        );
        expect(inside, 2);
        expect(await h.incidentIds(), isEmpty);
        expect(await h.activeIn('x'), isEmpty);
        expect((await h.rows(entriesSql)).single['count'], 0);
        expect((await h.apply(x)).opened, 1);
        final id = (await h.incidentIds()).single;
        expect(await h.ledger(id), [(1, 'opened'), (2, 'threshold_crossed')]);
        expect((await h.rows(entriesSql)).single['count'], 2);
      });

      test('a_cap_successor_s_entries', () async {
        h.publish([incidentRule('r', count: 1, cap: 300)]);
        await h.fire('x', t: 0);
        final a = (await h.incidentIds()).single;
        final before = await h.ledger(a);
        await h.fire('z', t: 400);
        final [_, b] = await h.incidentIds();
        expect(await h.ledger(a), [...before, (3, 'admission_ended')]);
        expect(await h.ledger(b), [(1, 'opened'), (2, 'threshold_crossed')]);
        expect(await h.links(), [(a, b, 'cap')]);
      });

      test('a_closed_link_added_to_an_existing_incident', () async {
        h.publish([incidentRule('r', count: 1)]);
        const labels = {'grp': 'g1', 'alt': 'z'};
        await h.fire('x', t: 0, labels: labels);
        final a = (await h.incidentIds()).single;
        await h.close(a);
        h.publish([
          incidentRule('r', keys: ['alt'], count: 1),
        ]);
        await h.fire('w', t: 1, labels: labels);
        final c = (await h.incidentIds()).last;
        expect((await h.incident(c))['crossed_version'], isNotNull);
        await h.clear('x', t: 2);
        expect((await h.membership(a, 'x'))!['left_after_close'], isTrue);
        final version = (await h.incident(c))['version'] as int;
        final entries = await h.ledger(c);
        expect(await h.links(), isEmpty);
        await h.fire('x', t: 3, labels: labels);
        expect(await h.activeIn('x'), [c]);
        expect((await h.incident(c))['version'], version + 1);
        expect(await h.ledger(c), [...entries, (version + 1, 'member_joined')]);
        expect(await h.links(), [(a, c, 'closed')]);
        expect(await h.status(a), 'closed');
      });

      test('the_last_member_s_clear_writes_one_resolved_entry', () async {
        await h.fire('x', t: 0);
        await h.fire('y', t: 1);
        await h.clear('y', t: 2);
        await h.fire('y', t: 3);
        await h.clear('y', t: 4);
        final id = (await h.incidentIds()).single;
        final incident = await h.incident(id);
        expect(incident['version'], 5);
        expect(incident['active_members'], 1);
        final result = await h.clear('x', t: 5);
        expect(result.shrunk, 1);
        expect(result.resolved, 1);
        expect(await h.ledger(id), [
          (1, 'opened'),
          (2, 'member_joined'),
          (3, 'member_left'),
          (4, 'member_rejoined'),
          (5, 'member_left'),
          (6, 'resolved'),
        ]);
      });

      test('a_join_that_raises_current_severity', () async {
        h.publish([incidentRule('r', count: 1)]);
        await h.fire('w', t: 0);
        final id = (await h.incidentIds()).single;
        expect((await h.incident(id))['crossed_version'], isNotNull);
        expect((await h.incident(id))['current_severity'], 'warning');
        await h.fire('c', t: 1, severity: EventSeverity.critical);
        final incident = await h.incident(id);
        expect(incident['current_severity'], 'critical');
        expect(incident['version'], 3);
        expect(await h.ledger(id), [
          (1, 'opened'),
          (2, 'threshold_crossed'),
          (3, 'member_joined'),
        ]);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
