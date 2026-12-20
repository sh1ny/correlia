@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/src/access/access_check.dart';
import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/db/sql_tx.dart';
import 'package:correlia_server/src/console/incident_member_reader.dart';
import 'package:correlia_server/src/console/incident_read_budget.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';

Matcher _fails(String code) => throwsA(
  isA<IncidentConsoleException>().having((e) => e.code, 'code', code),
);
Iterable<String> _ids(ConsoleIncidentMembers page) =>
    page.rows.map((r) => r.alertId);

void main() {
  withServerpod(
    'incident console members',
    (builder, _) {
      late Session session;
      late IncidentHarness h;
      late IncidentReadBudget budget;

      setUp(() async {
        session = builder.build();
        addTearDown(session.close);
        await IncidentHarness.reset(session);
        h = IncidentHarness(session)..publish([incidentRule('r', count: 1)]);
        budget = IncidentReadBudget(elapsedForTest: () => Duration.zero);
      });

      Future<int> seed(int n) async {
        await h.applyAll([
          for (var i = 0; i < n; i++) await h.firing('a$i', t: i ~/ 2),
        ]);
        return (await h.incidentIds()).single;
      }

      Future<ConsoleIncidentMembers> page(
        int id, {
        String? cursor,
        String? after,
        String? through,
        List<String>? exclude,
      }) => budget.run(
        session,
        (sql) => IncidentMemberReader(sql, ResourceScope.all).page(
          IncidentMemberRequest.parse(
            '$id',
            cursor: cursor,
            afterPlacement: after,
            throughPlacement: through,
            excludedIds: exclude,
          ),
        ),
      );

      Future<OperatorIncident> ref(int id) async =>
          (id: id, version: (await h.incident(id))['version'] as int);
      Future<MembershipActionResult> action(MembershipAction action) =>
          session.db.transaction(($tx) async {
            final tx = ServerpodSqlTx(session, $tx, timeoutInSeconds: 5);
            return IncidentWriter(
              session,
              beforeQuery: () async {},
            ).changeMembership(
              tx,
              action,
              actor: const OperatorActor('member-actions'),
              now: h.now,
            );
          });

      test('cf14_paging_returns_the_full_ordered_cohort_once', () async {
        final id = await seed(258);
        await h.clear('a0', t: 240);
        await h.fire('a0', t: 241);
        await h.clear('a1', t: 242);
        await action(SplitIncident(await ref(id), await h.alertId('a2')));
        await h.fire('a255', t: 243, severity: EventSeverity.critical);
        final a = await page(id);
        final b = await page(id, cursor: a.nextCursor!);
        final c = await page(id, cursor: b.nextCursor!);
        expect([a.rows.length, b.rows.length, c.rows.length], [50, 200, 8]);
        final expected = <String>[];
        for (final n in [
          255,
          0,
          ...List.generate(252, (i) => i + 3),
          256,
          257,
          1,
          2,
        ]) {
          expected.add('${await h.alertId('a$n')}');
        }
        expect([..._ids(a), ..._ids(b), ..._ids(c)], expected);
        final rejoined = a.rows[1];
        expect(rejoined.rejoined, true);
        expect(rejoined.firstJoined.isBefore(rejoined.lastJoined), true);
        expect(c.nextCursor, isNull);
        expect((c.total, c.firing, c.cohortTotal), (258, 256, 258));
      });

      test('cf15_ordering_change_invalidates_a_continuation', () async {
        final id = await seed(52);
        var first = await page(id);
        await h.fire('a51', t: 100, severity: EventSeverity.critical);
        await expectLater(
          page(id, cursor: first.nextCursor!),
          _fails('stale_member_page'),
        );
        final rebased = await page(id, through: first.throughPlacement);
        expect(rebased.rows.first.alertId, '${await h.alertId('a51')}');
        first = await page(id);
        await h.clear('a1', t: 101);
        await expectLater(
          page(id, cursor: first.nextCursor!),
          _fails('stale_member_page'),
        );
      });

      test('cf18_moves_keep_their_actual_destination_and_severity', () async {
        final source = await seed(3);
        await h.clear('a0', t: 4);
        final split = await action(
          SplitIncident(await ref(source), await h.alertId('a1')),
        );
        await h.fire('dest', t: 5, labels: {'grp': 'dest'});
        final dest = (await h.incidentIds()).last;
        await action(MergeIncidents(split.target, await ref(dest)));
        await h.fire('a1', t: 6, severity: EventSeverity.critical);
        final sourceMembers = (await page(source)).rows;
        final child = (await page(split.target.id)).rows.single;
        final original = sourceMembers.singleWhere(
          (r) => r.departure == 'split',
        );
        expect(original.departureIncidentId, '${split.target.id}');
        expect(original.severity, 'warning');
        expect(
          (child.departure, child.departureIncidentId, child.severity),
          ('merge', '$dest', 'warning'),
        );
        expect(
          sourceMembers
              .singleWhere((r) => r.departure == 'cleared')
              .departureIncidentId,
          isNull,
        );
      });

      test('cf19_old_ambiguous_history_is_not_reconstructed', () async {
        final id = await seed(3);
        final split = await action(
          SplitIncident(await ref(id), await h.alertId('a0')),
        );
        await session.db.unsafeExecute(
          'UPDATE incident_alerts SET departure_kind=NULL,departure_incident_id=NULL WHERE incident_id=@id AND NOT active',
          parameters: QueryParameters.named({'id': id}),
        );
        final rows = (await page(id)).rows;
        final old = rows.singleWhere((r) => !r.active);
        expect((old.departure, old.departureIncidentId), (null, null));
        expect(old.leftAt, isNotNull);
        expect((await page(split.target.id)).rows.single.active, true);
      });

      test('cf20_cross_rule_membership_and_link_visibility', () async {
        h.publish([
          incidentRule('a', count: 1),
          incidentRule('b', count: 1),
          incidentRule('hidden', count: 2),
        ]);
        await h.fire('x', t: 1);
        final byRule = {
          for (final row in await h.rows('SELECT id,rule_id FROM incidents'))
            row['rule_id'] as String: row['id'] as int,
        };
        await action(
          LinkIncidents(await ref(byRule['a']!), await ref(byRule['hidden']!)),
        );
        final read = await page(byRule['a']!);
        expect(read.rows.single.alsoIn, ['${byRule['b']}']);
        expect(read.related!.single.incidentId, '${byRule['hidden']}');
        expect(read.related!.single.crossed, false);
        await expectLater(page(byRule['hidden']!), _fails('not_found'));
        await expectLater(page(9001), _fails('not_found'));
      });

      test(
        'cf21_inactive_details_and_missing_evidence_never_change_writer_behavior',
        () async {
          final id = await seed(260);
          final locked = Completer<void>();
          final release = Completer<void>();
          final writer = builder.build();
          addTearDown(writer.close);
          final holding = writer.db.transaction((tx) async {
            await writer.db.unsafeQuery(
              'SELECT id FROM incidents WHERE id=@id FOR NO KEY UPDATE',
              parameters: QueryParameters.named({'id': id}),
              transaction: tx,
            );
            locked.complete();
            await release.future;
          });
          try {
            await Future.any([locked.future, holding]);
            final a = await page(id);
            await h.fire('independent', t: 300, labels: {'grp': 'separate'});
            final b = await page(id, cursor: a.nextCursor!);
            final c = await page(id, cursor: b.nextCursor!);
            expect({..._ids(a), ..._ids(b), ..._ids(c)}.length, 260);
            expect((c.total, c.firing), (260, 260));
          } finally {
            release.complete();
            await holding;
          }
          await h.expectCountersMatch();
          expect(
            (await h.rows(
              'SELECT active_members FROM incidents ORDER BY id',
            )).map((r) => r['active_members']),
            [260, 1],
          );
        },
      );

      test('cf22_stream_of_new_joins_leaves_existing_pages_usable', () async {
        final id = await seed(451);
        final a = await page(id);
        await h.fire('new0', t: 300, severity: EventSeverity.critical);
        final b = await page(id, cursor: a.nextCursor!);
        await h.fire('new1', t: 301, severity: EventSeverity.critical);
        final c = await page(id, cursor: b.nextCursor!);
        await h.fire('new2', t: 302, severity: EventSeverity.critical);
        final d = await page(id, cursor: c.nextCursor!);
        final arrived = <String>[
          for (var i = 0; i < 3; i++) '${await h.alertId('new$i')}',
        ];
        final shown = [..._ids(a), ..._ids(b), ..._ids(c), ..._ids(d)];
        expect(shown.toSet().length, 451);
        expect(shown.where(arrived.contains), isEmpty);
        expect((d.total, d.cohortTotal, d.nextCursor), (454, 451, null));
        final accepted = await page(id, after: a.throughPlacement);
        expect(_ids(accepted), arrived);
      });

      test('cf23_an_upgraded_member_retains_its_cohort', () async {
        final id = await seed(55);
        await h.clear('a2', t: 100);
        await session.db.unsafeExecute(
          'UPDATE incident_alerts SET first_placement_version=NULL WHERE alert_id=@alert',
          parameters: QueryParameters.named({'alert': await h.alertId('a2')}),
        );
        final a = await page(id);
        await h.fire('a2', t: 101);
        await expectLater(
          page(id, cursor: a.nextCursor!),
          _fails('stale_member_page'),
        );
        final rebased = await page(id, through: a.throughPlacement);
        final alert = '${await h.alertId('a2')}';
        expect(_ids(rebased).where((member) => member == alert), hasLength(1));
        expect((await page(id, after: a.throughPlacement)).rows, isEmpty);
      });

      test('cf24_rebase_skips_displayed_members_in_one_bounded_read', () async {
        final id = await seed(255);
        final a = await page(id);
        await h.fire('a250', t: 300, severity: EventSeverity.critical);
        await h.clear('a1', t: 301);
        final b = await page(
          id,
          through: a.throughPlacement,
          exclude: _ids(a).toList(),
        );
        expect(b.rows, hasLength(200));
        expect(_ids(b).where(_ids(a).contains), isEmpty);
        expect(b.rows.first.alertId, '${await h.alertId('a250')}');
        for (final bad in [
          ['1', '1'],
          ['-1'],
          List.generate(10001, (i) => '${i + 1}'),
        ]) {
          expect(
            () => IncidentMemberRequest.parse(
              '$id',
              throughPlacement: a.throughPlacement,
              excludedIds: bad,
            ),
            _fails('invalid_member_request'),
          );
        }
      });

      test(
        'cf28_a_merge_back_reactivates_an_existing_member_as_a_reorder',
        () async {
          final id = await seed(55);
          final alert = await h.alertId('a2');
          final split = await action(SplitIncident(await ref(id), alert));
          final a = await page(id);
          await action(MergeIncidents(split.target, split.source));
          await expectLater(
            page(id, cursor: a.nextCursor!),
            _fails('stale_member_page'),
          );
          final r = await page(id, through: a.throughPlacement);
          final member = r.rows.singleWhere((m) => m.alertId == '$alert');
          expect(
            member.firstJoined.microsecondsSinceEpoch,
            at(1).seconds * Duration.microsecondsPerSecond,
          );
          expect(
            (member.active, member.rejoined, r.total, r.cohortTotal),
            (true, true, 55, 55),
          );
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
