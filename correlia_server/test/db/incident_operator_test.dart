@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';

Matcher _refused(String code) =>
    throwsA(isA<IncidentWriteError>().having((e) => e.code, 'code', code));

void main() {
  withServerpod(
    'incident operator actions',
    (builder, _) {
      late IncidentHarness h;

      setUp(() async {
        final session = builder.build();
        await IncidentHarness.reset(session);
        h = IncidentHarness(session);
      });

      tearDown(() async => h.expectCountersMatch());

      Future<OperatorOutcome> acknowledge(
        int id,
        String actor, {
        int? version,
      }) async {
        final expected = version ?? (await h.incident(id))['version'] as int;
        return h.operate(
          id,
          (writer, tx, now) => writer.acknowledge(
            tx,
            id,
            expectedVersion: expected,
            actor: OperatorActor(actor),
            now: now,
          ),
        );
      }

      Future<OperatorOutcome> unacknowledge(int id, String actor) async {
        final expected = (await h.incident(id))['version'] as int;
        return h.operate(
          id,
          (writer, tx, now) => writer.unacknowledge(
            tx,
            id,
            expectedVersion: expected,
            actor: OperatorActor(actor),
            now: now,
          ),
        );
      }

      Future<List<Map<String, dynamic>>> operatorEntries(int id) => h.rows(
        '''SELECT entity_version, change_kind, actor_kind, actor_ref, occurred_at
FROM activity WHERE entity_kind = 'incident' AND entity_id = @id
  AND actor_kind = 'operator' ORDER BY id''',
        {'id': id},
      );

      test('ownership_transfers_and_both_actions_are_kept', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        expect(await acknowledge(id, 'actor-a'), OperatorOutcome.applied);
        expect(await acknowledge(id, 'actor-b'), OperatorOutcome.applied);
        final incident = await h.incident(id);
        expect(incident['owner_ref'], 'actor-b');
        expect(incident['acknowledged_by'], 'actor-b');
        expect(incident['acknowledged_at'], isNotNull);
        expect(incident['status'], 'open');
        final entries = await operatorEntries(id);
        expect(
          [
            for (final e in entries)
              (e['entity_version'], e['change_kind'], e['actor_ref']),
          ],
          [(2, 'acknowledged', 'actor-a'), (3, 'acknowledged', 'actor-b')],
        );
        final times = [for (final e in entries) e['occurred_at'] as DateTime];
        expect(times.first.isBefore(times.last), isTrue);
      });

      test('acknowledging_a_closed_incident_is_refused', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        await acknowledge(id, 'actor-a');
        await h.close(id);
        final before = await h.incident(id);
        final entries = await h.entries(id);
        // Each refusal reads the incident row and writes nothing.
        await expectLater(
          acknowledge(id, 'actor-b'),
          _refused('incident_closed'),
        );
        expect(h.operation!.last, 1);
        await expectLater(
          unacknowledge(id, 'actor-b'),
          _refused('incident_closed'),
        );
        expect(h.operation!.last, 1);
        await expectLater(
          acknowledge(id, 'actor-b', version: 1),
          _refused('incident_closed'),
        );
        expect(h.operation!.last, 1);
        final after = await h.incident(id);
        expect(after['version'], before['version']);
        expect(after['owner_ref'], 'actor-a');
        expect(await h.entries(id), entries);
      });

      test('a_reopen_keeps_the_owner', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        await acknowledge(id, 'actor-a');
        await h.clear('x', t: 10);
        expect(await h.status(id), 'resolved');
        await h.fire('y', t: 20);
        final incident = await h.incident(id);
        expect(incident['status'], 'open');
        expect(incident['owner_ref'], 'actor-a');
        expect(await h.incidentIds(), [id]);
      });

      test('a_stale_version_is_refused', () async {
        await h.fire('x', t: 0);
        await h.fire('y', t: 1);
        await h.fire('z', t: 2);
        final id = (await h.incidentIds()).single;
        expect((await h.incident(id))['version'], 3);
        await h.fire('w', t: 3);
        expect((await h.incident(id))['version'], 4);
        final entries = await h.entries(id);
        await expectLater(h.close(id, version: 3), _refused('stale_version'));
        // The refusal reads the incident row and writes nothing.
        expect(h.operation!.last, 1);
        expect(await h.entries(id), entries);
        final incident = await h.incident(id);
        expect(incident['status'], 'open');
        expect(incident['version'], 4);
        expect(incident['admission_open'], isTrue);
      });

      test('the_current_version_is_accepted', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        final version = (await h.incident(id))['version'] as int;
        await acknowledge(id, 'actor-a', version: version);
        final incident = await h.incident(id);
        expect(incident['owner_ref'], 'actor-a');
        expect(incident['version'], version + 1);
        final before = await h.entries(id);
        await unacknowledge(id, 'actor-b');
        final cleared = await h.incident(id);
        expect(cleared['owner_ref'], isNull);
        expect(cleared['acknowledged_by'], isNull);
        expect(cleared['acknowledged_at'], isNull);
        expect(cleared['version'], version + 2);
        expect(cleared['status'], 'open');
        expect(await h.entries(id), [
          ...before,
          (version + 2, 'unacknowledged', 'operator', 'actor-b', null, null),
        ]);
      });

      test('cor7_close_while_alerts_still_fire', () async {
        await h.fire('x', t: 0);
        await h.fire('y', t: 1);
        final id = (await h.incidentIds()).single;
        await h.close(id);
        await h.fire('y', t: 2, severity: EventSeverity.critical);
        final incident = await h.incident(id);
        expect(incident['status'], 'closed');
        expect(incident['active_members'], 2);
        expect(incident['current_severity'], 'critical');
        expect(await h.activeIn('x'), [id]);
        expect(await h.activeIn('y'), [id]);
        expect(await h.incidentIds(), [id]);
      });

      test('closing_a_closed_incident_changes_nothing', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        final seen = (await h.incident(id))['version'] as int;
        expect(await h.close(id, version: seen), OperatorOutcome.applied);
        final version = (await h.incident(id))['version'] as int;
        final entries = await h.entries(id);
        expect(entries.last, (
          version,
          'closed',
          'operator',
          'operator-a',
          null,
          null,
        ));
        expect(await h.close(id), OperatorOutcome.alreadyClosed);
        expect(await h.close(id, version: seen), OperatorOutcome.alreadyClosed);
        expect((await h.incident(id))['version'], version);
        expect(await h.entries(id), entries);
        expect(
          (await h.ledger(id)).where((e) => e.$2 == 'closed'),
          hasLength(1),
        );
      });

      test('an_operator_action_names_its_actor', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        await acknowledge(id, 'actor-a');
        await h.close(id, actor: 'actor-b');
        final entries = await h.rows(
          '''SELECT change_kind, actor_kind, actor_ref,
cause_event_id, cause_raw_id FROM activity
WHERE entity_kind = 'incident' AND entity_id = @id AND entity_version > 1
ORDER BY id''',
          {'id': id},
        );
        expect(
          [
            for (final e in entries)
              (e['change_kind'], e['actor_kind'], e['actor_ref']),
          ],
          [
            ('acknowledged', 'operator', 'actor-a'),
            ('closed', 'operator', 'actor-b'),
          ],
        );
        for (final entry in entries) {
          expect(entry['cause_event_id'], isNull);
          expect(entry['cause_raw_id'], isNull);
        }
        expect((await h.incident(id))['closed_by'], 'actor-b');
      });

      test('an_operator_action_without_an_actor_is_refused', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        final before = await h.incident(id);
        // Each refusal comes before the action's first statement.
        await expectLater(acknowledge(id, ''), _refused('actor_required'));
        expect(h.operation!.last, 0);
        await expectLater(unacknowledge(id, ''), _refused('actor_required'));
        expect(h.operation!.last, 0);
        await expectLater(h.close(id, actor: ''), _refused('actor_required'));
        expect(h.operation!.last, 0);
        expect(await h.ledger(id), [(1, 'opened')]);
        final after = await h.incident(id);
        expect(after['version'], before['version']);
        expect(after['status'], 'open');
        expect(after['owner_ref'], isNull);
      });

      test('an_unknown_incident_is_not_found', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        final missing = id + 1000;
        await expectLater(
          h.operate(
            missing,
            (writer, tx, now) => writer.acknowledge(
              tx,
              missing,
              expectedVersion: 1,
              actor: const OperatorActor('actor-a'),
              now: now,
            ),
          ),
          _refused('not_found'),
        );
        // The group lookup finds no row; no lock is taken and the action
        // never runs.
        expect(h.operation!.total, 1);
        expect(h.operation!.last, isNull);
        // A writer that holds an existing incident's group lock still
        // refuses an unknown incident.
        await expectLater(
          h.operate(
            id,
            (writer, tx, now) => writer.acknowledge(
              tx,
              missing,
              expectedVersion: 1,
              actor: const OperatorActor('actor-a'),
              now: now,
            ),
          ),
          _refused('not_found'),
        );
        expect(h.operation!.last, 1);
        expect(await h.entries(id), hasLength(1));
      });

      test('an_incident_outside_the_lock_set_is_refused', () async {
        await h.fire('x', t: 0, labels: {'grp': 'g1'});
        await h.fire('y', t: 1, labels: {'grp': 'g2'});
        final [a, b] = await h.incidentIds();
        final before = await h.incident(b);
        final entries = await h.entries(b);
        await expectLater(
          h.operate(
            a,
            (writer, tx, now) => writer.acknowledge(
              tx,
              b,
              expectedVersion: before['version'] as int,
              actor: const OperatorActor('actor-a'),
              now: now,
            ),
          ),
          _refused('group_not_locked'),
        );
        // The refusal reads B's row and writes nothing.
        expect(h.operation!.last, 1);
        final after = await h.incident(b);
        expect(after['version'], before['version']);
        expect(after['owner_ref'], isNull);
        expect(await h.entries(b), entries);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
