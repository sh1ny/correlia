@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/console/incident_console_reader.dart';
import 'package:correlia_server/src/console/incident_member_reader.dart';
import 'package:correlia_server/src/console/incident_read_budget.dart';
import 'package:correlia_server/src/feed/feed_reader.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/source_names.dart';
import '../support/team_fixture.dart';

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
      late PersonRow viewer;
      late PersonRow admin;

      setUp(() async {
        session = builder.build();
        addTearDown(session.close);
        await IncidentHarness.reset(session);
        h = IncidentHarness(session)..publish([incidentRule('r', count: 1)]);
        budget = IncidentReadBudget(elapsedForTest: () => Duration.zero);
        viewer = await addReader(session);
        admin = await addReader(session, role: .admin);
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
        PersonRow? by,
      }) => budget.run(
        session,
        (sql) => IncidentMemberReader(sql, teamReader(by ?? viewer)).page(
          IncidentMemberRequest.parse(
            '$id',
            cursor: cursor,
            afterPlacement: after,
            throughPlacement: through,
            excludedIds: exclude,
          ),
        ),
      );

      Future<ConsoleIncidentMemberRefresh> refresh(
        int id, {
        List<int> alerts = const [],
        bool related = true,
        PersonRow? by,
      }) => budget.run(
        session,
        (sql) => IncidentMemberReader(
          sql,
          teamReader(by ?? viewer),
        ).refresh(id, alerts, includeRelated: related),
      );

      Future<void> assign(int id, String team) =>
          session.db.unsafeExecute(teamIncident(id, team));

      Future<void> grant(PersonRow person, String team, String? role) =>
          session.db.unsafeExecute(teamGrant(person.id!, team, role));

      /// The incidents of the last [IncidentHarness.fire] by their rule.
      Future<Map<String, int>> byRule() async => {
        for (final row in await h.rows(
          'SELECT id,rule_id FROM incidents ORDER BY id',
        ))
          row['rule_id'] as String: row['id'] as int,
      };

      /// Adds [count] crossed incidents and returns the first ID.
      Future<int> incidents(int count, {String? team}) async {
        if (team != null) {
          await session.db.unsafeExecute(
            "INSERT INTO team VALUES ('$team','$team') ON CONFLICT DO NOTHING",
          );
        }
        return (await h.rows(
              '''
WITH added AS (INSERT INTO incidents(tenant,rule_id,group_digest,lock_key,
  display_parts,status,admission_open,opened_seconds,opened_nanos,snapshot_id,
  threshold_unit,threshold_count,reopen_seconds,version,crossed_version,
  crossed_seconds,crossed_nanos,created_at,updated_at,team_id)
SELECT 'default','bulk',gen_random_uuid()::text,g,'[]','open',true,0,0,'s',
  'observations',1,0,1,1,0,0,now(),now(),${team == null ? 'NULL' : "'$team'"}
FROM generate_series(1,$count) g RETURNING id) SELECT min(id) AS id FROM added''',
            )).single['id']
            as int;
      }

      Future<OperatorIncident> ref(int id) async =>
          (id: id, version: (await h.incident(id))['version'] as int);
      Future<MembershipActionResult> action(MembershipAction action) =>
          session.db.transaction((tx) async {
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

      test('TR12 Hidden equals absent', () async {
        final hidden = await seed(52);
        final member = await h.alertId('a0');
        await assign(hidden, 'red');
        await grant(viewer, 'red', 'viewer');
        final first = await page(hidden);
        final cursor = first.nextCursor!;
        // The old cursor is stale now, which only a reader may learn.
        await h.fire('a51', t: 100, severity: EventSeverity.critical);
        await expectLater(
          page(hidden, cursor: cursor),
          _fails('stale_member_page'),
        );
        await grant(viewer, 'red', null);

        h.publish([incidentRule('r', count: 2)]);
        await h.fire('small', t: 101, labels: {'grp': 'small'});
        final uncrossed = (await h.incidentIds()).last;
        for (final id in [hidden, uncrossed, 9000001]) {
          final calls = <Future<Object?> Function()>[
            () => page(id),
            () => page(id, cursor: cursor.replaceFirst('.$hidden.', '.$id.')),
            () => page(id, after: '1', through: '2'),
            () => page(id, after: '1', through: '9000000'),
            () => page(id, through: '9000000', exclude: ['$member']),
            () => refresh(id),
            () => refresh(id, related: false),
            () => refresh(id, alerts: [member], related: false),
            () => refresh(id, alerts: [member, 9000002]),
          ];
          for (final call in calls) {
            await expectLater(call(), _fails('not_found'));
          }
        }
      });

      test('TR13 Syntax does not probe', () async {
        final hidden = await seed(52);
        await assign(hidden, 'red');
        final cursor = (await page(hidden, by: admin)).nextCursor!;
        for (final id in [hidden, 9000001]) {
          final many = List.generate(201, (i) => '${i + 1}');
          for (final request in [
            () => IncidentMemberRequest.parse('$id', limit: 51),
            () => IncidentMemberRequest.parse('$id', cursor: 'm1'),
            () => IncidentMemberRequest.parse('${id + 1}', cursor: cursor),
            () => IncidentMemberRequest.parse(
              '$id',
              throughPlacement: '5',
              excludedIds: ['1', '1'],
            ),
            () => incidentMemberId('0$id'),
            () => incidentRefreshIds(many),
            () => incidentRefreshIds(['1', '1']),
          ]) {
            expect(request, _fails('invalid_member_request'));
          }
        }
        // A permitted parent still tells a wrong anchor from a stale cohort.
        final other = [...cursor.split('.')..removeLast(), '9000002'].join('.');
        await expectLater(
          page(hidden, cursor: other, by: admin),
          _fails('invalid_member_request'),
        );
        await h.fire('a51', t: 100, severity: EventSeverity.critical);
        await expectLater(
          page(hidden, cursor: cursor, by: admin),
          _fails('stale_member_page'),
        );
      });

      test('TR14 Parent defines membership', () async {
        h.publish([
          incidentRule('r', count: 1),
          incidentRule('red', keys: ['red'], count: 1),
        ]);
        await h.applyAll([
          for (var i = 0; i < 251; i++)
            await h.firing(
              'a$i',
              t: i,
              labels: {'grp': 'g', if (i == 5) 'red': 'red'},
            ),
        ]);
        final {'r': id, 'red': red} = await byRule();
        await assign(red, 'red');
        await h.clear('a1', t: 300);
        final split = await action(
          SplitIncident(await ref(id), await h.alertId('a2')),
        );
        await assign(split.target.id, 'red');
        final lost = await h.alertId('a3');
        await session.db.transaction((tx) async {
          await session.db.unsafeSimpleExecute(
            'SET LOCAL session_replication_role=replica; '
            'DELETE FROM alerts WHERE id=$lost',
            transaction: tx,
          );
        });

        Future<List<ConsoleIncidentMember>> all(PersonRow by) async {
          final a = await page(id, by: by);
          final b = await page(id, cursor: a.nextCursor!, by: by);
          final c = await page(id, cursor: b.nextCursor!, by: by);
          expect([a.rows.length, b.rows.length, c.rows.length], [50, 200, 1]);
          expect(c.nextCursor, isNull);
          for (final one in [a, b, c]) {
            expect((one.total, one.firing, one.cohortTotal), (251, 249, 251));
          }
          return [...a.rows, ...b.rows, ...c.rows];
        }

        final seen = {for (final row in await all(viewer)) row.alertId: row};
        final full = {for (final row in await all(admin)) row.alertId: row};
        expect(seen.keys, full.keys);
        final shared = '${await h.alertId('a5')}';
        final moved = '${await h.alertId('a2')}';
        expect(full[shared]!.alsoIn, ['$red']);
        expect(seen[shared]!.summary, 'a5');
        for (final id in seen.keys) {
          final expected = full[id]!.toJson();
          if (id == shared) expected['alsoIn'] = <String>[];
          if (id == moved) {
            expected
              ..['alsoIn'] = <String>[]
              ..remove('departure')
              ..remove('departureIncidentId')
              ..remove('leftAt');
          }
          expect(seen[id]!.toJson(), expected);
        }
        expect((seen['$lost']!.active, seen['$lost']!.summary), (true, null));

        final alerts = await FeedReader(session).snapshot(teamReader(viewer));
        final ids = {...seen.keys.map(int.parse)}
          ..removeAll([int.parse(shared), int.parse(moved), lost]);
        expect(
          {...alerts.alerts.map((alert) => alert.id)},
          containsAll(ids),
        );
        expect(alerts.alerts, hasLength(ids.length));

        await h.close(id);
        final closed = await budget.run(
          session,
          (sql) => IncidentConsoleReader(sql, teamReader(viewer)).snapshot(),
        );
        final row = closed.rows.single;
        expect(
          (row.id, row.members, row.firing, row.firingAtClose),
          ('$id', 251, 249, 249),
        );
      });

      test('SN7 Parent scope controls member names', () async {
        h.publish([
          incidentRule('r', count: 1),
          incidentRule('red', keys: ['red'], count: 1),
        ]);
        await h.applyAll([
          for (var i = 0; i < 52; i++)
            await h.firing(
              'a$i',
              t: i,
              labels: {'grp': 'g', if (i == 5) 'red': 'red'},
            ),
        ]);
        await h.fire('foreign', t: 60, labels: {'red': 'red'});
        final {'r': id, 'red': red} = await byRule();
        await assign(red, 'red');
        await h.clear('a1', t: 61);
        // Odd alerts come from another source of the same shared namespace.
        await session.db.unsafeSimpleExecute('''
UPDATE alerts SET "sourceInstance"=CASE WHEN substr(summary,2)::int%2=1
  THEN '${namedSource(1)}' ELSE '${namedSource(0)}' END WHERE summary LIKE 'a%';
UPDATE alerts SET "sourceInstance"='${namedSource(2)}' WHERE summary='foreign';
''');
        final lost = await h.alertId('a3');
        await session.db.transaction(
          (tx) => session.db.unsafeSimpleExecute(
            'SET LOCAL session_replication_role=replica; '
            'DELETE FROM alerts WHERE id=$lost',
            transaction: tx,
          ),
        );
        await publishSourceNames(session, {
          namedSource(0): 'icinga-fra',
          namedSource(1): 'am-prod',
          namedSource(2): 'payroll-fra',
        });
        void named(Iterable<ConsoleIncidentMember> rows) {
          for (final row in rows) {
            final expected = row.alertId == '$lost'
                ? (null, null)
                : int.parse(row.summary!.substring(1)).isOdd
                ? (namedSource(1), 'am-prod')
                : (namedSource(0), 'icinga-fra');
            expect((row.source, row.sourceName), expected);
          }
        }

        final first = await page(id);
        final second = await page(id, cursor: first.nextCursor);
        final all = [...first.rows, ...second.rows];
        expect(all, hasLength(52));
        expect(all.last.active, isFalse);
        named(all);

        await h.fire('late', t: 70, labels: {'grp': 'g'});
        await session.db.unsafeExecute(
          "UPDATE alerts SET summary='b52',"
          '"sourceInstance"=\'${namedSource(0)}\' WHERE summary=\'late\'',
        );
        final arrivals = await page(id, after: first.throughPlacement);
        expect(arrivals.rows.single.summary, 'b52');
        named(arrivals.rows);

        final foreign = await h.alertId('foreign');
        final again = await refresh(
          id,
          alerts: [
            for (final name in ['a1', 'a3', 'a5']) await h.alertId(name),
            foreign,
          ],
        );
        expect(again.rows.map((row) => row.alertId), [
          for (final name in ['a1', 'a3', 'a5']) '${await h.alertId(name)}',
        ]);
        named(again.rows);
        for (final answer in [first, second, arrivals, again]) {
          expect('$answer', isNot(contains('payroll-fra')));
        }
        final hidden = (await page(red, by: admin)).rows;
        expect(hidden.map((row) => row.sourceName), contains('payroll-fra'));
        for (final alerts in [
          <int>[],
          [foreign],
        ]) {
          await expectLater(refresh(red, alerts: alerts), _fails('not_found'));
        }
      });

      test('TR16 Hidden and visible links', () async {
        h.publish([
          incidentRule('parent', count: 1),
          incidentRule('small', count: 2),
        ]);
        await h.fire('x', t: 1);
        final {'parent': parent, 'small': small} = await byRule();
        // Four facts in each direction, once hidden and once readable.
        final hidden = await incidents(8, team: 'red');
        final shown = await incidents(8);
        await session.db.unsafeExecute('''
INSERT INTO incident_links
SELECT CASE WHEN n<4 THEN $parent ELSE peer END,CASE WHEN n<4 THEN peer ELSE $parent END,
  (ARRAY['manual','resolved','split','merge'])[n%4+1],
  timestamptz '2026-11-10'+n*interval '1 second'
FROM (SELECT $hidden+n AS peer,n FROM generate_series(0,7) n
  UNION ALL SELECT $shown+n,n FROM generate_series(0,7) n
  UNION ALL SELECT $small,0) l''');
        for (final base in [hidden, shown]) {
          await session.db.unsafeSimpleExecute('''
UPDATE incidents SET split_from_id=$parent,admission_open=false,admission_end='split',
  created_at='2026-11-11' WHERE id=${base + 2};
UPDATE incidents SET merged_into_id=$parent,status='closed',admission_open=false,
  admission_end='close',closed_at='2026-11-12' WHERE id=${base + 7};
''');
        }

        final all = await page(parent, by: admin);
        expect(all.linkedElsewhere, isFalse);
        expect(all.related, hasLength(17));
        final expected = [
          for (final link in all.related!)
            if (int.parse(link.incidentId) case final id
                when id < hidden || id >= hidden + 8)
              link.toJson(),
        ];
        expect(expected.map((link) => link['incidentId']), [
          '$small',
          for (final n in [0, 1, 3, 4, 5, 6, 2, 7]) '${shown + n}',
        ]);
        expect(expected.map((link) => link['crossed']), [
          false,
          ...List.filled(8, true),
        ]);
        final own = await page(parent);
        expect(own.linkedElsewhere, isTrue);
        expect([for (final link in own.related!) link.toJson()], expected);
        final again = await refresh(parent);
        expect(again.linkedElsewhere, isTrue);
        expect([for (final link in again.related!) link.toJson()], expected);
        expect((await refresh(parent, related: false)).related, isNull);

        await grant(viewer, 'red', 'viewer');
        final member = await page(parent);
        expect(member.toJson(), all.toJson());
      });

      test('TR18 Other placements and moves', () async {
        h.publish([
          incidentRule('a', count: 1),
          incidentRule('b', count: 1),
          incidentRule('red', count: 1),
          incidentRule('small', count: 9),
        ]);
        await h.applyAll([
          await h.firing('moved', t: 1),
          await h.firing('stays', t: 1),
          await h.firing('cleared', t: 1),
        ]);
        await h.clear('cleared', t: 2);
        final {'a': a, 'b': b, 'red': red} = await byRule();
        await assign(red, 'red');
        final moved = await h.alertId('moved');
        final split = await action(SplitIncident(await ref(a), moved));
        final child = split.target.id;

        Future<ConsoleIncidentMember> row(
          int id, {
          String name = 'moved',
          PersonRow? by,
        }) async {
          final alert = await h.alertId(name);
          final refreshed = await refresh(id, alerts: [alert], by: by);
          final paged = (await page(
            id,
            by: by,
          )).rows.singleWhere((row) => row.alertId == '$alert');
          expect(refreshed.rows.single.toJson(), paged.toJson());
          return paged;
        }

        final open = await row(a);
        expect(
          (open.departure, open.departureIncidentId, open.leftAt != null),
          ('split', '$child', true),
        );
        expect(open.alsoIn, ['$b', '$child']);

        // The child is merged into a hidden incident later.
        h.publish([incidentRule('a', count: 1)]);
        await h.fire('peer', t: 3, labels: {'grp': 'later'});
        final [later] = await h.activeIn('peer');
        await action(MergeIncidents(await ref(child), await ref(later)));
        await assign(later, 'red');
        expect((await row(a)).departureIncidentId, '$child');
        final onward = await row(child);
        expect(
          (onward.active, onward.departure, onward.departureIncidentId),
          (false, null, null),
        );
        expect(onward.leftAt, isNull);
        expect(onward.alsoIn, ['$b']);
        expect((await row(child, by: admin)).departureIncidentId, '$later');

        await assign(child, 'red');
        final masked = await row(a);
        expect(
          (masked.active, masked.departure, masked.departureIncidentId),
          (false, null, null),
        );
        expect(masked.leftAt, isNull);
        expect(masked.alsoIn, ['$b']);
        final full = await row(a, by: admin);
        expect(
          (full.departure, full.departureIncidentId),
          ('split', '$child'),
        );
        expect(full.alsoIn, ['$b', '$red', '$later']);
        final cleared = await row(a, name: 'cleared');
        expect((cleared.departure, cleared.leftAt != null), ('cleared', true));
      });

      test('TR19 Combined relation budget', () async {
        final parent = await seed(1);
        final alert = await h.alertId('a0');
        final hidden = await incidents(16385, team: 'red');
        final shown = await incidents(16386);
        Future<void> link(int first, int count) => session.db.unsafeExecute('''
INSERT INTO incident_links SELECT $parent,$first+n,'manual',now()
FROM generate_series(0,$count-1) n''');
        Future<void> pair(int first, int count) => session.db.unsafeExecute('''
INSERT INTO incident_alerts(incident_id,alert_id,rule_id,active,severity,
  first_joined_seconds,first_joined_nanos,last_joined_seconds,last_joined_nanos,join_seq)
SELECT $first+n,$alert,'bulk'||$first+n,true,'warning',0,0,0,0,0
FROM generate_series(0,$count-1) n''');
        await link(hidden, 16385);
        await pair(hidden, 16385);
        await link(shown, 16382);
        await pair(shown + 16382, 2);
        final full = await page(parent);
        expect(full.related, hasLength(16382));
        expect(full.linkedElsewhere, isTrue);
        expect(full.rows.single.alsoIn, hasLength(2));
        expect(
          (await refresh(parent, alerts: [alert])).related,
          hasLength(16382),
        );

        await pair(shown + 16384, 1);
        await expectLater(page(parent), _fails('console_read_failed'));
        await expectLater(
          refresh(parent, alerts: [alert]),
          _fails('console_read_failed'),
        );
        await link(shown + 16382, 2);
        expect((await refresh(parent)).related, hasLength(16384));
        await link(shown + 16384, 1);
        await expectLater(refresh(parent), _fails('console_read_failed'));
      });

      test('TR20 No inferred link', () async {
        h.publish([
          incidentRule('a', count: 1),
          incidentRule('red', count: 1),
        ]);
        await h.fire('x', t: 1);
        final {'a': a, 'red': red} = await byRule();
        await assign(red, 'red');
        final own = await page(a);
        expect(own.rows.single.alsoIn, isEmpty);
        expect((own.related!.length, own.linkedElsewhere), (0, false));
        final links = await refresh(a);
        expect((links.rows.length, links.related!.length), (0, 0));
        expect(links.linkedElsewhere, isFalse);
        expect((await page(a, by: admin)).rows.single.alsoIn, ['$red']);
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
