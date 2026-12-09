@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/incident/incident_input.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:correlia_server/src/state/alert_state_service.dart';
import 'package:correlia_server/src/state/transition.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';

void main() {
  withServerpod(
    'incident lifecycle',
    (builder, _) {
      late IncidentHarness h;

      setUp(() async {
        final session = builder.build();
        await IncidentHarness.reset(session);
        h = IncidentHarness(session);
      });

      tearDown(() async => h.expectCountersMatch());

      test('open_then_resolve_when_the_last_member_clears', () async {
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        expect(await h.status(id), 'open');
        await h.fire('y', t: 1);
        expect(await h.status(id), 'open');
        await h.clear('x', t: 2);
        expect(await h.status(id), 'open');
        await h.clear('y', t: 3);
        expect(await h.status(id), 'resolved');
        final incident = await h.incident(id);
        expect(incident['resolved_seconds'], at(3).seconds);
        expect(await h.ledger(id), [
          (1, 'opened'),
          (2, 'member_joined'),
          (3, 'member_left'),
          (4, 'resolved'),
        ]);
        expect(await h.incidentIds(), [id]);
      });

      test('closed_is_final', () async {
        await h.fire('x', t: 0);
        await h.fire('y', t: 1);
        final a = (await h.incidentIds()).single;
        expect(await h.close(a), OperatorOutcome.applied);
        await h.clear('x', t: 2);
        expect(await h.status(a), 'closed');
        await h.fire('x', t: 3);
        expect(await h.status(a), 'closed');
        await h.clear('y', t: 4);
        expect(await h.status(a), 'closed');
        expect((await h.membership(a, 'x'))!['active'], isFalse);
        final ids = await h.incidentIds();
        expect(ids, hasLength(2));
        expect(await h.activeIn('x'), [ids.last]);
        expect(
          (await h.ledger(a)).map((e) => e.$2),
          isNot(anyOf(contains('reopened'), contains('resolved'))),
        );
      });

      test('cor3_partial_recovery_shrinks_only_the_recovered_member', () async {
        // One host alert and two service alerts of the same host.
        const host = {'host': 'web-1'};
        await h.fire('host', t: 0, identity: host);
        await h.fire('svc-1', t: 1, identity: {...host, 'service': 'http'});
        await h.fire('svc-2', t: 2, identity: {...host, 'service': 'disk'});
        final id = (await h.incidentIds()).single;
        expect((await h.incident(id))['active_members'], 3);
        await h.clear('svc-1', t: 3, identity: {...host, 'service': 'http'});
        expect((await h.membership(id, 'svc-1'))!['active'], isFalse);
        expect((await h.membership(id, 'host'))!['active'], isTrue);
        expect((await h.membership(id, 'svc-2'))!['active'], isTrue);
        await h.clear('host', t: 4, identity: host);
        expect((await h.membership(id, 'host'))!['active'], isFalse);
        expect((await h.membership(id, 'svc-2'))!['active'], isTrue);
        final incident = await h.incident(id);
        expect(incident['status'], 'open');
        expect(incident['active_members'], 1);
      });

      test('cor3_members_beyond_a_display_limit_still_count', () async {
        const members = 150;
        await h.applyAll([
          for (var i = 0; i < members; i++) await h.firing('m$i', t: i),
        ]);
        final id = (await h.incidentIds()).single;
        expect((await h.incident(id))['active_members'], members);
        await h.applyAll([
          for (var i = 1; i < members; i++)
            await h.clearing('m$i', t: members + i),
        ]);
        final incident = await h.incident(id);
        expect(incident['active_members'], 1);
        expect(incident['status'], 'open');
        await h.clear('m0', t: 2 * members);
        expect(await h.status(id), 'resolved');
      });

      test('id1_delimiter_bearing_tuples_open_two_incidents', () async {
        h.publish([
          incidentRule('r', keys: ['host', 'service']),
        ]);
        await h.fire(
          'x',
          t: 0,
          labels: {'host': 'a|service=b', 'service': 'c'},
        );
        await h.fire(
          'y',
          t: 1,
          labels: {'host': 'a', 'service': 'b|service=c'},
        );
        final ids = await h.incidentIds();
        expect(ids, hasLength(2));
        final digests = {
          for (final id in ids) (await h.incident(id))['group_digest'],
        };
        expect(digests, hasLength(2));
        expect(await h.activeIn('x'), [ids.first]);
        expect(await h.activeIn('y'), [ids.last]);
      });

      test('a_resolve_keeps_the_marker', () async {
        await h.fire('x', t: 0);
        await h.clear('x', t: 10);
        final a = (await h.incidentIds()).single;
        var incident = await h.incident(a);
        expect(incident['status'], 'resolved');
        expect(incident['admission_open'], isTrue);
        expect(incident['admission_end'], isNull);
        // Past the window, a new alert opens a second admitting incident of
        // the same group: the resolved one admits nothing and the partial
        // unique index ignores it.
        await h.fire('y', t: 400);
        final ids = await h.incidentIds();
        expect(ids, hasLength(2));
        expect(await h.activeIn('y'), [ids.last]);
        incident = await h.incident(a);
        expect(incident['status'], 'resolved');
        expect(incident['admission_open'], isTrue);
        expect((await h.incident(ids.last))['admission_open'], isTrue);
      });

      test('a_close_clears_the_marker', () async {
        await h.fire('x', t: 0);
        await h.clear('x', t: 10);
        final a = (await h.incidentIds()).single;
        expect((await h.incident(a))['admission_open'], isTrue);
        await h.close(a);
        var incident = await h.incident(a);
        expect(incident['admission_open'], isFalse);
        expect(incident['admission_end'], 'close');
        await h.fire('y', t: 20);
        incident = await h.incident(a);
        expect(incident['status'], 'closed');
        expect(incident['admission_open'], isFalse);
        expect(await h.activeIn('y'), isNot(contains(a)));
      });

      test('a_duplicate_observation_adds_nothing', () async {
        // The alert writer classifies each delivery, and the production
        // filter decides which outcomes reach the incident writer.
        final service = AlertStateService(
          h.session,
          skewAllowance: const Duration(minutes: 5),
          beforeQuery: () async {},
        );
        final event = h.event('dup', at: at(0));
        Future<StreamOutcome> deliver({required bool duplicate}) async {
          final decisions = await h.session.db.transaction(
            (tx) => service.apply(
              tx,
              [StateInput(event, duplicate: duplicate)],
              rawId: '00000000-0000-4000-9000-000000000001',
              now: h.now,
            ),
          );
          final outcome = decisions[event]!.outcome;
          if (reachesIncidentWriter(outcome)) {
            final rows = await h.rows(
              'SELECT id FROM alerts WHERE fingerprint = @f',
              {'f': event.fingerprint},
            );
            await h.apply(
              AlertFired(
                rows.single['id'] as int,
                event,
                '00000000-0000-4000-9000-000000000001',
                candidates: await h.candidates(event),
              ),
            );
          }
          return outcome;
        }

        expect(await deliver(duplicate: false), StreamOutcome.applied);
        final id = (await h.incidentIds()).single;
        final before = await h.incident(id);
        expect(
          await deliver(duplicate: true),
          StreamOutcome.duplicateObservation,
        );
        final after = await h.incident(id);
        expect(after['observation_count'], before['observation_count']);
        expect(after['active_members'], before['active_members']);
        expect(after['version'], before['version']);
        expect(await h.ledger(id), [(1, 'opened')]);
      });

      test('recovery_stale_and_duplicate_add_no_observation', () async {
        h.publish([incidentRule('r', unit: 'observations', count: 10)]);
        final service = AlertStateService(
          h.session,
          skewAllowance: const Duration(minutes: 5),
          beforeQuery: () async {},
        );
        var raw = 0;
        // Delivers [event] through the alert writer, and on to the incident
        // writer only when the production filter lets its outcome through.
        Future<StreamOutcome> deliver(
          CanonicalEvent event, {
          bool duplicate = false,
        }) async {
          final rawId =
              '00000000-0000-4000-9000-${(++raw).toString().padLeft(12, '0')}';
          final decisions = await h.session.db.transaction(
            (tx) => service.apply(
              tx,
              [StateInput(event, duplicate: duplicate)],
              rawId: rawId,
              now: h.now,
            ),
          );
          final outcome = decisions[event]!.outcome;
          if (reachesIncidentWriter(outcome)) {
            final rows = await h.rows(
              'SELECT id FROM alerts WHERE fingerprint = @f',
              {'f': event.fingerprint},
            );
            final alertId = rows.single['id'] as int;
            await h.apply(
              event.status == EventStatus.firing
                  ? AlertFired(
                      alertId,
                      event,
                      rawId,
                      candidates: await h.candidates(event),
                    )
                  : AlertCleared(alertId, event, rawId),
            );
          }
          return outcome;
        }

        final first = h.event('x', at: at(10));
        expect(await deliver(first), StreamOutcome.applied);
        final id = (await h.incidentIds()).single;
        final opened = await h.incident(id);
        expect(opened['observation_count'], 1);
        expect(
          await deliver(first, duplicate: true),
          StreamOutcome.duplicateObservation,
        );
        expect(
          await deliver(h.event('x', at: at(5))),
          StreamOutcome.stale,
        );
        expect(await h.incident(id), opened);
        final cleared = await deliver(
          h.event('x', at: at(20), status: EventStatus.resolved),
        );
        expect(cleared, StreamOutcome.applied);
        final resolved = await h.incident(id);
        expect(resolved['status'], 'resolved');
        expect(resolved['active_members'], 0);
        expect(resolved['observation_count'], 1);
        expect(await h.ledger(id), [(1, 'opened'), (2, 'resolved')]);
      });

      test('a_rolled_back_count_is_counted_once_on_retry', () async {
        h.publish([incidentRule('r', unit: 'observations', count: 10)]);
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        expect((await h.incident(id))['observation_count'], 1);
        final repeat = await h.firing('x', t: 1);
        await expectLater(
          h.applyAll(
            [repeat],
            beforeCommit: (_, _) async => throw StateError('rolled back'),
          ),
          throwsStateError,
        );
        expect((await h.incident(id))['observation_count'], 1);
        await h.apply(repeat);
        expect((await h.incident(id))['observation_count'], 2);
      });

      test('cor4_one_recovery_resolves_several_incidents', () async {
        h.publish([
          incidentRule('r1'),
          incidentRule('r2'),
          incidentRule('r3', keys: ['site']),
        ]);
        await h.fire('x', t: 0, labels: {'grp': 'g1', 'site': 's'});
        await h.fire('y', t: 1, labels: {'grp': 'g2', 'site': 's'});
        final r1 = (await h.incidentsOf('r1')).first;
        final r2 = (await h.incidentsOf('r2')).first;
        final r3 = (await h.incidentsOf('r3')).single;
        final result = await h.clear('x', t: 2);
        expect(result.shrunk, 3);
        expect(result.resolved, 2);
        expect(await h.status(r1), 'resolved');
        expect(await h.status(r2), 'resolved');
        expect(await h.status(r3), 'open');
      });

      test(
        'a_clear_for_an_alert_with_no_membership_changes_nothing',
        () async {
          await h.fire('x', t: 0);
          final id = (await h.incidentIds()).single;
          final before = await h.incident(id);
          final result = await h.clear('z', t: 1);
          expect(result.shrunk, 0);
          expect(result.resolved, 0);
          expect((await h.incident(id))['version'], before['version']);
          expect(await h.ledger(id), [(1, 'opened')]);
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
