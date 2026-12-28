@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/team_fixture.dart';

void main() {
  withServerpod(
    'incident admission',
    (builder, _) {
      late IncidentHarness h;

      setUp(() async {
        final session = builder.build();
        await IncidentHarness.reset(session);
        h = IncidentHarness(session);
      });

      tearDown(() async => h.expectCountersMatch());

      const alt = {'grp': 'g1', 'alt': 'z'};

      test('cor5_uncapped_group_keeps_one_incident', () async {
        await h.fire('x', t: 0);
        await h.fire('y', t: 1000);
        await h.clear('y', t: 2000);
        await h.fire('z', t: 100000);
        await h.fire('w', t: 10000000);
        final id = (await h.incidentIds()).single;
        for (final name in ['x', 'z', 'w']) {
          expect(await h.activeIn(name), [id]);
        }
        expect((await h.membership(id, 'y'))!['active'], isFalse);
      });

      test('a_repeated_firing_observation_changes_no_membership', () async {
        h.publish([
          incidentRule(
            'r1',
            unit: 'distinct_hosts',
            count: 5,
            hostField: 'labels.host',
          ),
        ]);
        await h.fire('x', t: 0, labels: {'grp': 'g1', 'host': 'a'});
        final id = (await h.incidentIds()).single;
        final before = await h.incident(id);
        final hostBefore = (await h.membership(id, 'x'))!['host_key'];
        await h.fire('x', t: 1, labels: {'grp': 'g1', 'host': 'b'});
        final after = await h.incident(id);
        expect(await h.incidentIds(), [id]);
        expect(await h.activeIn('x'), [id]);
        expect(
          after['observation_count'],
          (before['observation_count'] as int) + 1,
        );
        expect(after['distinct_hosts'], 1);
        final hostAfter = (await h.membership(id, 'x'))!['host_key'];
        expect(hostAfter, allOf(isNotNull, isNot(hostBefore)));
        expect(after['version'], before['version']);
        expect(await h.ledger(id), [(1, 'opened')]);
      });

      test('a_repeat_that_causes_the_first_crossing', () async {
        h.publish([incidentRule('r', unit: 'observations', count: 3)]);
        await h.fire('x', t: 0);
        final id = (await h.incidentIds()).single;
        await h.fire('x', t: 1);
        var incident = await h.incident(id);
        expect(incident['observation_count'], 2);
        expect(incident['version'], 1);
        expect(incident['crossed_version'], isNull);
        expect(await h.ledger(id), [(1, 'opened')]);
        final result = await h.fire('x', t: 2);
        incident = await h.incident(id);
        expect(result.crossed, 1);
        expect(incident['observation_count'], 3);
        expect(incident['version'], 2);
        expect(incident['crossed_version'], 2);
        expect(await h.ledger(id), [(1, 'opened'), (2, 'threshold_crossed')]);
      });

      test('a_repeat_that_newly_matches_a_second_rule', () async {
        h.publish([incidentRule('r1')]);
        await h.fire('x', t: 0);
        final r1 = (await h.incidentsOf('r1')).single;
        h.publish([incidentRule('r1'), incidentRule('r2')]);
        final result = await h.fire('x', t: 1);
        expect(result.opened, 1);
        expect(await h.incidentsOf('r1'), [r1]);
        final r2 = (await h.incidentsOf('r2')).single;
        expect(await h.activeIn('x'), [r1, r2]);
        expect(await h.ledger(r2), [(1, 'opened')]);
        expect(await h.ledger(r1), [(1, 'opened')]);
      });

      test('a_rule_edit_leaves_active_members_in_place', () async {
        await h.fire('x', t: 0, labels: alt);
        final a = (await h.incidentIds()).single;
        h.publish([
          incidentRule('r', keys: ['alt']),
        ]);
        await h.fire('x', t: 1, labels: alt);
        expect(await h.incidentIds(), [a]);
        expect(await h.activeIn('x'), [a]);
      });

      test('rejoin_after_a_rule_edit_changed_the_key', () async {
        await h.fire('x', t: 0, labels: alt);
        await h.fire('y', t: 1, labels: alt);
        final a = (await h.incidentIds()).single;
        await h.clear('x', t: 2);
        h.publish([
          incidentRule('r', keys: ['alt']),
        ]);
        await h.fire('w', t: 3, labels: alt);
        final c = (await h.incidentIds()).last;
        expect(c, isNot(a));
        final result = await h.fire('x', t: 4, labels: alt);
        expect(result.rejoined, 1);
        expect(await h.activeIn('x'), [a]);
        expect(await h.membership(c, 'x'), isNull);
        expect(await h.incidentIds(), [a, c]);
        expect((await h.ledger(a)).last.$2, 'member_rejoined');
      });

      test('a_removed_rule_does_not_reactivate_a_former_member', () async {
        await h.fire('x', t: 0);
        await h.fire('y', t: 1);
        final a = (await h.incidentIds()).single;
        await h.clear('x', t: 2);
        h.publish([
          incidentRule(
            'other',
            when: {'field': 'labels.missing', 'op': 'exists'},
          ),
        ]);
        await h.fire('x', t: 3);
        expect((await h.membership(a, 'x'))!['active'], isFalse);
        expect(await h.activeIn('x'), isEmpty);
        expect(await h.incidentIds(), [a]);
      });

      test('AS7 Edit while admitting', () async {
        final p = IncidentPipeline(h.session);
        await teamPeople(p.session, ['red', 'blue']);
        var second = 0;
        for (final (name, before, after) in [
          ('change', 'red', 'blue'),
          ('loss', 'red', null),
          ('gain', null, 'red'),
        ]) {
          Fields alert(String alert, {bool clear = false}) =>
              problem(alert, second, clear: clear, labels: {'grp': name});
          Future<void> pin(String? team, String first) async {
            await p.publish([incidentRule('r', count: 3, team: team)]);
            await p.seed([alert(first)], at: ++second);
          }

          await pin(before, 'x');
          final opening = p.pin;
          await pin(after, 'y');
          expect(await p.worker().processOne(), isTrue);
          expect(await p.worker().processOne(), isTrue);
          final id = (await h.incidentIds()).last;
          Future<void> keeps(String status, int active, bool crossed) async {
            expect((await h.incidentIds()).last, id);
            final row = await h.incident(id);
            expect(
              [
                row['snapshot_id'],
                row['team_id'],
                row['status'],
                row['active_members'],
                row['crossed_version'] != null,
              ],
              [opening, before, status, active, crossed],
              reason: name,
            );
          }

          Future<void> step(List<String> names, {bool clear = false}) async {
            second++;
            await p.commit([
              for (final name in names) alert(name, clear: clear),
            ], at: second);
          }

          await keeps('open', 2, false);
          await step(['y'], clear: true);
          await step(['y']);
          await keeps('open', 2, false);
          await step(['z']);
          await keeps('open', 3, true);
          await step(['x', 'y', 'z'], clear: true);
          await keeps('resolved', 0, true);
        }
        expect(await h.incidentIds(), hasLength(3));
      });

      test('a_nul_in_a_grouping_value_opens_its_incident', () async {
        await h.fire('x', t: 0, labels: {'grp': 'a\u0000b'});
        await h.fire('y', t: 1, labels: {'grp': 'a%00b'});
        await h.fire('w', t: 2, labels: {'grp': 'a\u0000b'});
        final [a, b] = await h.incidentIds();
        expect(await h.activeIn('x'), [a]);
        expect(await h.activeIn('w'), [a]);
        expect(await h.activeIn('y'), [b]);
        final first = await h.incident(a);
        final second = await h.incident(b);
        expect(first['group_digest'], isNot(second['group_digest']));
        expect(first['lock_key'], isNot(second['lock_key']));
        final [part] = first['display_parts'] as List;
        expect((part as Map)['value'], 'a%00b');
      });

      test('rejoin_past_the_cap', () async {
        h.publish([incidentRule('r', cap: 300)]);
        await h.fire('x', t: 0);
        await h.fire('y', t: 10);
        final a = (await h.incidentIds()).single;
        await h.clear('x', t: 20);
        await h.fire('x', t: 600);
        expect(await h.activeIn('x'), [a]);
        expect(await h.incidentIds(), [a]);
        expect(await h.links(), isEmpty);
        expect((await h.incident(a))['admission_open'], isTrue);
      });

      test('rejoin_after_another_alert_ended_admission', () async {
        h.publish([incidentRule('r', cap: 300)]);
        await h.fire('x', t: 0);
        await h.fire('y', t: 10);
        final a = (await h.incidentIds()).single;
        await h.clear('x', t: 20);
        await h.fire('z', t: 600);
        final [_, b] = await h.incidentIds();
        expect(await h.activeIn('z'), [b]);
        expect((await h.incident(a))['admission_open'], isFalse);
        final result = await h.fire('x', t: 610);
        expect(result.rejoined, 1);
        expect(result.opened, 0);
        expect(await h.activeIn('x'), [a]);
        expect((await h.incident(a))['admission_open'], isFalse);
        expect(await h.status(a), 'open');
        expect(await h.incidentIds(), [a, b]);
        expect(await h.links(), [(a, b, 'cap')]);
        expect((await h.incident(a))['admission_end'], 'cap');
        // A close after the cap keeps the cap as the reason admission ended.
        await h.close(a);
        final closed = await h.incident(a);
        expect(closed['status'], 'closed');
        expect(closed['admission_open'], isFalse);
        expect(closed['admission_end'], 'cap');
      });

      test('a_new_alert_after_the_cap_does_not_rejoin', () async {
        h.publish([incidentRule('r', cap: 300)]);
        await h.fire('x', t: 0);
        final a = (await h.incidentIds()).single;
        await h.fire('z', t: 600);
        expect(await h.membership(a, 'z'), isNull);
        final b = (await h.incidentIds()).last;
        expect(b, isNot(a));
        expect(await h.activeIn('z'), [b]);
      });

      test(
        'a_former_member_reopens_past_the_cap_after_two_key_changes',
        () async {
          h.publish([incidentRule('r', cap: 60, reopen: 300)]);
          await h.fire('x', t: 0, labels: alt);
          final a = (await h.incidentIds()).single;
          await h.clear('x', t: 10);
          expect(await h.status(a), 'resolved');
          h.publish([
            incidentRule('r', keys: ['alt'], cap: 60, reopen: 300),
          ]);
          await h.fire('x', t: 20, labels: alt);
          final b = (await h.incidentIds()).last;
          expect(b, isNot(a));
          await h.clear('x', t: 30);
          h.publish([incidentRule('r', cap: 60, reopen: 300)]);
          final result = await h.fire('x', t: 100, labels: alt);
          expect(result.reopened, 1);
          expect(await h.status(a), 'open');
          final row = (await h.membership(a, 'x'))!;
          expect(row['active'], isTrue);
          expect(row['first_joined_seconds'], at(0).seconds);
          expect(row['last_joined_seconds'], at(100).seconds);
          expect(await h.incidentIds(), [a, b]);
          expect((await h.incident(a))['admission_open'], isTrue);
        },
      );

      test(
        'a_former_member_rejoins_an_admitting_incident_that_is_not_its_latest',
        () async {
          h.publish([incidentRule('r', reopen: 3600)]);
          await h.fire('x', t: 0, labels: alt);
          await h.fire('y', t: 1, labels: alt);
          final a = (await h.incidentIds()).single;
          await h.clear('x', t: 2);
          await h.clear('y', t: 3);
          expect(await h.status(a), 'resolved');
          h.publish([
            incidentRule('r', keys: ['alt'], reopen: 60),
          ]);
          await h.fire('x', t: 10, labels: alt);
          final b = (await h.incidentIds()).last;
          await h.clear('x', t: 20);
          expect(await h.status(b), 'resolved');
          h.publish([incidentRule('r', reopen: 3600)]);
          await h.fire('y', t: 200, labels: alt);
          expect(await h.status(a), 'open');
          final result = await h.fire('x', t: 210, labels: alt);
          expect(result.rejoined, 1);
          final row = (await h.membership(a, 'x'))!;
          expect(row['active'], isTrue);
          expect(row['first_joined_seconds'], at(0).seconds);
          expect(row['last_joined_seconds'], at(210).seconds);
          final rows = await h.rows(
            'SELECT count(*) AS n FROM incident_alerts WHERE incident_id = @a AND alert_id = @x',
            {'a': a, 'x': await h.alertId('x')},
          );
          expect(rows.single['n'], 1);
          expect(await h.activeIn('x'), [a]);
          final version = (await h.incident(a))['version'] as int;
          expect((await h.ledger(a)).last, (version, 'member_rejoined'));
        },
      );

      group('cap', () {
        setUp(() => h.publish([incidentRule('r', cap: 300)]));

        Future<(int, int)> capped() async {
          await h.fire('x', t: 0);
          await h.fire('x', t: 400);
          await h.fire('z', t: 400);
          final [a, b] = await h.incidentIds();
          return (a, b);
        }

        test('cor5_capped_incident_hands_new_alerts_to_a_successor', () async {
          final (a, b) = await capped();
          expect(await h.activeIn('x'), [a]);
          expect(await h.activeIn('z'), [b]);
          expect(await h.links(), [(a, b, 'cap')]);
          final first = await h.incident(a);
          expect(first['admission_open'], isFalse);
          expect(first['admission_end'], 'cap');
          expect(first['status'], 'open');
          expect(await h.status(b), 'open');
        });

        test(
          'admission_does_not_resume_for_an_earlier_observation_processed_late',
          () async {
            final (a, b) = await capped();
            await h.fire('w', t: 100);
            expect(await h.activeIn('w'), [b]);
            expect(await h.membership(a, 'w'), isNull);
            expect((await h.incident(a))['admission_open'], isFalse);
          },
        );

        test('cor5_each_incident_resolves_only_on_its_own_members', () async {
          final (a, b) = await capped();
          await h.fire('w', t: 410);
          await h.clear('z', t: 420);
          await h.clear('w', t: 430);
          expect(await h.status(b), 'resolved');
          expect(await h.status(a), 'open');
        });
      });

      group('reopen window', () {
        Future<int> resolvedAt(int t) async {
          await h.fire('x', t: 0);
          await h.clear('x', t: t);
          final a = (await h.incidentIds()).single;
          expect(await h.status(a), 'resolved');
          return a;
        }

        /// Fires [name] at [t] and checks that [a]'s ledger gains exactly
        /// [kinds], one version each, after its entries before the fire.
        Future<void> fireAndExpectLedger(
          int a,
          String name,
          int t,
          List<String> kinds,
        ) async {
          final before = await h.ledger(a);
          final version = (await h.incident(a))['version'] as int;
          expect(before.last.$1, version);
          await h.fire(name, t: t);
          expect(await h.ledger(a), [
            ...before,
            for (final (i, kind) in kinds.indexed) (version + i + 1, kind),
          ]);
          expect((await h.incident(a))['version'], version + kinds.length);
        }

        test('reopen_inside_the_window', () async {
          final a = await resolvedAt(10);
          await fireAndExpectLedger(a, 'y', 10 + 299, ['reopened']);
          expect(await h.incidentIds(), [a]);
          expect(await h.status(a), 'open');
          expect(await h.activeIn('y'), [a]);
          expect((await h.incident(a))['resolved_seconds'], isNull);
        });

        test('after_the_window_a_linked_incident_opens', () async {
          final a = await resolvedAt(10);
          await h.fire('y', t: 10 + 300);
          final [_, b] = await h.incidentIds();
          expect(await h.activeIn('y'), [b]);
          expect(await h.status(b), 'open');
          expect(await h.status(a), 'resolved');
          expect(await h.links(), [(a, b, 'resolved')]);
        });

        test(
          'an_observation_from_before_the_resolve_processed_late_reopens',
          () async {
            final a = await resolvedAt(3700);
            await fireAndExpectLedger(a, 'y', 3700 - 3600, ['reopened']);
            expect(await h.incidentIds(), [a]);
            expect(await h.status(a), 'open');
            expect(await h.activeIn('y'), [a]);
          },
        );

        test('the_window_is_the_one_stored_at_open', () async {
          h.publish([incidentRule('r', reopen: 0)]);
          final a = await resolvedAt(10);
          h.publish([incidentRule('r', reopen: 300)]);
          await h.fire('y', t: 20);
          final [_, b] = await h.incidentIds();
          expect(await h.status(a), 'resolved');
          expect(await h.activeIn('y'), [b]);
          expect(await h.links(), [(a, b, 'resolved')]);
          expect((await h.incident(b))['reopen_seconds'], 300);
          await h.clear('y', t: 30);
          h.publish([incidentRule('r', reopen: 0)]);
          await h.fire('z', t: 40);
          expect(await h.incidentIds(), [a, b]);
          expect(await h.status(b), 'open');
          expect(await h.activeIn('z'), [b]);
        });

        test('an_observation_at_the_exact_resolve_time_reopens', () async {
          final a = await resolvedAt(10);
          await fireAndExpectLedger(a, 'y', 10, ['reopened']);
          expect(await h.incidentIds(), [a]);
          expect(await h.status(a), 'open');
        });

        test('a_reopen_that_crosses_records_reopened_then_crossed', () async {
          h.publish([
            incidentRule('r', count: 2, unit: 'observations', reopen: 300),
          ]);
          final a = await resolvedAt(10);
          expect((await h.incident(a))['crossed_version'], isNull);
          await fireAndExpectLedger(a, 'y', 20, [
            'reopened',
            'threshold_crossed',
          ]);
          expect(await h.status(a), 'open');
          expect(await h.activeIn('y'), [a]);
        });

        test('a_cap_refusal_inside_the_window_ends_admission', () async {
          h.publish([incidentRule('r', cap: 300, reopen: 3600)]);
          await h.fire('x', t: 0);
          await h.clear('x', t: 100);
          final a = (await h.incidentIds()).single;
          final before = await h.incident(a);
          expect(before['status'], 'resolved');
          expect(before['admission_open'], isTrue);
          final result = await h.fire('z', t: 400);
          expect(result.reopened, 0);
          expect(result.opened, 1);
          final [_, b] = await h.incidentIds();
          final after = await h.incident(a);
          expect(after['status'], 'resolved');
          expect(after['admission_open'], isFalse);
          expect(after['version'], (before['version'] as int) + 1);
          expect((await h.ledger(a)).last, (
            (before['version'] as int) + 1,
            'admission_ended',
          ));
          expect(await h.membership(a, 'z'), isNull);
          expect(await h.activeIn('z'), [b]);
          expect(await h.links(), [(a, b, 'cap')]);
        });

        test(
          'an_incident_resolved_after_its_admission_ended_does_not_reopen',
          () async {
            h.publish([incidentRule('r', cap: 300)]);
            await h.fire('x', t: 0);
            await h.fire('z', t: 400);
            final [a, b] = await h.incidentIds();
            await h.clear('x', t: 500);
            expect(await h.status(a), 'resolved');
            await h.fire('w', t: 510);
            expect(await h.status(a), 'resolved');
            expect(await h.membership(a, 'w'), isNull);
            expect(await h.activeIn('w'), [b]);
          },
        );

        test('a_newer_admitting_incident_takes_a_late_alert', () async {
          final a = await resolvedAt(10);
          await h.fire('y', t: 10 + 301);
          final [_, b] = await h.incidentIds();
          await h.fire('z', t: 10 + 1);
          expect(await h.activeIn('z'), [b]);
          expect(await h.status(a), 'resolved');
          expect(await h.incidentIds(), [a, b]);
        });

        test('a_newer_closed_incident_stops_an_older_reopen', () async {
          final a = await resolvedAt(10);
          await h.fire('y', t: 10 + 301);
          final [_, b] = await h.incidentIds();
          expect(await h.close(b), OperatorOutcome.applied);
          // z falls inside A's window, but B is the group's latest incident
          // and it is closed, so only a new incident can take z.
          final result = await h.fire('z', t: 10 + 1);
          expect(result.reopened, 0);
          expect(await h.status(a), 'resolved');
          expect(result.opened, 1);
          expect(await h.status(b), 'closed');
          final [_, _, c] = await h.incidentIds();
          expect(await h.activeIn('z'), [c]);
          expect(await h.links(), [(a, b, 'resolved'), (b, c, 'closed')]);
        });

        test('a_window_of_zero_never_reopens', () async {
          h.publish([incidentRule('r', reopen: 0)]);
          final a = await resolvedAt(10);
          await h.fire('x', t: 10, nanos: 1);
          final [_, b] = await h.incidentIds();
          expect(await h.activeIn('x'), [b]);
          expect(await h.status(a), 'resolved');

          const g2 = {'grp': 'g2'};
          await h.fire('p', t: 0, labels: g2);
          await h.clear('p', t: 10);
          final c = (await h.incidentIds()).last;
          await h.fire('q', t: 5, labels: g2);
          final d = (await h.incidentIds()).last;
          expect(d, isNot(c));
          expect(await h.status(c), 'resolved');
          expect(await h.activeIn('q'), [d]);
          expect(await h.links(), [(a, b, 'resolved'), (c, d, 'resolved')]);
        });
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
