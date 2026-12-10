@Timeout(Duration(minutes: 5))
library;

import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';

void main() {
  withServerpod(
    'incident re-fire after close',
    (builder, _) {
      late IncidentHarness h;

      setUp(() async {
        final session = builder.build();
        await IncidentHarness.reset(session);
        h = IncidentHarness(session);
      });

      tearDown(() async => h.expectCountersMatch());

      const labels = {'grp': 'g1', 'alt': 'z'};

      test('cor7_a_re_fire_after_close_starts_a_linked_incident', () async {
        await h.fire('x', t: 0);
        final a = (await h.incidentIds()).single;
        await h.close(a);
        await h.clear('x', t: 1);
        await h.fire('x', t: 2);
        final [_, b] = await h.incidentIds();
        expect(await h.status(b), 'open');
        expect(await h.activeIn('x'), [b]);
        expect(await h.links(), [(a, b, 'closed')]);
        expect(await h.status(a), 'closed');
      });

      test('a_re_fire_after_close_joins_an_admitting_successor', () async {
        await h.fire('x', t: 0);
        final a = (await h.incidentIds()).single;
        await h.close(a);
        await h.fire('y', t: 1);
        final [_, b] = await h.incidentIds();
        await h.clear('x', t: 2);
        await h.fire('x', t: 3);
        expect(await h.activeIn('x'), [b]);
        expect(await h.links(), [(a, b, 'closed')]);
        expect(await h.status(a), 'closed');
        expect(await h.incidentIds(), [a, b]);
      });

      test('a_re_fire_after_close_keeps_an_existing_cap_link', () async {
        h.publish([incidentRule('r', cap: 300)]);
        await h.fire('x', t: 0);
        final a = (await h.incidentIds()).single;
        await h.fire('y', t: 400);
        final [_, b] = await h.incidentIds();
        expect(await h.links(), [(a, b, 'cap')]);
        await h.close(a);
        await h.clear('x', t: 410);
        expect((await h.membership(a, 'x'))!['left_after_close'], isTrue);
        final result = await h.fire('x', t: 420);
        expect(result.joined, 1);
        expect(await h.activeIn('x'), [b]);
        expect(await h.links(), [(a, b, 'cap')]);
        expect(await h.status(a), 'closed');
      });

      test(
        'a_re_fire_after_close_reopens_a_successor_resolved_under_another_key',
        () async {
          await h.fire('x', t: 0, labels: labels);
          final a = (await h.incidentIds()).single;
          await h.close(a);
          h.publish([
            incidentRule('r', keys: ['alt']),
          ]);
          await h.fire('y', t: 1, labels: labels);
          final [_, b] = await h.incidentIds();
          await h.clear('y', t: 2);
          expect(await h.status(b), 'resolved');
          // B is in another group, so no succession link joins A to it.
          expect(await h.links(), isEmpty);
          await h.clear('x', t: 3);
          final result = await h.fire('x', t: 4, labels: labels);
          expect(result.reopened, 1);
          expect(await h.status(b), 'open');
          expect(await h.activeIn('x'), [b]);
          expect(await h.links(), [(a, b, 'closed')]);
          expect(await h.status(a), 'closed');
          expect(await h.incidentIds(), [a, b]);
        },
      );

      test(
        'a_re_fire_after_close_reopens_a_recently_resolved_successor',
        () async {
          await h.fire('x', t: 0);
          final a = (await h.incidentIds()).single;
          await h.close(a);
          await h.fire('y', t: 1);
          final [_, b] = await h.incidentIds();
          await h.clear('y', t: 2);
          expect(await h.status(b), 'resolved');
          await h.clear('x', t: 3);
          final result = await h.fire('x', t: 4);
          expect(result.reopened, 1);
          expect(await h.status(b), 'open');
          expect(await h.activeIn('x'), [b]);
          expect(await h.links(), [(a, b, 'closed')]);
          expect(await h.status(a), 'closed');
        },
      );

      test(
        'a_former_member_s_own_open_incident_wins_over_the_closed_incident_s_rule',
        () async {
          h.publish([incidentRule('r', cap: 60, reopen: 3600)]);
          await h.fire('x', t: 0, labels: labels);
          await h.fire('y', t: 1, labels: labels);
          final a = (await h.incidentIds()).single;
          await h.clear('x', t: 2);
          await h.clear('y', t: 3);
          final resolved = await h.incident(a);
          expect(resolved['status'], 'resolved');
          expect(resolved['admission_open'], isTrue);
          h.publish([
            incidentRule('r', keys: ['alt'], cap: 60, reopen: 3600),
          ]);
          await h.fire('x', t: 10, labels: labels);
          final b = (await h.incidentIds()).last;
          await h.close(b);
          await h.clear('x', t: 20);
          h.publish([incidentRule('r', cap: 60, reopen: 3600)]);
          await h.fire('y', t: 100, labels: labels);
          expect(await h.status(a), 'open');
          final result = await h.fire('x', t: 200, labels: labels);
          expect(result.rejoined, 1);
          expect(result.opened, 0);
          final row = (await h.membership(a, 'x'))!;
          expect(row['active'], isTrue);
          expect(row['first_joined_seconds'], at(0).seconds);
          final incident = await h.incident(a);
          expect(incident['admission_open'], isTrue);
          expect(await h.links(), [(b, a, 'closed')]);
          expect(await h.incidentIds(), [a, b]);
          // The rejoin made A, not the closed B, X's latest membership: under
          // B's grouping again, X's next firing still rejoins A while Y keeps
          // it open.
          await h.clear('x', t: 210);
          expect(await h.status(a), 'open');
          h.publish([
            incidentRule('r', keys: ['alt'], cap: 60, reopen: 3600),
          ]);
          final again = await h.fire('x', t: 220, labels: labels);
          expect(again.rejoined, 1);
          expect(again.opened, 0);
          expect(await h.activeIn('x'), [a]);
          expect(await h.incidentIds(), [a, b]);
        },
      );

      test(
        'the_closed_link_is_still_owed_after_the_rule_is_removed_and_restored',
        () async {
          // R comes back with another group key, so plain succession inside
          // A's group cannot supply the link.
          await h.fire('x', t: 0, labels: labels);
          final a = (await h.incidentIds()).single;
          await h.close(a);
          await h.clear('x', t: 1);
          h.publish([
            incidentRule(
              'other',
              when: {'field': 'labels.missing', 'op': 'exists'},
            ),
          ]);
          await h.fire('x', t: 2, labels: labels);
          await h.clear('x', t: 3);
          expect(await h.incidentIds(), [a]);
          expect(await h.links(), isEmpty);
          h.publish([
            incidentRule('r', keys: ['alt']),
          ]);
          await h.fire('x', t: 4, labels: labels);
          final [_, b] = await h.incidentIds();
          expect(await h.activeIn('x'), [b]);
          final digests = [
            for (final id in [a, b]) (await h.incident(id))['group_digest'],
          ];
          expect(digests.first, isNot(digests.last));
          expect(await h.links(), [(a, b, 'closed')]);
        },
      );

      test(
        'a_member_that_cleared_before_the_close_gets_no_closed_link',
        () async {
          await h.fire('x', t: 0, labels: labels);
          await h.fire('y', t: 1, labels: labels);
          final a = (await h.incidentIds()).single;
          await h.clear('x', t: 2);
          await h.close(a);
          expect((await h.membership(a, 'x'))!['left_after_close'], isFalse);
          h.publish([
            incidentRule('r', keys: ['alt']),
          ]);
          await h.fire('x', t: 3, labels: labels);
          final [_, c] = await h.incidentIds();
          expect(await h.activeIn('x'), [c]);
          expect(await h.links(), isEmpty);
        },
      );

      test(
        'a_cleared_before_close_member_keeps_the_normal_succession_link',
        () async {
          await h.fire('x', t: 0);
          await h.fire('y', t: 1);
          final a = (await h.incidentIds()).single;
          await h.clear('x', t: 2);
          await h.close(a);
          await h.fire('x', t: 3);
          final [_, b] = await h.incidentIds();
          expect(await h.activeIn('x'), [b]);
          expect(await h.links(), [(a, b, 'closed')]);
        },
      );

      test('a_re_fire_after_close_under_a_changed_group_key', () async {
        await h.fire('x', t: 0, labels: labels);
        final a = (await h.incidentIds()).single;
        await h.close(a);
        h.publish([
          incidentRule('r', keys: ['alt']),
        ]);
        await h.clear('x', t: 1);
        await h.fire('x', t: 2, labels: labels);
        final [_, c] = await h.incidentIds();
        expect(await h.activeIn('x'), [c]);
        expect(await h.links(), [(a, c, 'closed')]);
        expect(await h.status(a), 'closed');
        expect(
          (await h.incident(c))['group_digest'],
          isNot((await h.incident(a))['group_digest']),
        );
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
