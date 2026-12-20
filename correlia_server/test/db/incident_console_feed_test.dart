@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/access/access_check.dart';
import 'package:correlia_server/src/db/sql_tx.dart';
import 'package:correlia_server/src/console/incident_console_reader.dart';
import 'package:correlia_server/src/console/incident_read_budget.dart';
import 'package:correlia_server/src/feed/feed_cursor.dart';
import 'package:correlia_server/src/feed/feed_reader.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/scope_double.dart';

void main() {
  withServerpod(
    'incident console feed',
    (builder, endpoints) {
      late Session session;
      late IncidentPipeline p;
      late IncidentHarness h;
      late IncidentReadBudget reader;

      setUp(() async {
        session = builder.build();
        addTearDown(session.close);
        await IncidentHarness.reset(session);
        p = IncidentPipeline(session);
        h = p.h;
        reader = IncidentReadBudget(elapsedForTest: () => Duration.zero);
      });

      Future<T> read<T>(
        Future<T> Function(IncidentConsoleReader) run, {
        ResourceScope scope = ResourceScope.all,
      }) => reader.run(
        session,
        (sql) => run(IncidentConsoleReader(sql, scope)),
      );
      Future<ConsoleIncidentSnapshot> snapshot({
        ResourceScope scope = ResourceScope.all,
      }) => read((r) => r.snapshot(), scope: scope);
      Future<ConsoleIncidentFeed> feed(
        String cursor, {
        int limit = 100,
        ResourceScope scope = ResourceScope.all,
      }) => read((r) => r.feed(FeedCursor.parse(cursor), limit), scope: scope);

      // Holds the watermark with an open transaction that wrote nothing;
      // returns its transaction id and the release.
      Future<(BigInt, Future<void> Function())> hold() async {
        final blocked = builder.build();
        final started = Completer<BigInt>();
        final release = Completer<void>();
        final holding = blocked.db.transaction((tx) async {
          final xid = await blocked.db.unsafeQuery(
            'SELECT pg_current_xact_id()::text',
            transaction: tx,
          );
          started.complete(BigInt.parse(xid.single[0] as String));
          await release.future;
        });
        final xid = await Future.any([
          started.future,
          holding.then<BigInt>((_) => throw StateError('blocker ended')),
        ]);
        return (
          xid,
          () async {
            release.complete();
            await holding;
            await blocked.close();
          },
        );
      }

      Future<BigInt> xmin() async => BigInt.parse(
        (await session.db.unsafeQuery(
              'SELECT pg_snapshot_xmin(pg_current_snapshot())::text',
            )).single[0]
            as String,
      );

      // A cursor at a watermark the reader took between [before] and the
      // blocker [held] that still holds it.
      FeedCursor atWatermark(String cursor, BigInt before, BigInt held) {
        final parsed = FeedCursor.parse(cursor);
        expect(parsed.id, BigInt.zero);
        expect(parsed.txid, greaterThanOrEqualTo(before));
        expect(parsed.txid, lessThanOrEqualTo(held));
        return parsed;
      }

      Future<OperatorIncident> ref(int id) async =>
          (id: id, version: (await h.incident(id))['version'] as int);
      Future<MembershipActionResult> action(
        MembershipAction action, {
        Completer<void>? staged,
        Future<void>? release,
        DateTime? recordedAt,
      }) => session.db.transaction(($tx) async {
        final tx = ServerpodSqlTx(session, $tx, timeoutInSeconds: 5);
        final value = await IncidentWriter(session, beforeQuery: () async {})
            .changeMembership(
              tx,
              action,
              actor: const OperatorActor('console-history-test'),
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
      }) async {
        while (true) {
          final page = await feed(cursor, limit: limit);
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

      test('CF4 both sides of the 500 boundary', () async {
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

      test('CF6 hidden groups are not omitted rows', () async {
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
      });

      test('CF11 cursor rejection and stopped watermark', () async {
        final current = await snapshot();
        // A malformed or ahead cursor gets the invalid-cursor failure and
        // no page, from the endpoint and from the reader alike.
        for (final malformed in ['garbage', 'v1.1', 'v1.-1.0', 'x' * 300]) {
          await expectLater(
            endpoints.incidentConsole.feed(builder, malformed, 10),
            throwsA(isA<InvalidCursorException>()),
            reason: malformed,
          );
        }
        for (final ahead in ['v1.18446744073709551615.0']) {
          await expectLater(
            endpoints.incidentConsole.feed(builder, ahead, 10),
            throwsA(isA<InvalidCursorException>()),
          );
          await expectLater(
            feed(ahead),
            throwsA(isA<InvalidCursorException>()),
          );
        }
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
          final related = await read((r) => r.related(int.parse(old.id)));
          expect(related.single.incidentId, next.rows.first.id);
          expect(related.single.kind, 'resolved');

          final predecessorId = int.parse(old.id);
          h.publish([incidentRule('r', count: 2)]);
          await h.fire('hidden', t: 7, labels: {'grp': 'another-group'});
          final hidden = (await h.incidentIds()).last;
          final link = await action(
            LinkIncidents(await ref(predecessorId), await ref(hidden)),
          );
          final beforeCross = await read((r) => r.related(predecessorId));
          expect(
            beforeCross.singleWhere((r) => r.incidentId == '$hidden').crossed,
            false,
          );
          await h.fire('joins', t: 8, labels: {'grp': 'another-group'});
          final afterCross = await read((r) => r.related(predecessorId));
          expect(
            afterCross.singleWhere((r) => r.incidentId == '$hidden').crossed,
            true,
          );
          expect(await ref(predecessorId), link.source);
        },
      );

      test('CF31 a scope that leaves every entry out', () async {
        for (var n = 1; n <= 3; n++) {
          await activity(n, 1, 'opened');
        }
        await waitForSetupActivity();
        final (held, release) = await hold();
        try {
          // Committed above the watermark: held back under `all`.
          await activity(4, 1, 'opened');
          final alerts = FeedReader(session, ResourceScope.all);
          final all = await alerts.feed('v1.0.0', 2);
          expect(all.entries, hasLength(2));
          expect((all.more, all.heldBack), (true, true));
          for (final scope in [
            grantedScope(
              const ScopeCheck(ResourceScope.none),
              'alertConsole.feed',
            ),
            grantedScope(
              const ScopeCheck(SetScope({1, 2, 3, 4})),
              'alertConsole.feed',
            ),
          ]) {
            final before = await xmin();
            final page = await FeedReader(session, scope).feed('v1.0.0', 2);
            final at = atWatermark(page.nextCursor, before, held);
            final empty = FeedPage(
              entries: [],
              alerts: [],
              nextCursor: at.encode(),
              more: false,
              heldBack: false,
            );
            expect(jsonEncode(page.toJson()), jsonEncode(empty.toJson()));
            final later = await FeedReader(
              session,
              scope,
            ).feed(page.nextCursor, 2);
            expect(later.entries, isEmpty);
            expect((later.more, later.heldBack), (false, false));
            final incidents = await feed('v1.0.0', limit: 2, scope: scope);
            expect(incidents.entries, isEmpty);
            expect(incidents.updates, isEmpty);
            expect((incidents.more, incidents.heldBack), (false, false));
            atWatermark(incidents.window.cursor, before, held);
          }
        } finally {
          await release();
        }
      });

      test('Handover under a scope that allows nothing', () async {
        h.publish([incidentRule('r', count: 1)]);
        await h.fire('first', t: 1);
        await h.fire('second', t: 2);
        await waitForSetupActivity();
        final none = grantedScope(
          const ScopeCheck(ResourceScope.none),
          'alertConsole.snapshot',
        );
        final hidden = await FeedReader(session, none).snapshot();
        expect(hidden.alerts, isEmpty);
        expect(hidden.omittedCount, 0);
        final watermark = FeedCursor.parse(hidden.cursor);
        expect(watermark.id, BigInt.zero);
        final visible = await FeedReader(session, ResourceScope.all).snapshot();
        expect(visible.alerts, hasLength(2));
        await h.clear('first', t: 3);
        await waitForSetupActivity();
        final before = await xmin();
        final page = await FeedReader(session, none).feed(hidden.cursor, 100);
        final at = FeedCursor.parse(page.nextCursor);
        expect(at.id, BigInt.zero);
        expect(at.txid, greaterThanOrEqualTo(before));
        expect(at.txid, greaterThan(watermark.txid));
        expect(page.entries, isEmpty);
        expect(page.alerts, isEmpty);
        expect((page.more, page.heldBack), (false, false));
        for (final answer in [hidden.toJson(), page.toJson()]) {
          for (final alert in visible.alerts) {
            expect(jsonEncode(answer), isNot(contains('"id":${alert.id}')));
          }
        }
        // Under `all` the same cursor returns the change.
        final changed = await FeedReader(
          session,
          ResourceScope.all,
        ).feed(hidden.cursor, 100);
        expect(changed.entries, isNotEmpty);
      });

      test(
        'CF4b a scope that allows nothing sees no window and no totals',
        () async {
          await session.db.unsafeExecute('''
            INSERT INTO incidents(id,tenant,rule_id,group_digest,lock_key,display_parts,status,
              admission_open,opened_seconds,opened_nanos,snapshot_id,threshold_unit,threshold_count,reopen_seconds,
              version,crossed_version,crossed_seconds,crossed_nanos,current_severity,created_at,updated_at)
            SELECT g,'default','r',g::text,g,'[]',
              CASE WHEN g<=600 OR g>920 THEN 'open' ELSE 'resolved' END,
              true,0,0,'legacy','observations',1,0,1,
              CASE WHEN g<=900 THEN 1 END,CASE WHEN g<=900 THEN 0 END,CASE WHEN g<=900 THEN 0 END,
              'warning',@time,@time
            FROM generate_series(1,940) g
          ''', parameters: QueryParameters.named({'time': h.now}));
          await activity(1, 1, 'opened');
          await waitForSetupActivity();
          final all = await snapshot();
          expect(
            (all.openTotal, all.endedTotal, all.hiddenOpen, all.hiddenResolved),
            (600, 300, 20, 20),
          );
          final none = grantedScope(
            const ScopeCheck(ResourceScope.none),
            'incidentConsole.snapshot',
          );
          final before = await xmin();
          final hidden = await snapshot(scope: none);
          expect(hidden.rows, isEmpty);
          expect(
            (
              hidden.openTotal,
              hidden.endedTotal,
              hidden.hiddenOpen,
              hidden.hiddenResolved,
            ),
            (0, 0, 0, 0),
          );
          expect(hidden.hasRules, all.hasRules);
          final cursor = FeedCursor.parse(hidden.cursor);
          expect(cursor.id, BigInt.zero);
          expect(cursor.txid, greaterThanOrEqualTo(before));
          await activity(2, 2, 'acknowledged');
          await waitForSetupActivity();
          final page = await feed(hidden.cursor, scope: none);
          expect(page.entries, isEmpty);
          expect(page.updates, isEmpty);
          expect(page.window.rows, isEmpty);
          expect(
            (
              page.window.openTotal,
              page.window.endedTotal,
              page.window.hiddenOpen,
              page.window.hiddenResolved,
            ),
            (0, 0, 0, 0),
          );
          expect((page.more, page.heldBack), (false, false));
          expect(
            FeedCursor.parse(page.window.cursor).txid,
            greaterThan(cursor.txid),
          );
          for (final answer in [hidden.toJson(), page.toJson()]) {
            expect(jsonEncode(answer), isNot(contains('"id":"')));
          }
          // Under `all` the caller takes a new snapshot and sees the rows.
          expect((await snapshot()).rows, hasLength(500));
        },
      );
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
