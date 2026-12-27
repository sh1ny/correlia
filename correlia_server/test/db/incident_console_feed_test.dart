@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/console/incident_console_reader.dart';
import 'package:correlia_server/src/console/incident_member_reader.dart';
import 'package:correlia_server/src/console/incident_read_budget.dart';
import 'package:correlia_server/src/feed/feed_cursor.dart';
import 'package:correlia_server/src/feed/feed_reader.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:correlia_server/src/simulator/simulation_input.dart';
import 'package:correlia_server/src/simulator/stored_event_lookup.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/team_fixture.dart';

void main() {
  withServerpod(
    'incident console feed',
    (builder, _) {
      late Session session;
      late IncidentPipeline p;
      late IncidentHarness h;
      late IncidentReadBudget reader;
      late PersonRow viewer;

      setUp(() async {
        session = builder.build();
        addTearDown(session.close);
        await IncidentHarness.reset(session);
        p = IncidentPipeline(session);
        h = p.h;
        reader = IncidentReadBudget(elapsedForTest: () => Duration.zero);
        viewer = await addReader(session);
      });

      Future<T> read<T>(
        Future<T> Function(IncidentConsoleReader) run, {
        PersonRow? by,
      }) => reader.run(
        session,
        (sql) => run(IncidentConsoleReader(sql, teamReader(by ?? viewer))),
      );
      Future<ConsoleIncidentSnapshot> snapshot({PersonRow? by}) =>
          read((r) => r.snapshot(), by: by);
      Future<ConsoleIncidentFeed> feed(
        String cursor, {
        int limit = 100,
        PersonRow? by,
      }) => read((r) => r.feed(FeedCursor.parse(cursor), limit), by: by);
      Future<OperatorIncident> ref(int id) async =>
          (id: id, version: (await h.incident(id))['version'] as int);
      Future<MembershipActionResult> action(
        MembershipAction action, {
        String actor = 'console-history-test',
        Completer<void>? staged,
        Future<void>? release,
        DateTime? recordedAt,
      }) => session.db.transaction((tx) async {
        final value = await IncidentWriter(session, beforeQuery: () async {})
            .changeMembership(
              tx,
              action,
              actor: OperatorActor(actor),
              now: recordedAt ?? h.now,
            );
        staged?.complete();
        await release;
        return value;
      });

      Future<void> activity(
        int id,
        int version,
        String kind, {
        Transaction? tx,
        Session? via,
      }) async {
        await (via ?? session).db.unsafeExecute(
          '''
          INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
          VALUES (@time,'incident',@id,@version,@kind,'pipeline')
        ''',
          parameters: QueryParameters.named({
            'time': h.now,
            'id': id,
            'version': version,
            'kind': kind,
          }),
          transaction: tx,
        );
      }

      // xmin is a cluster-wide boundary. Wait for the durable event order,
      // not a time delay after a concurrent database has committed.
      Future<ConsoleIncidentFeed> readable(
        String cursor, {
        int limit = 100,
        PersonRow? by,
      }) async {
        while (true) {
          final page = await feed(cursor, limit: limit, by: by);
          if (!page.heldBack) return page;
        }
      }

      // Only this fixture writes this database. Once the feed reports no
      // held-back activity, the following snapshot starts past the setup rows.
      Future<void> waitForSetupActivity() async {
        await readable('v1.0.0');
      }

      Iterable<String> ids(ConsoleIncidentSnapshot s) =>
          s.rows.map((r) => r.id);

      Future<PersonRow> person(String name) => PersonRow.db.insertRow(
        session,
        PersonRow(
          authUserId: const Uuid().v4obj(),
          email: '$name@example.test',
          role: PersonRole.incidentOperator,
          active: true,
        ),
      );

      /// The owner, closer and splitter of every incident, each with the flag
      /// for a removed person, once all three current views agree on them.
      Future<Map<String, List<(String?, bool)>>> actors() async {
        Map<String, List<(String?, bool)>> of(
          Iterable<ConsoleIncidentView> rows,
        ) => {
          for (final row in rows)
            row.id: [
              (row.owner, row.ownerRemoved),
              (row.closedBy, row.closedByRemoved),
              (row.splitBy, row.splitByRemoved),
            ],
        };
        final page = await readable('v1.0.0', limit: 1000);
        final shown = of((await snapshot()).rows);
        expect(of(page.window.rows), shown);
        expect(of(page.updates), shown);
        return shown;
      }

      /// Adds incidents and one activity for each. Each group gives the team,
      /// status, whether it crossed, the severity and the number of incidents.
      Future<void> insertIncidents(
        List<(String?, String, bool, String, int)> groups,
      ) async {
        final time = h.now;
        for (final (team, status, crossed, severity, count) in groups) {
          await session.db.unsafeExecute(
            '''
WITH team AS (INSERT INTO team SELECT @team,@team WHERE @team::text IS NOT NULL
  ON CONFLICT DO NOTHING), added AS (
  INSERT INTO incidents(tenant,rule_id,group_digest,lock_key,display_parts,status,
    admission_open,opened_seconds,opened_nanos,snapshot_id,threshold_unit,threshold_count,
    reopen_seconds,version,crossed_version,crossed_seconds,crossed_nanos,current_severity,
    created_at,updated_at,team_id)
  SELECT 'default','r',gen_random_uuid()::text,g,'[]',@status,true,g/2,0,'legacy',
    'observations',1,0,1,CASE WHEN @crossed THEN 1 END,CASE WHEN @crossed THEN 0 END,
    CASE WHEN @crossed THEN 0 END,@severity,@time,@time,@team
  FROM generate_series(1,@count::int) g ORDER BY g RETURNING id)
INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
SELECT @time::timestamptz+(id/2)*interval '1 second','incident',id,1,'opened','pipeline' FROM added''',
            parameters: QueryParameters.named({
              'team': team,
              'status': status,
              'crossed': crossed,
              'severity': severity,
              'count': count,
              'time': time,
            }),
          );
        }
      }

      (int, int, int, int) totals(ConsoleIncidentSnapshot s) =>
          (s.openTotal, s.endedTotal, s.hiddenOpen, s.hiddenResolved);

      Future<void> grant(PersonRow person, String team, String? role) =>
          session.db.unsafeExecute(teamGrant(person.id!, team, role));

      test('TR5 Same session across a grant change', () async {
        await insertIncidents([
          ('blue', 'open', true, 'warning', 2),
          ('blue', 'open', false, 'warning', 1),
        ]);
        await grant(viewer, 'blue', 'viewer');
        final before = await snapshot();
        expect(totals(before), (2, 0, 1, 0));

        final taken = Completer<void>();
        final release = Completer<void>();
        final held = reader.run(session, (sql) async {
          // The first statement fixes what the whole read can see.
          await sql.query('SELECT 1');
          taken.complete();
          await release.future;
          return IncidentConsoleReader(sql, teamReader(viewer)).snapshot();
        });
        try {
          await taken.future;
          await grant(viewer, 'blue', null);
          final between = await snapshot();
          expect(between.rows, isEmpty);
          expect(totals(between), (0, 0, 0, 0));
        } finally {
          release.complete();
        }
        final first = await held;
        expect(ids(first), ids(before));
        expect(totals(first), totals(before));

        expect(totals(await snapshot()), (0, 0, 0, 0));
        await grant(viewer, 'blue', 'viewer');
        final again = await snapshot();
        expect(ids(again), ids(before));
        expect(totals(again), totals(before));
      });

      test('TR8 Active caller required', () async {
        await p.publish([incidentRule('r', count: 1)]);
        await p.commit([problem('a', 1)], at: 1);
        final [incident] = await h.incidentIds();
        final alert = await p.scalar('SELECT id FROM alerts') as int;
        final [event] = await p.rows(
          'SELECT event_id::text AS id,observed_at FROM events',
        );
        final request = StoredEventRequest(
          eventId: event['id'] as String,
          observedAt: (event['observed_at'] as DateTime).toUtc(),
        );
        final caller = teamReader(viewer);
        final reads = <String, Future<Object> Function()>{
          'snapshot': snapshot,
          'feed': () => feed('v1.0.0'),
          'members': () => reader.run(
            session,
            (sql) => IncidentMemberReader(
              sql,
              caller,
            ).page(IncidentMemberRequest.parse('$incident')),
          ),
          'refresh': () => reader.run(
            session,
            (sql) => IncidentMemberReader(
              sql,
              caller,
            ).refresh(incident, [alert], includeRelated: true),
          ),
          'alerts': () => FeedReader(session).snapshot(caller),
          'alert feed': () => FeedReader(session).feed(caller, 'v1.0.0', 10),
          'stored event': () => session.db.transaction(
            (tx) => lookupStoredEvent(session, tx, request, caller),
          ),
        };
        for (final read in reads.values) {
          await read();
        }
        expect(await reads['stored event']!(), isA<FoundStoredEvent>());

        // Admission let the caller in. The removal comes before the read.
        await session.db.unsafeExecute(
          "UPDATE person SET active=false WHERE id='${viewer.id}'",
        );
        for (final MapEntry(key: name, value: read) in reads.entries) {
          await expectLater(
            read(),
            throwsA(isA<NotAuthorizedException>()),
            reason: name,
          );
        }
      });

      test('TR9 Four incident totals', () async {
        await insertIncidents([
          ('blue', 'open', true, 'warning', 250),
          (null, 'open', true, 'warning', 10),
          ('blue', 'resolved', true, 'warning', 250),
          (null, 'closed', true, 'warning', 50),
          ('blue', 'open', false, 'warning', 3),
          (null, 'resolved', false, 'warning', 2),
          ('blue', 'closed', false, 'warning', 1),
          ('red', 'open', true, 'critical', 501),
          ('red', 'resolved', true, 'critical', 40),
          ('red', 'open', false, 'critical', 5),
          ('red', 'resolved', false, 'critical', 4),
          ('red', 'closed', false, 'critical', 3),
        ]);
        await grant(viewer, 'blue', 'viewer');
        final stored = await h.rows(
          'SELECT id,status,crossed_version,opened_seconds,team_id '
          'FROM incidents ORDER BY id',
        );
        List<int> expected(bool open) => [
          for (final row in stored)
            if (row['team_id'] != 'red' &&
                row['crossed_version'] != null &&
                (row['status'] == 'open') == open)
              row['id'] as int,
        ];
        final opened = {
          for (final row in stored)
            row['id'] as int: row['opened_seconds'] as int,
        };
        final open = expected(true)
          ..sort((a, b) {
            final time = opened[b]!.compareTo(opened[a]!);
            return time == 0 ? a.compareTo(b) : time;
          });
        final ended = expected(false)
          ..sort((a, b) {
            final time = (b ~/ 2).compareTo(a ~/ 2);
            return time == 0 ? a.compareTo(b) : time;
          });
        final shown = [...open, ...ended.take(240)].map((id) => '$id');

        final own = await snapshot();
        expect(ids(own), shown);
        expect(totals(own), (260, 300, 3, 2));
        final page = await readable('v1.0.0', limit: 2000);
        expect(ids(page.window), shown);
        expect(totals(page.window), totals(own));
        final readableIds = {...open, ...ended}.map((id) => '$id').toSet();
        expect(page.entries.map((e) => e.incidentId).toSet(), readableIds);
        expect(page.updates.map((r) => r.id).toSet(), readableIds);

        final admin = await addReader(session, role: .admin);
        final all = await snapshot(by: admin);
        expect(totals(all), (761, 340, 8, 6));
        expect(all.rows.map((r) => r.currentSeverity).toSet(), {'critical'});
      });

      test('TR10 Empty and partial windows', () async {
        await p.publish([incidentRule('r', count: 1)]);
        await insertIncidents([
          ('blue', 'open', true, 'warning', 501),
          ('blue', 'resolved', true, 'warning', 1),
          ('blue', 'open', false, 'warning', 1),
        ]);
        final none = await snapshot();
        expect(none.rows, isEmpty);
        expect(totals(none), (0, 0, 0, 0));
        expect(none.hasRules, isTrue);
        expect(FeedCursor.parse(none.cursor).id, BigInt.zero);
        final empty = await readable('v1.0.0', limit: 1000);
        expect(empty.window.rows, isEmpty);
        expect([...empty.entries, ...empty.updates], isEmpty);

        await grant(viewer, 'blue', 'viewer');
        final own = await snapshot();
        expect(own.rows, hasLength(500));
        expect(own.rows.map((r) => r.status).toSet(), {'open'});
        expect(totals(own), (501, 1, 1, 0));
      });

      test('TR17 Mask history at source', () async {
        final ann = await person('ann.${const Uuid().v4()}');
        final actor = 'person:${ann.id}';
        h.publish([incidentRule('r', count: 1, reopen: 60)]);
        // One incident merges into a hidden one. Another comes from a hidden one.
        // A third cannot reopen because of a newer, hidden incident.
        for (final name in ['source', 'target', 'origin']) {
          await h.fire('$name a', t: 1, labels: {'grp': name});
          await h.fire('$name b', t: 1, labels: {'grp': name});
        }
        await h.fire('prior', t: 1, labels: {'grp': 'prior'});
        final [source, target, origin, prior] = await h.incidentIds();
        await h.clear('prior', t: 2);
        await h.fire('newer', t: 90, labels: {'grp': 'prior'});
        final newer = (await h.incidentIds()).last;
        await action(
          MergeIncidents(await ref(source), await ref(target)),
          actor: actor,
        );
        final split = await action(
          SplitIncident(await ref(origin), await h.alertId('origin a')),
          actor: actor,
        );
        await h.acknowledge(split.target.id, actor);
        final admin = await addReader(session, role: .admin);
        final before = await snapshot();
        for (final id in [target, origin, newer]) {
          await session.db.unsafeExecute(teamIncident(id, 'red'));
        }

        Map<String, Map<String, Object?>> rows(
          Iterable<ConsoleIncidentView> rows,
        ) => {for (final row in rows) row.id: row.toJson()};
        final all = rows((await snapshot(by: admin)).rows);
        expect(all, rows(before.rows));
        final merged = all['$source']!;
        final child = all['${split.target.id}']!;
        expect(
          (merged['mergedInto'], merged['mergedMembers'], child['splitFrom']),
          ('$target', 2, '$origin'),
        );
        expect((merged['closedBy'], child['splitBy']), (ann.email, ann.email));
        expect(child['owner'], ann.email);
        expect(all['$prior']!['canReopen'], isFalse);

        // Only the references go. No count at close appears in their place.
        final own = rows((await snapshot()).rows);
        final masked = {
          '$source': {...merged}
            ..remove('mergedInto')
            ..remove('mergedMembers'),
          '${split.target.id}': {...child}..remove('splitFrom'),
          '$prior': all['$prior'],
        };
        expect(own, masked);
        expect(own['$source']!['firingAtClose'], isNull);
        final page = await readable('v1.0.0', limit: 1000);
        expect(rows(page.window.rows), masked);
        expect(rows(page.updates), masked);
      });

      test('cf4_both_sides_of_the_500_boundary', () async {
        await session.db.unsafeExecute('''
          INSERT INTO incidents(id,tenant,rule_id,group_digest,lock_key,display_parts,status,
            admission_open,opened_seconds,opened_nanos,snapshot_id,threshold_unit,threshold_count,reopen_seconds,
            version,crossed_version,crossed_seconds,crossed_nanos,current_severity,created_at,updated_at)
          SELECT g,'default','r',g::text,g,'[]',CASE WHEN g<=41 THEN 'open' ELSE 'resolved' END,
            true,0,0,'legacy','observations',1,0,1,1,0,0,'warning',@time,@time
          FROM generate_series(1,2310) g
        ''', parameters: QueryParameters.named({'time': h.now}));
        await session.db.unsafeExecute('''
          INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
          SELECT @time::timestamptz + (id/2)*interval '1 second','incident',id,1,'opened','pipeline' FROM incidents
        ''', parameters: QueryParameters.named({'time': h.now}));
        final first = await snapshot();
        expect((first.openTotal, first.endedTotal), (41, 2269));
        expect(ids(first).take(41), [for (var n = 1; n <= 41; n++) '$n']);
        final ended = [for (var n = 42; n <= 2310; n++) n]
          ..sort((a, b) {
            final time = (b ~/ 2).compareTo(a ~/ 2);
            return time == 0 ? a.compareTo(b) : time;
          });
        expect(ids(first).skip(41), ended.take(459).map((id) => '$id'));
        await session.db.unsafeExecute(
          "UPDATE incidents SET status='open' WHERE id<=510",
        );
        final second = await snapshot();
        expect((second.openTotal, second.endedTotal), (510, 1800));
        expect(ids(second), [for (var n = 1; n <= 500; n++) '$n']);
      });

      test('cf5_ordering_does_not_recalculate_incident_severity', () async {
        h.publish([incidentRule('r', count: 1)]);
        for (final (index, severity) in <EventSeverity>[
          EventSeverity.info,
          EventSeverity.unknown,
          EventSeverity.warning,
          EventSeverity.error,
          EventSeverity.critical,
        ].indexed) {
          await h.fire(
            'a$index',
            t: index,
            labels: {'grp': '$index'},
            severity: severity,
          );
        }
        await h.fire(
          'a1',
          t: 10,
          labels: {'grp': '1'},
          severity: EventSeverity.error,
        );
        await h.fire(
          'a1',
          t: 11,
          labels: {'grp': '1'},
          severity: EventSeverity.unknown,
        );
        final rows = (await snapshot()).rows;
        expect(rows.map((r) => r.currentSeverity), [
          'critical',
          'error',
          'warning',
          'unknown',
          'info',
        ]);
        expect(rows.map((r) => (r.peakSeverity, r.firing, r.members)), [
          ('critical', 1, 1),
          ('error', 1, 1),
          ('warning', 1, 1),
          ('error', 1, 1),
          ('info', 1, 1),
        ]);
      });

      test('cf6_hidden_groups_are_not_omitted_rows', () async {
        h.publish([incidentRule('r', count: 2)]);
        await h.fire('first', t: 1, labels: {'grp': 'listed'});
        await h.fire('second', t: 2, labels: {'grp': 'listed'});
        await h.clear('second', t: 3);
        await h.fire('resolve', t: 4, labels: {'grp': 'resolve'});
        await h.clear('resolve', t: 5);
        await h.fire('open', t: 6, labels: {'grp': 'open'});
        await h.fire('close', t: 7, labels: {'grp': 'close'});
        final [listed, _, _, close] = await h.incidentIds();
        await h.close(close);
        final s = await snapshot();
        expect(ids(s), ['$listed']);
        expect(
          (s.openTotal, s.endedTotal, s.hiddenOpen, s.hiddenResolved),
          (1, 0, 1, 1),
        );
      });

      test('cf7_publications_without_incident_activity', () async {
        final rule = incidentRule('r', count: 1);
        await p.publish([rule]);
        await p.commit([problem('x', 1)], at: 1);
        final original = await snapshot();
        expect(original.rows.single.ruleState, 'unchanged');
        final version = original.rows.single.version;
        await p.publish([rule, incidentRule('some-other-rule', count: 4)]);
        final unrelated = (await feed(original.cursor)).window;
        expect(unrelated.rows.single.ruleState, 'unchanged');
        await p.publish([incidentRule('r', count: 2)]);
        expect(
          (await feed(unrelated.cursor)).window.rows.single.ruleState,
          'edited',
        );
        await p.publish([]);
        final removed = await snapshot();
        expect(removed.hasRules, false);
        expect(removed.rows.single.ruleState, 'removed');
        await p.publish([rule]);
        final restored = await snapshot();
        expect(
          (
            restored.hasRules,
            restored.rows.single.ruleState,
            restored.rows.single.version,
          ),
          (true, 'unchanged', version),
        );
      });

      test(
        'cf8_commits_during_snapshot_handover_and_pagination_are_not_lost',
        () async {
          h.publish([incidentRule('r', count: 1)]);
          await h.fire('first', t: 1);
          final id = (await h.incidentIds()).single;
          await waitForSetupActivity();
          final blocked = builder.build();
          addTearDown(blocked.close);
          final started = Completer<void>();
          final release = Completer<void>();
          final holding = blocked.db.transaction((tx) async {
            await activity(id, 1, 'linked', tx: tx, via: blocked);
            started.complete();
            await release.future;
          });
          late ConsoleIncidentSnapshot initial;
          try {
            await Future.any([started.future, holding]);
            await h.fire('second', t: 2);
            initial = await snapshot();
            final held = await feed(initial.cursor, limit: 1);
            expect(held.heldBack, true);
            expect(held.entries, isEmpty);
            expect(held.window.rows.single.members, 2);
          } finally {
            release.complete();
            await holding;
          }
          final first = await readable(initial.cursor, limit: 1);
          expect(first.entries.single.kind, 'linked');
          expect(first.more, true);
          final second = await readable(first.window.cursor, limit: 1);
          expect(second.entries.single.kind, 'member_joined');
          expect(second.more, false);
          expect(ids(second.window), ids(await snapshot()));
          expect(second.window.rows.single.members, 2);
        },
      );

      test('cf9_count_only_changes_move_together', () async {
        h.publish([incidentRule('r', count: 2)]);
        await h.fire('a', t: 1);
        final initial = await snapshot();
        expect((initial.hiddenOpen, initial.hiddenResolved), (1, 0));
        await h.clear('a', t: 2);
        final resolved = (await readable(initial.cursor)).window;
        expect(
          (resolved.hiddenOpen, resolved.hiddenResolved, resolved.openTotal),
          (0, 1, 0),
        );
        await h.fire('a', t: 3);
        final reopened = (await readable(resolved.cursor)).window;
        expect(
          (reopened.hiddenOpen, reopened.hiddenResolved, reopened.openTotal),
          (1, 0, 0),
        );
        await h.fire('b', t: 4);
        final crossed = (await readable(reopened.cursor)).window;
        expect(
          (
            crossed.hiddenOpen,
            crossed.hiddenResolved,
            crossed.openTotal,
            crossed.rows.length,
          ),
          (0, 0, 1, 1),
        );
      });

      test('cf10_boundary_replacements_need_no_client_guess', () async {
        await session.db.unsafeExecute('''
          INSERT INTO incidents(id,tenant,rule_id,group_digest,lock_key,display_parts,status,
            admission_open,opened_seconds,opened_nanos,snapshot_id,threshold_unit,threshold_count,reopen_seconds,
            version,crossed_version,crossed_seconds,crossed_nanos,current_severity,created_at,updated_at)
          SELECT g,'default','r',g::text,g,'[]','open',true,g,0,'legacy','observations',1,0,1,1,0,0,'warning',@time,@time
          FROM generate_series(1,501) g
        ''', parameters: QueryParameters.named({'time': h.now}));
        final people = [await person('even'), await person('odd')];
        for (final (index, owner) in people.indexed) {
          await session.db.unsafeExecute(
            'UPDATE incidents SET owner_ref=@owner WHERE id%2=@index',
            parameters: QueryParameters.named({
              'owner': 'person:${owner.id}',
              'index': index,
            }),
          );
        }
        final initial = await snapshot();
        expect(ids(initial).last, '2');
        await session.db.unsafeExecute(
          "UPDATE incidents SET status='resolved',resolved_seconds=2,resolved_nanos=0,version=2 WHERE id=2",
        );
        await activity(2, 2, 'resolved');
        final page = await readable(initial.cursor);
        expect((page.window.openTotal, page.window.endedTotal), (500, 1));
        expect(ids(page.window).last, '1');
        expect(page.updates.map((i) => i.id), ['2']);
        for (final row in [...page.window.rows, ...page.updates]) {
          expect(row.owner, people[int.parse(row.id) % 2].email);
        }
      });

      test(
        'Only exact person references resolve across removal and reinvitation',
        () async {
          final [ann, bob, cid, dee] = [
            for (final name in ['ann', 'bob', 'cid', 'dee']) await person(name),
          ];
          String named(PersonRow person) => 'person:${person.id}';
          final odd = [
            'oncall-bridge',
            '${ann.id}',
            named(ann).toUpperCase(),
            'person:${'${ann.id}'.toUpperCase()}',
            'person:${const Uuid().v4()}',
            'person:not-a-uuid',
            null,
          ];
          h.publish([incidentRule('r', count: 1)]);
          final names = [
            'closed',
            'merged',
            'target',
            for (final (index, _) in odd.indexed) 'odd$index',
          ];
          for (final (t, name) in names.indexed) {
            await h.fire(name, t: t, labels: {'grp': name});
          }
          final [closed, merged, target, ...others] = await h.incidentIds();
          await h.acknowledge(closed, named(ann));
          await h.close(closed, actor: named(bob));
          await action(
            MergeIncidents(await ref(merged), await ref(target)),
            actor: named(cid),
          );
          final split = await action(
            SplitIncident(await ref(target), await h.alertId('merged')),
            actor: named(dee),
          );
          final child = split.target.id;
          for (final (index, id) in others.indexed) {
            await session.db.unsafeExecute(
              'UPDATE incidents SET owner_ref=@owner WHERE id=@id',
              parameters: QueryParameters.named({
                'owner': odd[index],
                'id': id,
              }),
            );
          }
          const nobody = (null, false);
          Map<String, List<(String?, bool)>> shown([PersonRow? removed]) {
            (String?, bool) by(PersonRow person) =>
                (person.email, person == removed);
            return {
              '$closed': [by(ann), by(bob), nobody],
              '$merged': [nobody, by(cid), nobody],
              '$target': [nobody, nobody, nobody],
              '$child': [nobody, nobody, by(dee)],
              for (final (index, id) in others.indexed)
                '$id': [(odd[index], false), nobody, nobody],
            };
          }

          expect(await actors(), shown());
          final versions = [
            for (final row in (await snapshot()).rows) row.version,
          ];
          for (final leaver in [ann, bob, cid, dee]) {
            Future<void> active(bool value) => PersonRow.db.updateRow(
              session,
              leaver.copyWith(active: value),
            );
            await active(false);
            await person('after-${leaver.id}');
            expect(await actors(), shown(leaver));
            await active(true);
            expect(await actors(), shown());
          }
          expect((await snapshot()).rows.map((row) => row.version), versions);

          await h.close(child, actor: named(ann));
          await PersonRow.db.updateRow(session, dee.copyWith(active: false));
          expect((await actors())['$child'], [
            nobody,
            (ann.email, false),
            (named(dee), false),
          ]);
        },
      );

      test('cf11_cursor_rejection_and_stopped_watermark', () async {
        final current = await snapshot();
        await expectLater(
          feed('v1.18446744073709551615.0'),
          throwsA(isA<InvalidCursorException>()),
        );
        final blocked = builder.build();
        addTearDown(blocked.close);
        final started = Completer<void>();
        final release = Completer<void>();
        final holding = blocked.db.transaction((tx) async {
          await blocked.db.unsafeQuery(
            'SELECT pg_current_xact_id()',
            transaction: tx,
          );
          started.complete();
          await release.future;
        });
        try {
          await Future.any([started.future, holding]);
          await activity(1, 1, 'opened');
          final page = await feed(current.cursor);
          expect(page.heldBack, true);
          expect(page.window.cursor, current.cursor);
          expect(page.entries, isEmpty);
        } finally {
          release.complete();
          await holding;
        }
      });

      test('cf12_visible_chronology_excludes_notes', () async {
        h.publish([incidentRule('r', count: 1)]);
        await h.fire('left', t: 1, labels: {'grp': 'left'});
        await h.fire('right', t: 2, labels: {'grp': 'right'});
        final [left, right] = await h.incidentIds();
        await waitForSetupActivity();
        final initial = await snapshot();
        final backdated = h.now.subtract(const Duration(minutes: 5));
        expect(
          initial.rows.every((row) => row.lastChange!.isAfter(backdated)),
          isTrue,
        );
        final linked = await action(
          LinkIncidents(await ref(left), await ref(right)),
          recordedAt: backdated,
        );
        await h.operate(
          left,
          (writer, tx, now) => writer.addNote(
            tx,
            left,
            expectedVersion: linked.source.version,
            actor: const OperatorActor('author'),
            now: now,
            body: 'do not disclose',
          ),
        );
        await activity(
          left,
          linked.source.version + 1,
          'test_new_unclassified_kind',
        );
        final page = await readable(initial.cursor);
        expect(page.entries.map((e) => e.kind), ['linked', 'linked']);
        expect(
          page.entries.map((e) => (e.incidentId, e.relatedIncidentId)),
          unorderedEquals([('$left', '$right'), ('$right', '$left')]),
        );
        expect(page.window.rows.map((r) => r.lastChange), [
          backdated,
          backdated,
        ]);
      });

      test('cf13_one_read_sees_both_sides_of_a_move', () async {
        h.publish([incidentRule('r', count: 1)]);
        await h.fire('source', t: 1, labels: {'grp': 'source'});
        await h.fire('target', t: 2, labels: {'grp': 'target'});
        final [from, to] = await h.incidentIds();
        final initial = await snapshot();
        final staged = Completer<void>();
        final release = Completer<void>();
        final moving = action(
          MergeIncidents(await ref(from), await ref(to)),
          staged: staged,
          release: release.future,
        );
        try {
          await Future.any([staged.future, moving]);
          final before = (await feed(initial.cursor)).window;
          expect((before.openTotal, before.endedTotal), (2, 0));
          expect(before.rows.map((r) => (r.id, r.firing)), [
            ('$to', 1),
            ('$from', 1),
          ]);
        } finally {
          release.complete();
          await moving;
        }
        final after = (await readable(initial.cursor)).window;
        expect((after.openTotal, after.endedTotal), (1, 1));
        expect(after.rows.map((r) => (r.id, r.firing, r.mergedInto)), [
          ('$to', 2, null),
          ('$from', 0, '$to'),
        ]);
      });

      test('closed firing count survives later clears', () async {
        h.publish([incidentRule('r', count: 1)]);
        await h.fire('left', t: 1);
        await h.fire('right', t: 2);
        final id = (await h.incidentIds()).single;
        await h.close(id);
        await h.clear('left', t: 3);
        final row = (await snapshot()).rows.single;
        expect((row.firing, row.firingAtClose), (1, 2));
      });

      test(
        'cf27_projection_changes_without_an_incident_version_step',
        () async {
          h.publish([incidentRule('r', count: 1, reopen: 2)]);
          await h.fire('prior', t: 1);
          await h.clear('prior', t: 2);
          final initial = await snapshot();
          final predecessor = initial.rows.single;
          expect(predecessor.canReopen, true);
          await h.fire('successor', t: 6);
          final next = (await readable(initial.cursor)).window;
          final old = next.rows.singleWhere((r) => r.id == predecessor.id);
          expect(old.version, predecessor.version);
          expect(old.canReopen, false);
          expect(next.openTotal, 1);
          final related = (await read(
            (r) => r.related(int.parse(old.id)),
          )).links;
          expect(related.single.incidentId, next.rows.first.id);
          expect(related.single.kind, 'resolved');

          final predecessorId = int.parse(old.id);
          h.publish([incidentRule('r', count: 2)]);
          await h.fire('hidden', t: 7, labels: {'grp': 'another-group'});
          final hidden = (await h.incidentIds()).last;
          final link = await action(
            LinkIncidents(await ref(predecessorId), await ref(hidden)),
          );
          final beforeCross = (await read(
            (r) => r.related(predecessorId),
          )).links;
          expect(
            beforeCross.singleWhere((r) => r.incidentId == '$hidden').crossed,
            false,
          );
          await h.fire('joins', t: 8, labels: {'grp': 'another-group'});
          final afterCross = (await read(
            (r) => r.related(predecessorId),
          )).links;
          expect(
            afterCross.singleWhere((r) => r.incidentId == '$hidden').crossed,
            true,
          );
          expect(await ref(predecessorId), link.source);
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
