@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/event.dart';
import 'package:correlia_server/src/console/incident_console_reader.dart';
import 'package:correlia_server/src/console/incident_member_reader.dart';
import 'package:correlia_server/src/console/incident_read_budget.dart';
import 'package:correlia_server/src/console/incident_search.dart';
import 'package:correlia_server/src/feed/feed_cursor.dart';
import 'package:correlia_server/src/feed/feed_reader.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:correlia_server/src/incident/incident_writer.dart';
import 'package:correlia_server/src/simulator/simulation_input.dart';
import 'package:correlia_server/src/simulator/stored_event_lookup.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/counting_session.dart';
import '../support/incident_fixture.dart';
import '../support/incident_pipeline.dart';
import '../support/source_names.dart';
import '../support/team_fixture.dart';

/// The shared cases of raw text, instants and ranges.
Map<String, List<Map<String, Object?>>> searchCases() => {
  for (final MapEntry(:key, :value)
      in (jsonDecode(
                File('test/fixtures/incident_search.json').readAsStringSync(),
              )
              as Map<String, Object?>)
          .entries)
    key: [
      for (final row in value! as List<Object?>) row! as Map<String, Object?>,
    ],
};

/// The code that refuses [query], or null when it is valid.
String? refusal(ConsoleIncidentQuery query) {
  try {
    IncidentSearch.of(query);
    return null;
  } on IncidentConsoleException catch (error) {
    return error.code;
  }
}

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
      Future<ConsoleIncidentSnapshot> snapshot({
        PersonRow? by,
        ConsoleIncidentQuery? query,
      }) => read((r) => r.snapshot(query), by: by);
      Future<ConsoleIncidentFeed> feed(
        String cursor, {
        int limit = 100,
        PersonRow? by,
      }) => read((r) => r.feed(FeedCursor.parse(cursor), limit), by: by);
      Future<ConsoleNameResult> choices(
        ConsoleChoiceKind kind,
        String prefix, {
        PersonRow? by,
      }) => read((r) => r.choices(kind, prefix), by: by);

      /// The IDs that [choices] gives, then `more` when it says so.
      Future<List<String>> names(
        ConsoleChoiceKind kind,
        String prefix, {
        PersonRow? by,
      }) async {
        final found = await choices(kind, prefix, by: by);
        expect(found.items.map((name) => name.kind), everyElement(kind));
        return [
          for (final name in found.items) name.id,
          if (found.more) 'more',
        ];
      }

      /// Adds registered teams by key and name.
      Future<void> addTeams(Iterable<(String, String)> teams) =>
          session.db.unsafeExecute(
            'INSERT INTO team SELECT row->>0,row->>1 '
            'FROM jsonb_array_elements(@rows::jsonb) row',
            parameters: QueryParameters.named({
              'rows': jsonEncode([
                for (final (key, name) in teams) [key, name],
              ]),
            }),
          );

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
        int? related,
        Transaction? tx,
        Session? via,
      }) async {
        await (via ?? session).db.unsafeExecute(
          '''
          INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind,related_incident_id)
          VALUES (@time,'incident',@id,@version,@kind,'pipeline',@related)
        ''',
          parameters: QueryParameters.named({
            'time': h.now,
            'id': id,
            'version': version,
            'kind': kind,
            'related': related,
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

      Future<FeedPage> alertFeed(
        PersonRow by, {
        String cursor = 'v1.0.0',
        int limit = 100,
      }) => FeedReader(session).feed(teamReader(by), cursor, limit);

      /// Waits until nothing that [admin], who sees most, may read is held back.
      Future<void> settle(PersonRow admin) async {
        while ((await alertFeed(admin)).heldBack) {}
      }

      /// Runs [body] while another transaction holds the watermark.
      Future<void> blocking(Future<void> Function() body) async {
        final started = Completer<void>();
        final release = Completer<void>();
        final other = builder.build();
        final holding = other.db.transaction((tx) async {
          await other.db.unsafeQuery(
            'SELECT pg_current_xact_id()',
            transaction: tx,
          );
          started.complete();
          await release.future;
        });
        try {
          await started.future;
          await body();
        } finally {
          release.complete();
          await holding;
          await other.close();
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

      ConsoleIncidentQuery query([
        ConsoleIncidentStatus status = .all,
        ConsoleIncidentSeverity severity = .any,
        ConsoleIncidentSort sort = .severity,
      ]) =>
          ConsoleIncidentQuery(status: status, severity: severity, sort: sort);

      ConsoleIncidentQuery search(
        String? text, {
        String? from,
        String? until,
        ConsoleIncidentStatus status = .all,
        ConsoleIncidentSeverity severity = .any,
        ConsoleIncidentSort sort = .severity,
        ConsoleIncidentGroup? group,
        String? team,
        String? owner,
        String? rule,
        String? source,
      }) => ConsoleIncidentQuery(
        status: status,
        severity: severity,
        sort: sort,
        q: text,
        from: from,
        until: until,
        group: group,
        team: team,
        owner: owner,
        rule: rule,
        source: source,
      );

      /// The matches of [query], with both counts right and the selected names.
      Future<(List<String>, List<String>?)> found(
        ConsoleIncidentQuery query, {
        PersonRow? by,
      }) async {
        final list = await snapshot(query: query, by: by);
        expect(
          list.matchedOpen! + list.matchedEnded!,
          list.rows.length,
          reason: '$query',
        );
        return (
          [...ids(list)]..sort(),
          list.selectedNames
              ?.map((name) => '${name.kind.name} ${name.id} ${name.label}')
              .toList(),
        );
      }

      /// Makes source [n] the source of the alert with [summary].
      Future<void> from(int n, String summary) => session.db.unsafeExecute(
        'UPDATE alerts SET "sourceInstance"=\'${namedSource(n)}\' '
        "WHERE summary='$summary'",
      );

      /// The open and ended matches after the four totals.
      (int, int, int, int, int?, int?) counts(ConsoleIncidentSnapshot s) => (
        s.openTotal,
        s.endedTotal,
        s.hiddenOpen,
        s.hiddenResolved,
        s.matchedOpen,
        s.matchedEnded,
      );

      /// Adds incidents by number. A `changed` second adds one public activity.
      Future<void> put(Iterable<Map<String, Object?>> incidents) =>
          session.db.unsafeExecute(
            '''
WITH given AS (SELECT * FROM jsonb_to_recordset(@rows::jsonb) AS g(id bigint,tenant text,
  status text,hidden boolean,severity text,peak text,opened bigint,nanos int,changed int,team text,
  rule text,owner text,parts jsonb)
), team AS (INSERT INTO team SELECT DISTINCT team,team FROM given WHERE team IS NOT NULL
  ON CONFLICT DO NOTHING), added AS (
  INSERT INTO incidents(id,tenant,rule_id,group_digest,lock_key,display_parts,status,
    admission_open,opened_seconds,opened_nanos,snapshot_id,threshold_unit,threshold_count,
    reopen_seconds,version,crossed_version,crossed_seconds,crossed_nanos,current_severity,
    peak_severity,created_at,updated_at,team_id,owner_ref)
  SELECT id,COALESCE(tenant,'default'),COALESCE(rule,'r'),id::text,id,COALESCE(parts,'[]'),COALESCE(status,'open'),true,
    COALESCE(opened,0),COALESCE(nanos,0),'legacy','observations',1,0,1,
    CASE WHEN hidden THEN NULL ELSE 1 END,CASE WHEN hidden THEN NULL ELSE 0 END,
    CASE WHEN hidden THEN NULL ELSE 0 END,severity,peak,@time,@time,team,owner FROM given)
INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
SELECT @time::timestamptz+changed*interval '1 second','incident',id,1,'opened','pipeline'
FROM given WHERE changed IS NOT NULL''',
            parameters: QueryParameters.named({
              'rows': jsonEncode([...incidents]),
              'time': h.now,
            }),
          );

      /// Places an alert with [summary] in [incident], now or in the past.
      Future<void> place(
        int incident,
        String summary, {
        bool active = true,
      }) async {
        await session.db.unsafeExecute(
          '''
INSERT INTO incident_alerts(incident_id,alert_id,rule_id,active,severity,
  first_joined_seconds,first_joined_nanos,last_joined_seconds,last_joined_nanos,
  left_seconds,left_nanos,join_seq)
SELECT id,@alert,rule_id,@active,'warning',0,0,0,0,CASE WHEN NOT @active THEN 1 END,
  CASE WHEN NOT @active THEN 0 END,nextval('incident_join_seq')
FROM incidents WHERE id=@incident''',
          parameters: QueryParameters.named({
            'incident': incident,
            'alert': await h.alertId(summary),
            'active': active,
          }),
        );
      }

      Map<String, Object?> part(
        String? value, {
        bool shortened = false,
        String selector = 'labels.host',
      }) => {
        'selector': selector,
        'value': value,
        'truncated': shortened,
        'digest': false,
      };

      Future<int> activities() async =>
          (await h.rows('SELECT count(*) AS n FROM activity')).single['n']
              as int;

      test('IQ1 Every threshold and status', () async {
        const severities = [
          'critical',
          'error',
          'warning',
          'unknown',
          'info',
          null,
        ];
        var next = 0;
        final stored = [
          for (final status in ['open', 'resolved', 'closed'])
            for (final severity in severities)
              for (final peak in severities)
                {
                  'id': ++next,
                  'status': status,
                  'severity': severity,
                  'peak': peak,
                  'changed': 0,
                },
        ];
        await put(stored);
        await put([
          {'id': 201, 'severity': 'critical', 'hidden': true},
          {'id': 202, 'status': 'resolved', 'peak': 'critical', 'hidden': true},
        ]);
        const accepted = <ConsoleIncidentSeverity, List<String?>>{
          .any: severities,
          .critical: ['critical'],
          .error: ['critical', 'error'],
          .warning: ['critical', 'error', 'warning'],
        };
        final before = await activities();
        for (final status in ConsoleIncidentStatus.values) {
          for (final MapEntry(key: severity, value: levels)
              in accepted.entries) {
            List<String> matching(bool open) => [
              for (final row in stored)
                if ((row['status'] == 'open') == open &&
                    levels.contains(row[open ? 'severity' : 'peak']))
                  '${row['id']}',
            ];
            // The table lists the severities in their order.
            final open = status == .ended ? <String>[] : matching(true);
            final ended = status == .open ? <String>[] : matching(false);
            final found = await snapshot(query: query(status, severity));
            final reason = '${status.name} ${severity.name}';
            expect(ids(found), [...open, ...ended], reason: reason);
            expect(counts(found), (
              36,
              72,
              1,
              1,
              open.length,
              ended.length,
            ), reason: reason);
          }
        }
        expect(await activities(), before);

        await session.db.unsafeExecute(
          "SELECT setval(pg_get_serial_sequence('incidents','id'),300)",
        );
        // A warning that was critical: the current severity decides while it is
        // open, the peak after a close with firing members.
        h.publish([incidentRule('r', count: 1)]);
        await h.fire('worst', t: 1, severity: EventSeverity.critical);
        await h.fire('worst', t: 2, severity: EventSeverity.warning);
        final id = (await h.incidentIds()).last;
        final error = query(.all, .error);
        final critical = query(.all, .critical);
        expect(ids(await snapshot(query: error)), isNot(contains('$id')));
        await h.close(id);
        final closed = (await snapshot(
          query: critical,
        )).rows.singleWhere((row) => row.id == '$id');
        expect(
          (closed.currentSeverity, closed.peakSeverity, closed.firing),
          ('warning', 'critical', 1),
        );
      });

      test('IQ2 A match beyond the default window', () async {
        await put([
          for (var n = 1; n <= 600; n++) {'id': n, 'severity': 'critical'},
          for (var n = 601; n <= 1101; n++)
            {
              'id': n,
              'status': n.isEven ? 'resolved' : 'closed',
              'peak': 'error',
              'changed': n,
            },
          for (final (index, other) in [
            {'hidden': true},
            {'tenant': 'other'},
            {'team': 'red'},
            {'peak': 'warning'},
          ].indexed)
            {
              'id': 1200 + index,
              'status': 'resolved',
              'peak': 'critical',
              'changed': 5000,
              ...other,
            },
        ]);
        expect(ids(await snapshot()), [for (var n = 1; n <= 500; n++) '$n']);
        final found = await snapshot(query: query(.ended, .error));
        expect(ids(found), [for (var n = 1101; n > 601; n--) '$n']);
        expect(counts(found), (600, 502, 0, 1, 0, 501));
      });

      test('IQ3 Three orders with ties', () async {
        await put([
          {'id': 12, 'severity': 'info', 'opened': 1, 'changed': 90},
          for (final id in [10, 9])
            {
              'id': id,
              'severity': 'critical',
              'opened': 50,
              'nanos': 7,
              'changed': 60,
            },
          {
            'id': 11,
            'severity': 'warning',
            'opened': 50,
            'nanos': 8,
            'changed': 55,
          },
        ]);
        Future<void> orders() async {
          for (final (sort, order) in <(ConsoleIncidentSort, List<String>)>[
            (.severity, ['9', '10', '11', '12']),
            (.newest, ['11', '9', '10', '12']),
            (.changed, ['12', '9', '10', '11']),
          ]) {
            expect(
              ids(await snapshot(query: query(.all, .any, sort))),
              order,
              reason: sort.name,
            );
          }
        }

        await orders();
        await activity(11, 2, 'note_added');
        await activity(10, 2, 'test_new_unclassified_kind');
        await orders();
      });

      test('IQ4 Ended fill and null times', () async {
        await put([
          for (var n = 1; n <= 499; n++) {'id': n, 'severity': 'warning'},
          {'id': 1000, 'status': 'resolved', 'changed': 9},
          {'id': 999, 'status': 'closed', 'changed': 9},
          {'id': 998, 'status': 'resolved'},
        ]);
        final ended = await snapshot(query: query(.ended));
        expect(ids(ended), ['999', '1000', '998']);
        expect(ended.rows.last.lastChange, isNull);
        expect(counts(ended), (499, 3, 0, 0, 0, 3));
        final open = [for (var n = 1; n <= 499; n++) '$n'];
        for (final sort in ConsoleIncidentSort.values) {
          final all = await snapshot(query: query(.all, .any, sort));
          expect(ids(all), [...open, '999'], reason: sort.name);
          expect(counts(all), (499, 3, 0, 0, 499, 3));
        }
        for (final id in [500, 501]) {
          await put([
            {'id': id, 'severity': 'warning'},
          ]);
          for (final sort in ConsoleIncidentSort.values) {
            final full = await snapshot(query: query(.all, .any, sort));
            expect(ids(full), [...open, '500'], reason: sort.name);
            expect(counts(full), (id, 3, 0, 0, id, 3));
          }
        }
      });

      test('IQ9 Hidden competitors', () async {
        final outsider = await addReader(session);
        final admin = await addReader(session, role: .admin);
        await grant(viewer, 'blue', 'viewer');
        await put([
          {'id': 1, 'severity': 'warning', 'opened': 5, 'changed': 5},
          {'id': 2, 'severity': 'error', 'opened': 4, 'changed': 6},
          {'id': 3, 'status': 'closed', 'peak': 'error', 'changed': 5},
        ]);
        final queries = [
          for (final sort in ConsoleIncidentSort.values)
            for (final severity in <ConsoleIncidentSeverity>[.any, .error])
              query(.all, severity, sort),
        ];
        Future<List<Object>> seen(PersonRow by) async => [
          for (final query in queries)
            await snapshot(by: by, query: query).then(
              (s) => '${[...ids(s)]} ${counts(s)}',
            ),
        ];
        final alone = await seen(outsider);
        expect(await seen(viewer), alone);

        // Every hidden incident would come first, and they fill the window.
        await put([
          for (final (team, first) in [('blue', 100), ('red', 1000)])
            for (var n = first; n < first + 300; n++)
              {
                'id': n,
                'team': team,
                'severity': 'critical',
                'opened': 90,
                'changed': 90,
              },
          for (final (index, team) in ['blue', 'red'].indexed)
            {
              'id': 2000 + index,
              'team': team,
              'status': 'resolved',
              'peak': 'critical',
              'changed': 95,
            },
        ]);
        expect(await seen(outsider), alone);
        for (final query in queries) {
          final own = await snapshot(query: query);
          final more = query.severity == .any ? 2 : 1;
          expect(counts(own), (302, 2, 0, 0, 300 + more, 2));
          expect(ids(own).take(300), [for (var n = 100; n < 400; n++) '$n']);
          expect(ids(own).skip(300 + more), ['2000', '3']);
          final all = await snapshot(by: admin, query: query);
          expect(counts(all), (602, 3, 0, 0, 600 + more, 3));
          expect(ids(all), [
            for (var n = 100; n < 400; n++) '$n',
            for (var n = 1000; n < 1200; n++) '$n',
          ]);
        }

        // Many teams need no more statements, and a lost role counts at once.
        Future<int> statements() async {
          final counted = CountingSession(session);
          await reader.run(
            counted,
            (sql) => IncidentConsoleReader(
              sql,
              teamReader(viewer),
            ).snapshot(queries.last),
          );
          await counted.close();
          return counted.statements;
        }

        final one = await statements();
        await session.db.unsafeSimpleExecute('''
INSERT INTO team SELECT 'team'||n,'Team' FROM generate_series(1,1000) n;
INSERT INTO team_member SELECT '${viewer.id}','team'||n,'viewer'
FROM generate_series(1,50) n;
''');
        expect(await statements(), one);
        await grant(viewer, 'blue', null);
        expect(await seen(viewer), alone);
      });

      test('SG2 Literal text and departed alerts', () async {
        final alex = await PersonRow.db.insertRow(
          session,
          PersonRow(
            authUserId: const Uuid().v4obj(),
            email: 'alex@example.test',
            role: .viewer,
            active: false,
          ),
        );
        await put([
          {
            'id': 1042,
            'rule': 'disk-pressure',
            'owner': 'person:${alex.id}',
            'parts': [part('web-30'), part('KÖLN')],
          },
          {
            'id': 2000,
            'parts': [part('95XXfull')],
          },
          for (var n = 3500; n < 4000; n++) {'id': n, 'severity': 'critical'},
        ]);
        await place(1042, 'Disk 95%_full', active: false);
        await place(1042, 'Pump 95%_full', active: false);
        await place(1042, 'Pump low');
        await place(2000, 'Pump high', active: false);
        for (final (text, wanted) in <(String, Map<String, bool?>)>[
          ('042', {'1042': null}),
          (' PRESSURE ', {'1042': null}),
          ('WEB-30', {'1042': null}),
          ('alex@', {'1042': null}),
          ('sk', {'1042': null}),
          ('95%_FULL', {'1042': false}),
          ('%_', {'1042': false}),
          (r'\', {}),
          ('pump', {'1042': true, '2000': false}),
          ('absent', {}),
        ]) {
          for (final sort in ConsoleIncidentSort.values) {
            final found = await snapshot(query: search(text, sort: sort));
            expect(ids(found), wanted.keys, reason: text);
            expect(
              found.summaryMatches,
              {...wanted}..removeWhere((_, current) => current == null),
              reason: text,
            );
            expect(counts(found), (502, 0, 0, 0, wanted.length, 0));
          }
        }

        // The database decides about letters outside A to Z.
        final [folds as bool] = (await session.db.unsafeQuery(
          "SELECT lower('KÖLN')='köln'",
        )).single;
        expect(ids(await snapshot(query: search('köln'))), [
          if (folds) '1042',
        ]);
        expect(ids(await snapshot(query: search('KÖLN'))), ['1042']);
        for (final (rule, lowered) in [('C', false), ('en_US.utf8', true)]) {
          final [exists as bool] = (await session.db.unsafeQuery(
            "SELECT EXISTS(SELECT 1 FROM pg_collation WHERE collname='$rule')",
          )).single;
          if (!exists) continue;
          final [same as bool] = (await session.db.unsafeQuery(
            '''SELECT strpos(lower('KÖLN' COLLATE "$rule"),'''
            '''lower('köln' COLLATE "$rule"))>0''',
          )).single;
          expect(same, lowered, reason: rule);
        }
      });

      test('SG3 A field is not a document', () async {
        final owner = await person('sam');
        await put([
          {
            'id': 11,
            'team': 'blue',
            'owner': 'person:${owner.id}',
            'parts': [
              part('north', selector: 'labels.site'),
              part('south', shortened: true),
              part(null),
            ],
          },
          {'id': 12, 'status': 'closed', 'peak': 'error'},
          {'id': 13, 'hidden': true},
        ]);
        await grant(viewer, 'blue', 'viewer');
        await place(11, 'Fan stopped');
        await place(13, 'Uncrossed');
        await session.db.unsafeExecute(
          "UPDATE incidents SET group_namespace='secret-space',"
          "closed_by='secret-closer'",
        );
        await session.db.unsafeExecute(
          "UPDATE alerts SET \"generatorUrl\"='http://secret-url.test'",
        );
        await activity(11, 2, 'secret-kind');
        await session.db.unsafeExecute(
          'INSERT INTO incident_notes(incident_id,note_version,actor_ref,created_at,body) '
          "VALUES (11,1,'secret-author',now(),'secret-note')",
        );
        for (final text in [
          'secret',
          'labels',
          'site',
          'selector',
          'value',
          'false',
          'blue',
          'person:',
          '${owner.id}',
          'northsouth',
          'north, ',
          'south… (shortened)',
          'uncrossed',
          'test',
        ]) {
          final found = await snapshot(query: search(text));
          // The displayed owner is an address under example.test.
          expect(ids(found), text == 'test' ? ['11'] : isEmpty, reason: text);
          expect(found.summaryMatches, isEmpty);
          expect(counts(found), (1, 1, 1, 0, text == 'test' ? 1 : 0, 0));
        }
        expect((await snapshot(query: search('fan'))).summaryMatches, {
          '11': true,
        });

        final cases = searchCases()['text']!;
        for (final row in cases) {
          final raw = '${row['raw']}' * (row['times'] as int? ?? 1);
          final failure = row['text'] == null ? 'invalid_q' : null;
          expect(refusal(search(raw)), failure, reason: jsonEncode(raw));
        }
        await put([
          {
            'id': 14,
            'parts': [part('𝓐' * 128)],
          },
        ]);
        expect(ids(await snapshot(query: search('𝓐' * 128))), ['14']);
      });

      test('SG4 Exact opening bounds', () async {
        const middle = '2026-12-30T13:10:00Z';
        final seconds = EventTimestamp.parse(middle).seconds;
        await put([
          for (final (id, second, nanos) in [
            (1, seconds - 1, 999999999),
            (2, seconds, 0),
            (3, seconds, 1),
          ]) ...[
            {'id': id, 'severity': 'error', 'opened': second, 'nanos': nanos},
            {
              'id': id + 10,
              'status': 'resolved',
              'severity': 'info',
              'peak': 'error',
              'opened': second,
              'nanos': nanos,
              'changed': id,
            },
          ],
        ]);
        await session.db.unsafeExecute(
          'UPDATE incidents SET reopened_seconds=0,reopened_nanos=0,'
          'prior_resolved_seconds=0,prior_resolved_nanos=0,crossed_seconds=2',
        );
        for (final id in [1, 2, 3, 11, 12, 13]) {
          await place(id, 'Same text $id');
        }
        const from = '2026-12-30T14:10:00+01:00';
        for (final (from, until, open) in [
          (from, null, [2, 3]),
          (null, middle, [1]),
          (from, '2026-12-30T13:10:00.000000001Z', [2]),
          (from, '2026-12-30T13:10:00.000000002Z', [2, 3]),
        ]) {
          for (final text in [null, 'same']) {
            for (final severity in <ConsoleIncidentSeverity>[.any, .error]) {
              final found = await snapshot(
                query: search(
                  text,
                  from: from,
                  until: until,
                  severity: severity,
                  sort: .newest,
                ),
              );
              expect(ids(found), [
                for (final id in open.reversed) '$id',
                for (final id in open.reversed) '${id + 10}',
              ]);
              expect(counts(found), (3, 3, 0, 0, open.length, open.length));
              expect(found.summaryMatches, {
                if (text != null)
                  for (final id in open) ...{'$id': true, '${id + 10}': true},
              });
            }
          }
        }
        for (final row in searchCases()['times']!) {
          final raw = row['raw'] as String;
          final bad = row['utc'] == null;
          expect(
            (
              refusal(search(null, from: raw)),
              refusal(search('a', until: raw)),
            ),
            bad ? ('invalid_from', 'invalid_until') : (null, null),
            reason: raw,
          );
        }
        for (final row in searchCases()['ranges']!) {
          final range = search(
            null,
            from: row['from'] as String,
            until: row['until'] as String,
          );
          expect(
            refusal(range),
            row['valid'] == true ? null : 'until_not_after_from',
            reason: '$row',
          );
        }
      });

      test('SG7 A scoped window without an event', () async {
        final fan = search('fan', from: '1970-01-01T00:00:00Z');
        await put([
          {'id': 1, 'severity': 'error', 'changed': 0},
          {'id': 2, 'severity': 'warning', 'changed': 0},
          {
            'id': 3,
            'parts': [part('fan-3')],
          },
          {'id': 4, 'hidden': true},
        ]);
        await place(1, 'Fan one');
        await place(2, 'Two', active: false);
        await place(3, 'Fan three');
        await waitForSetupActivity();
        final start = FeedCursor.parse((await snapshot(query: fan)).cursor);
        Future<
          (ConsoleIncidentSnapshot, ConsoleIncidentFeed, ConsoleIncidentFeed)
        >
        views(IncidentReadSql sql, FeedCursor from) async {
          final reader = IncidentConsoleReader(sql, teamReader(viewer));
          return (
            await reader.snapshot(fan),
            await reader.feed(from, 100, fan),
            await reader.feed(from, 100),
          );
        }

        final viewed = Completer<void>();
        final release = Completer<void>();
        final held = reader.run(session, (sql) async {
          await sql.query('SELECT 1');
          viewed.complete();
          await release.future;
          return views(sql, start);
        });
        try {
          await viewed.future;
          await session.db.unsafeExecute(
            "UPDATE alerts SET summary=CASE summary WHEN 'Two' THEN 'Fan two' "
            "ELSE 'One' END WHERE summary IN ('Two','Fan one')",
          );
        } finally {
          release.complete();
        }
        for (final (view, rows, reasons) in [
          (await held, ['3', '1'], {'1': true}),
          (
            await reader.run(session, (sql) => views(sql, start)),
            ['3', '2'],
            {'2': false},
          ),
        ]) {
          final (list, page, plain) = view;
          for (final window in [list, page.window]) {
            expect(ids(window), unorderedEquals(rows));
            expect(window.summaryMatches, reasons);
            expect(counts(window), (3, 0, 1, 0, 2, 0));
          }
          expect(page.entries, isEmpty);
          expect(plain.window.summaryMatches, isEmpty);
          expect(totals(plain.window), totals(page.window));
          expect(
            page.window.rows.map((row) => row.version),
            everyElement('1'),
          );
        }

        // Updates outside the window carry no reason of their own.
        final all = await reader.run(
          session,
          (sql) => views(sql, FeedCursor.parse('v1.0.0')),
        );
        final (_, page, plain) = all;
        Object ledger(ConsoleIncidentFeed page) => [
          page.entries.map((entry) => entry.toJson()).toList(),
          page.updates.map((row) => row.toJson()).toList(),
          (page.more, page.heldBack, page.window.cursor),
          (page.window.accessStamp, page.window.hasRules),
        ];
        expect(ledger(page), ledger(plain));
        expect(page.updates.map((row) => row.id), ['1', '2']);
        expect(page.window.summaryMatches, {'2': false});
      });

      test('SG8 No hidden influence', () async {
        await put([
          {
            'id': 1,
            'severity': 'warning',
            'parts': [part('db-1')],
          },
          {'id': 2, 'severity': 'info'},
          for (var n = 10; n < 510; n++) {'id': n, 'status': 'closed'},
          {'id': 600, 'team': 'red'},
        ]);
        await place(2, 'DB slow', active: false);
        for (final n in [10, 509]) {
          await place(n, 'db $n');
        }
        final admin = await addReader(session, role: .admin);
        final queries = [
          for (final text in ['db', 'guess', 'hidden-owner'])
            for (final sort in ConsoleIncidentSort.values)
              search(text, sort: sort, from: '1970-01-01T00:00:00Z'),
        ];
        Future<List<Object>> seen(PersonRow by) async => [
          for (final query in queries)
            await snapshot(by: by, query: query).then(
              (s) => '${[...ids(s)]} ${counts(s)} ${s.summaryMatches}',
            ),
        ];
        final alone = await seen(viewer);
        expect(alone.first, contains('[1, 2, 10, 509]'));
        await put([
          for (var n = 1000; n < 1600; n++)
            {
              'id': n,
              'team': 'red',
              'severity': 'critical',
              'opened': 90,
              'changed': 90,
              'owner': 'hidden-owner',
              'parts': [part('guess')],
            },
        ]);
        // One alert is in a readable and in a hidden incident.
        await place(1000, 'DB slow');
        await place(1001, 'guess');
        expect(await seen(viewer), alone);
        final hidden = await snapshot(by: admin, query: search('guess'));
        expect(counts(hidden), (603, 500, 0, 0, 600, 0));
        expect(ids(hidden), hasLength(500));

        await grant(viewer, 'red', 'viewer');
        final own = await snapshot(query: search('hidden-owner'));
        expect(own.matchedOpen, 600);
        final granted = await snapshot(query: search('db'));
        expect(ids(granted), ['1000', '1', '2', '10', '509']);
        expect(granted.summaryMatches, {
          '1000': true,
          '2': false,
          '10': true,
          '509': true,
        });
        await grant(viewer, 'red', null);
        expect(await seen(viewer), alone);
        final denied = await reader.run(
          session,
          (sql) => IncidentConsoleReader(
            sql,
            teamReader(admin, const NoAccess()),
          ).snapshot(search('db')),
        );
        expect([...denied.rows, ...?denied.summaryMatches?.keys], isEmpty);
        expect(counts(denied), (0, 0, 0, 0, 0, 0));
      });

      test('SG2 Omissions on both sides of 500', () async {
        await put([
          for (var n = 1; n <= 499; n++)
            {
              'id': n,
              'severity': 'warning',
              'parts': [part('cut')],
            },
          for (final id in [900, 901]) {'id': id, 'status': 'closed'},
        ]);
        await place(900, 'Cut one');
        await place(901, 'Cut two', active: false);
        final open = [for (var n = 1; n <= 499; n++) '$n'];
        for (final (id, rows, reasons) in [
          (499, [...open, '900'], {'900': true}),
          (500, [...open, '500'], <String, bool>{}),
          (501, [...open, '500'], <String, bool>{}),
        ]) {
          if (id > 499) {
            await put([
              {
                'id': id,
                'severity': 'warning',
                'parts': [part('cut')],
              },
            ]);
          }
          for (final sort in ConsoleIncidentSort.values) {
            final found = await snapshot(query: search('cut', sort: sort));
            expect(ids(found), rows);
            expect(counts(found), (id, 2, 0, 0, id, 2));
            expect(found.summaryMatches, reasons);
          }
        }
      });

      test('SG6 Groups across the cut', () async {
        final admin = await addReader(session, role: .admin);
        await put([
          for (var n = 0; n < 503; n++)
            {
              'id': 3000 + n,
              'severity': 'error',
              'opened': 9000 - n,
              'changed': 9000 - n,
              'team': n < 498 ? 'storage' : (n < 502 ? 'net' : 'support'),
              'parts': [part('app-$n')],
            },
          for (var n = 0; n < 12; n++)
            {
              'id': 4000 + n,
              'status': 'resolved',
              'changed': n,
              'team': 'storage',
              'parts': [part('app-ended')],
            },
        ]);

        /// Expects the same window with and without teams, and [sizes] as the
        /// teams with an open row in it.
        Future<void> cut(int open, Map<String, int> sizes) async {
          for (final text in [null, 'app']) {
            for (final sort in ConsoleIncidentSort.values) {
              final reason = '$open $text ${sort.name}';
              final flat = await snapshot(
                by: admin,
                query: search(text, sort: sort),
              );
              final found = await snapshot(
                by: admin,
                query: search(text, sort: sort, group: .team),
              );
              expect(ids(found), ids(flat), reason: reason);
              expect(ids(found), [
                for (var n = 0; n < open && n < 500; n++) '${3000 + n}',
                if (open == 499) '3499',
              ], reason: reason);
              final ended = 515 - open;
              expect(counts(found), (open, ended, 0, 0, open, ended));
              expect(found.summaryMatches, flat.summaryMatches);
              final shown = found.rows.where((row) => row.status == 'open');
              expect({for (final row in shown) row.teamKey}, sizes.keys);
              expect(found.groupCounts, {
                for (final row in shown) row.id: sizes[row.teamKey],
              }, reason: reason);
            }
          }
        }

        await cut(503, {'storage': 498, 'net': 4});
        await session.db.unsafeExecute(
          "UPDATE incidents SET team_id='net' WHERE id=3502",
        );
        await cut(503, {'storage': 498, 'net': 5});
        await session.db.unsafeExecute(
          "UPDATE incidents SET team_id='storage'",
        );
        for (final open in [501, 500, 499]) {
          await session.db.unsafeExecute(
            "UPDATE incidents SET status='closed' "
            'WHERE id BETWEEN ${3000 + open} AND 3999',
          );
          await cut(open, {'storage': open});
        }
        final ended = await snapshot(
          by: admin,
          query: search(null, status: .ended, group: .team),
        );
        expect(ended.groupCounts, isEmpty);
        expect(ended.rows.map((row) => row.teamKey), everyElement('storage'));
      });

      test('NF3 Assignments and shortcuts', () async {
        final admin = await addReader(session, role: .admin);
        final gone = await person('gone');
        final me = '${viewer.id}';
        await put([
          {'id': 1, 'team': 'storage', 'owner': 'person:${admin.id}'},
          {'id': 2, 'team': 'network'},
          {'id': 3, 'owner': 'person:$me'},
          {'id': 4, 'team': 'none', 'owner': 'person:${gone.id}'},
          {'id': 5, 'team': 'mine', 'owner': me},
          {
            'id': 6,
            'opened': 100,
            'parts': [part('disk')],
          },
          {'id': 7, 'owner': 'person:${namedSource(9)}'},
          {'id': 8, 'team': 'network', 'owner': 'person:${me.toUpperCase()}'},
          {'id': 9, 'status': 'resolved'},
          {
            'id': 10,
            'opened': 100,
            'owner': 'machine',
            'parts': [part('disk')],
          },
        ]);
        await grant(admin, 'storage', 'viewer');
        await grant(viewer, 'network', 'operator');
        await session.db.unsafeExecute(
          "UPDATE person SET active=false WHERE email='gone@example.test'",
        );
        await session.db.unsafeExecute(
          "UPDATE team SET name='No team' WHERE key IN ('none','network')",
        );
        // The team of an alert decides nothing here.
        await place(2, 'alert');
        await session.db.unsafeExecute("UPDATE alerts SET team_id='storage'");

        final disk = search(
          'disk',
          from: '1970-01-01T00:01:40Z',
          until: '1970-01-01T00:01:41Z',
          group: .team,
          team: 'none',
          owner: 'free',
        );
        for (final (query, readers) in [
          (search(null, team: 'mine'), [(admin, '1'), (viewer, '2 8')]),
          (
            search(null, team: 'none'),
            [(admin, '10 3 6 7 9'), (viewer, '10 3 6 7 9')],
          ),
          (search(null, team: 'key:storage'), [(admin, '1'), (viewer, '')]),
          (search(null, team: 'key:none'), [(admin, '4'), (viewer, '')]),
          (search(null, team: 'key:mine'), [(admin, '5')]),
          (search(null, team: 'key:Storage'), [(admin, '')]),
          (search(null, owner: 'me'), [(admin, '1'), (viewer, '3')]),
          (search(null, owner: me), [(admin, '3'), (viewer, '3')]),
          (search(null, owner: 'free'), [(admin, '2 6 9'), (viewer, '2 6 9')]),
          (search(null, owner: '${gone.id}'), [(admin, '4'), (viewer, '')]),
          (search(null, owner: namedSource(9)), [(admin, ''), (viewer, '')]),
          (disk, [(admin, '6'), (viewer, '6')]),
        ]) {
          for (final (by, matches) in readers) {
            final (rows, _) = await found(query, by: by);
            expect(rows.join(' '), matches, reason: '$query ${by.role}');
          }
        }
        expect((await snapshot(query: disk)).groupCounts, {'6': 1});
      });

      test('NF4 Rule and member identity', () async {
        await put([
          {'id': 1, 'rule': 'disk', 'severity': 'error'},
          {'id': 2, 'rule': 'disk-pressure'},
          {'id': 3, 'rule': 'disk'},
        ]);
        await session.db.unsafeExecute(
          "UPDATE incidents SET group_namespace='${namedSource(0)}'",
        );
        for (final (incident, source, name, active) in [
          (1, 0, 'first', false),
          (1, 0, 'second', false),
          (1, 1, 'needle', true),
          (3, 1, 'third', true),
        ]) {
          await place(incident, name, active: active);
          await from(source, name);
        }
        // Only source 1 is still configured.
        await publishSourceNames(session, {namedSource(1): 'west'});
        final gone = 'source ${namedSource(0)} ${namedSource(0)}';
        final west = 'source ${namedSource(1)} west';
        for (final (query, rows, names) in [
          (search(null, rule: 'disk'), '1 3', ['rule disk disk']),
          (search(null, rule: 'Disk'), '', isEmpty),
          (search(null, source: namedSource(0)), '1', [gone]),
          (search(null, source: namedSource(1)), '1 3', [west]),
          (search(null, source: namedSource(2)), '', isEmpty),
          (
            search(null, source: namedSource(0), rule: 'disk-pressure'),
            '',
            ['rule disk-pressure disk-pressure', gone],
          ),
          (search('needle', source: namedSource(0)), '1', [gone]),
          (search('third', source: namedSource(0)), '', [gone]),
        ]) {
          final (matches, selected) = await found(query);
          expect(matches.join(' '), rows, reason: '$query');
          expect(selected, names, reason: '$query');
        }
        for (final (text, source, reason) in [
          (null, 0, isEmpty),
          ('needle', 0, {'1': true}),
          ('second', 1, {'1': false}),
        ]) {
          final list = await snapshot(
            query: search(text, source: namedSource(source)),
          );
          expect(list.summaryMatches, reason);
        }
      });

      test('NF5 Both paths and the cut', () async {
        final owner = 'person:${viewer.id}';
        await put([
          for (var n = 0; n < 501; n++)
            {
              'id': 3000 + n,
              'team': 'full',
              'severity': 'warning',
              'peak': 'warning',
              'opened': 9000 - n,
              'changed': 9000 - n,
              'owner': owner,
              'rule': 'disk',
              'parts': [part('app')],
            },
          // Each misses one restriction and would come before all matches.
          for (var n = 0; n < 1000; n++)
            {
              'id': 5000 + n,
              'team': n % 5 == 0 ? 'other' : 'full',
              'severity': n % 5 == 1 ? 'info' : 'critical',
              'opened': n % 5 == 2 ? 20000 : 9100,
              'changed': 9100,
              'owner': n % 5 == 3 ? null : owner,
              'rule': n % 5 == 4 ? 'disk-pressure' : 'disk',
              'parts': [part('app')],
            },
        ]);
        await grant(viewer, 'full', 'viewer');
        await grant(viewer, 'other', 'viewer');
        await place(3000, 'shared');
        await from(0, 'shared');
        await session.db.unsafeExecute(
          'INSERT INTO incident_alerts(incident_id,alert_id,rule_id,active,'
          'severity,first_joined_seconds,first_joined_nanos,last_joined_seconds,'
          'last_joined_nanos,left_seconds,left_nanos,join_seq) '
          "SELECT i.id,alert_id,i.rule_id,false,'warning',0,0,0,0,1,0,i.id "
          'FROM incidents i,incident_alerts WHERE i.id<>3000',
        );
        Future<void> cut(int open, List<String> ended) async {
          for (final text in [null, 'app']) {
            for (final source in [null, namedSource(0)]) {
              for (final (index, sort) in ConsoleIncidentSort.values.indexed) {
                Future<ConsoleIncidentSnapshot> read(
                  ConsoleIncidentStatus status,
                ) => snapshot(
                  query: search(
                    text,
                    status: status,
                    severity: .warning,
                    until: '1970-01-01T02:35:00Z',
                    sort: sort,
                    group: ConsoleIncidentGroup.values[index],
                    team: 'key:full',
                    owner: '${viewer.id}',
                    rule: 'disk',
                    source: source,
                  ),
                );
                final reason = '$open $text $source ${sort.name}';
                final list = await read(.all);
                expect(ids(list), [
                  for (var n = 0; n < 500; n++) '${3000 + n}',
                ], reason: reason);
                expect(
                  counts(list),
                  (1000 + open, ended.length, 0, 0, open, ended.length),
                  reason: reason,
                );
                expect(list.groupCounts, {
                  for (var n = 0; n < open && n < 500; n++) '${3000 + n}': open,
                }, reason: reason);
                final past = await read(.ended);
                expect(ids(past), ended, reason: reason);
                expect(past.groupCounts, isEmpty);
              }
            }
          }
        }

        await cut(501, const []);
        await session.db.unsafeExecute(
          "UPDATE incidents SET status='closed' WHERE id IN (3499,3500)",
        );
        await cut(499, ['3499', '3500']);
      });

      test('NF9 No hidden competitors', () async {
        Map<String, Object?> incident(int id, String? team, String name) => {
          'id': id,
          'team': team,
          'rule': '$name-rule',
          'severity': 'error',
          'peak': 'error',
        };
        final blue = await person('blue');
        final green = await person('green');
        await put([
          {...incident(1, 'blue', 'blue'), 'owner': 'person:${blue.id}'},
          {...incident(2, null, 'public'), 'status': 'resolved'},
          // Readable, but below its threshold.
          {...incident(3, null, 'waiting'), 'hidden': true},
        ]);
        await place(1, 'blue');
        await from(0, 'blue');
        await place(3, 'waiting');
        await from(1, 'waiting');
        await grant(viewer, 'blue', 'viewer');
        await publishSourceNames(session, {namedSource(0): 'west'});
        final values = [
          for (final name in ['blue', 'green', 'absent'])
            search(null, team: 'key:$name'),
          for (final id in [blue.id, green.id, namedSource(9)])
            search(null, owner: '$id'),
          for (final name in ['blue', 'green', 'waiting', 'absent'])
            search(null, rule: '$name-rule'),
          for (var n = 0; n < 4; n++) search(null, source: namedSource(n)),
          for (final text in [null, 'e']) ...[
            search(text, team: 'mine'),
            search(text, team: 'none', group: .rule),
            search(text, owner: 'free', source: namedSource(0)),
          ],
        ];
        Future<List<Object?>> seen() async => [
          for (final query in values)
            (await snapshot(query: query)).toJson()..remove('cursor'),
          for (final kind in ConsoleChoiceKind.values)
            for (final prefix in ['', 'b', 'blue', 'w', 'abcdef'])
              (await choices(kind, prefix)).toJson(),
        ];
        final before = await seen();
        expect(
          [
            for (final query in values.take(14))
              (await found(query)).$2!.length,
          ],
          [1, 0, 0, 1, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
        );

        await put([
          for (var n = 0; n < 60; n++)
            {...incident(100 + n, 'green', 'a$n'), 'peak': 'critical'},
          {...incident(200, 'green', 'green'), 'owner': 'person:${green.id}'},
          {...incident(201, 'green', 'blue'), 'owner': 'person:${blue.id}'},
          {...incident(202, 'green', 'green'), 'hidden': true},
          {...incident(203, null, 'green'), 'tenant': 'other'},
        ]);
        await session.db.unsafeExecute(
          "UPDATE team SET name='blue' WHERE key='green'",
        );
        for (final (index, incident) in [200, 201, 203].indexed) {
          await place(incident, 'hidden-$index');
          await from(index == 0 ? 2 : 0, 'hidden-$index');
        }
        await place(3, 'waiting too');
        await from(3, 'waiting too');
        await publishSourceNames(session, {
          namedSource(0): 'west',
          namedSource(1): 'west',
          namedSource(2): 'west',
        });
        expect(await seen(), before);
      });

      test('NF11 Quiet and empty windows', () async {
        final owner = await person('ada');
        await put([
          {
            'id': 1,
            'team': 'blue',
            'owner': 'person:${owner.id}',
            'rule': 'disk',
            'severity': 'warning',
            'changed': 0,
          },
          {'id': 2, 'severity': 'critical', 'changed': 0},
        ]);
        await place(1, 'alert');
        await from(0, 'alert');
        await grant(viewer, 'blue', 'viewer');
        await publishSourceNames(session, {namedSource(0): 'west'});
        await waitForSetupActivity();
        final end = (await snapshot()).cursor;
        final chosen = search(
          null,
          severity: .critical,
          team: 'key:blue',
          owner: '${owner.id}',
          rule: 'disk',
          source: namedSource(0),
        );

        /// Expects [names] on an empty window, whatever the call.
        Future<void> shows(
          ConsoleIncidentQuery query,
          List<String>? names, [
          int rows = 0,
        ]) async {
          Object ledger(ConsoleIncidentFeed page) => [
            [for (final entry in page.entries) entry.toJson()],
            [for (final row in page.updates) row.toJson()],
            (page.more, page.heldBack, page.window.cursor),
          ];
          for (final cursor in ['v1.0.0', end]) {
            final (list, page, plain) = await read(
              (r) async => (
                await r.snapshot(query),
                await r.feed(FeedCursor.parse(cursor), 100, query),
                await r.feed(FeedCursor.parse(cursor), 100),
              ),
            );
            for (final window in [list, page.window]) {
              expect(window.rows, hasLength(rows));
              expect(
                window.selectedNames
                    ?.map((n) => '${n.kind.name} ${n.id} ${n.label}')
                    .toList(),
                names,
              );
              expect(window.accessStamp, plain.window.accessStamp);
            }
            expect(plain.window.selectedNames, isNull);
            expect(ledger(page), ledger(plain));
          }
        }

        List<String> names(String team, String source) => [
          'team blue $team',
          'owner ${owner.id} ada@example.test',
          'rule disk disk',
          'source ${namedSource(0)} $source',
        ];
        await shows(chosen, names('blue', 'west'));
        await session.db.unsafeExecute("UPDATE team SET name='Renamed'");
        await session.db.unsafeExecute(
          "UPDATE person SET active=false WHERE id='${owner.id}'",
        );
        await publishSourceNames(session, {namedSource(0): 'east'});
        await shows(chosen, names('Renamed', 'east'));
        await shows(search(null, severity: .critical), null, 1);
        for (final (team, holder) in [
          ('mine', null),
          ('none', 'me'),
          (null, 'free'),
        ]) {
          await shows(
            search('absent', team: team, owner: holder),
            const [],
          );
        }
        await addTeams([('quiet-team', 'Quiet')]);
        await session.db.unsafeExecute(
          "UPDATE incidents SET owner_ref=NULL,team_id='quiet-team' WHERE id=1",
        );
        await shows(chosen, ['team blue Renamed']);
        await grant(viewer, 'blue', null);
        await shows(chosen, const []);
      });

      Future<void> saveViews(
        PersonRow person,
        Map<String, String> views,
      ) => session.db.unsafeExecute(
        'INSERT INTO incident_view (person_id,name,description) '
        'SELECT @person::uuid,key,value FROM jsonb_each_text(@views::jsonb)',
        parameters: QueryParameters.named({
          'person': person.id!.uuid,
          'views': jsonEncode(views),
        }),
      );

      test('PV11 Private projection', () async {
        final admin = await addReader(session, role: .admin);
        final other = await addReader(session);
        await saveViews(viewer, {
          'beta': '/incidents?q=beta',
          'Alpha': '/incidents?q=alpha',
          '\u00c4rger': '/incidents?q=aerger',
          '\u00e4hnlich': 'not an address',
          for (var n = 0; n < 6; n++) 'View $n': '/incidents?q=$n',
        });
        await saveViews(admin, {'beta': '/incidents?st=open'});
        final sorted = [
          'Alpha',
          'beta',
          for (var n = 0; n < 6; n++) 'View $n',
          '\u00e4hnlich',
          '\u00c4rger',
        ];
        List<String> shown(ConsoleIncidentSnapshot window) => [
          for (final view in window.savedViews!) view.name,
        ];

        final start = await snapshot();
        expect(start.rows, isEmpty);
        for (final (by, names) in [
          (viewer, sorted),
          (admin, ['beta']),
          (other, const <String>[]),
        ]) {
          expect(shown(await snapshot(by: by)), names);
          expect(shown((await feed(start.cursor, by: by)).window), names);
        }
        final [mine] = (await snapshot(by: admin)).savedViews!;
        expect(mine.description, '/incidents?st=open');
        expect(Uuid.isValidUUID(fromString: mine.id), isTrue);

        // A read that has begun keeps its set while another device edits it.
        await read((r) async {
          final before = await r.snapshot();
          await session.db.unsafeExecute(
            "DELETE FROM incident_view WHERE name='beta'",
          );
          final after = await r.feed(FeedCursor.parse(start.cursor), 100);
          expect(shown(after.window), shown(before));
        });
        final after = await feed(start.cursor);
        expect(shown(after.window), [...sorted]..remove('beta'));
        expect(after.entries, isEmpty);
        expect(after.window.accessStamp, start.accessStamp);
        expect((await snapshot(by: admin)).savedViews, isEmpty);
      });

      test('PV12 Bounded projection', () async {
        await put([
          for (var id = 1; id < 4; id++)
            {'id': id, 'rule': 'disk', 'changed': 0},
        ]);
        await place(1, 'alert');
        await from(0, 'alert');
        await waitForSetupActivity();
        // Keeps the plans, and so the numbers of searches, the same.
        await session.db.unsafeExecute('ANALYZE');
        final cursor = (await snapshot()).cursor;
        final queries = [
          search(null, source: namedSource(0), group: .rule),
          search('absent'),
          search(null, rule: 'absent'),
        ];

        /// How often each table was searched, and the rest of the answer.
        Future<(Map<String, int>, Object?)> answer(
          ConsoleIncidentQuery query,
          int views, {
          required bool list,
        }) => reader.run(session, (sql) async {
          Future<Map<String, int>> searched() async => {
            for (final row in await sql.query(
              'SELECT relname::text,seq_scan+COALESCE(idx_scan,0) '
              'FROM pg_stat_xact_user_tables',
            ))
              row[0] as String: row[1] as int,
          };
          final before = await searched();
          final console = IncidentConsoleReader(sql, teamReader(viewer));
          final page = list
              ? null
              : await console.feed(FeedCursor.parse(cursor), 100, query);
          final window = page?.window ?? await console.snapshot(query);
          expect(window.savedViews, hasLength(views));
          final after = await searched();
          return (
            {
              for (final MapEntry(:key, :value) in after.entries)
                if (value - (before[key] ?? 0) case final count when count > 0)
                  key: count,
            },
            jsonDecode(
              jsonEncode([
                window.copyWith(savedViews: null, cursor: '').toJson(),
                page?.entries,
                page?.updates,
                page?.more,
                page?.heldBack,
              ]),
            ),
          );
        });

        Future<List<(Map<String, int>, Object?)>> answers(int views) async => [
          for (final query in queries)
            for (final list in [true, false])
              await answer(query, views, list: list),
        ];

        final none = await answers(0);
        expect(none.map((a) => a.$1['incident_view']), everyElement(1));
        await saveViews(viewer, {
          for (var n = 0; n < 10; n++) 'View $n': '/incidents?q=absent$n',
        });
        final ten = await answers(10);
        for (final (index, (searched, rest)) in none.indexed) {
          expect(ten[index].$1, searched);
          expect(ten[index].$2, rest);
        }
      });

      test('NF6 Beyond the first fifty', () async {
        final admin = await addReader(session, role: .admin);
        final cases =
            jsonDecode(
                  File('test/fixtures/incident_names.json').readAsStringSync(),
                )
                as Map<String, Object?>;
        List<Map<String, Object?>> listed(String name) =>
            (cases[name]! as List<Object?>).cast();
        Future<void> expectCases(String name) async {
          for (final row in listed(name)) {
            expect(
              await names(.team, row['prefix']! as String, by: admin),
              row['ids'],
              reason: '$row',
            );
          }
        }

        Iterable<(String, String)> teams(String name) => listed(
          name,
        ).map((row) => (row['id']! as String, row['label']! as String));
        await session.db.unsafeExecute('DELETE FROM team_member');
        await session.db.unsafeExecute('DELETE FROM team');
        await addTeams(teams('teams'));
        expect(await names(.team, '', by: admin), cases['opening']);
        await expectCases('ascii');
        await addTeams(teams('accented'));
        await expectCases('other');

        // 2,000 teams. The reader belongs to 51 with the same name.
        await addTeams([
          for (var n = 1; n <= 52; n++) ('support-$n', 'Support'),
          for (var n = 65; n <= 2000; n++) ('team-$n', 'Team $n'),
        ]);
        for (var n = 1; n <= 51; n++) {
          await grant(viewer, 'support-$n', 'viewer');
        }
        final support = [for (var n = 1; n <= 51; n++) 'support-$n']..sort();
        for (final prefix in ['', 'Support', 'sUPPORT']) {
          expect(await names(.team, prefix), [...support.take(50), 'more']);
        }
        expect(await names(.team, 'support-51'), ['support-51']);
        expect(await names(.team, 'support-52'), isEmpty);
        expect(await names(.team, '', by: admin), hasLength(51));
        expect(await names(.team, 'team-2000', by: admin), ['team-2000']);
        await grant(viewer, support.last, null);
        expect(await names(.team, 'Support'), support.take(50));

        // Only the last of 20,000 people owns an incident.
        await session.db.unsafeExecute(
          'INSERT INTO person("authUserId",email,role,active) '
          "SELECT gen_random_uuid(),'p'||lpad(n::text,5,'0')||'@example.test',"
          "'viewer',true FROM generate_series(1,20000) n",
        );
        final last = (await session.db.unsafeQuery(
          "SELECT id::text FROM person WHERE email='p20000@example.test'",
        )).single[0];
        await put([
          {'id': 1, 'owner': 'person:$last', 'rule': 'disk'},
          {'id': 2, 'owner': 'person:$last', 'rule': 'disk-pressure'},
          {'id': 3, 'owner': 'old-machine', 'rule': 'Disk'},
          {'id': 4, 'owner': '$last'},
        ]);
        for (final prefix in ['', 'P2', 'p20000@example.test']) {
          expect(await names(.owner, prefix), [last]);
        }
        expect(await names(.owner, 'old'), isEmpty);
        expect(await names(.rule, 'disk'), ['disk', 'Disk', 'disk-pressure']);
        expect((await names(.rule, 'Disk')).first, 'Disk');

        // Each source once, whatever the number of its placements.
        for (var n = 0; n < 4; n++) {
          final name = 'alert-$n';
          await place(1, name, active: n.isEven);
          await place(2, name);
          await from(n % 2, name);
        }
        await publishSourceNames(session, {
          namedSource(0): 'monitor-west',
          namedSource(3): 'monitor-unused',
        }, enabled: false);
        final found = await choices(.source, '');
        expect(
          [for (final name in found.items) (name.id, name.label)],
          [
            (namedSource(1), namedSource(1)),
            (namedSource(0), 'monitor-west'),
          ],
        );
        for (final prefix in ['Monitor', namedSource(0)]) {
          expect(await names(.source, prefix), [namedSource(0)]);
        }
        expect(
          await names(.source, namedSource(1).toUpperCase()),
          [namedSource(1)],
        );
      });

      test('NF10 A grant changes during a lookup', () async {
        await put([
          {'id': 1, 'team': 'blue', 'rule': 'hidden'},
        ]);
        await grant(viewer, 'blue', 'viewer');
        Future<List<Object?>> told(IncidentConsoleReader r) async => [
          for (final kind in ConsoleChoiceKind.values)
            '${await r.choices(kind, '')}',
        ];
        final before = await read(told);
        expect('$before', allOf(contains('"blue"'), contains('"hidden"')));

        final taken = Completer<void>();
        final release = Completer<void>();
        final held = reader.run(session, (sql) async {
          // The first statement fixes what the whole read can see.
          await sql.query('SELECT 1');
          taken.complete();
          await release.future;
          return told(IncidentConsoleReader(sql, teamReader(viewer)));
        });
        try {
          await taken.future;
          await grant(viewer, 'blue', null);
          final between = '${await read(told)}';
          for (final name in ['blue', 'hidden']) {
            expect(between, isNot(contains(name)));
          }
        } finally {
          release.complete();
        }
        expect(await held, before);
        expect(
          (await choices(.team, '')).accessStamp,
          (await snapshot()).accessStamp,
        );
        await grant(viewer, 'blue', 'viewer');
        expect(await read(told), before);
      });

      test('SG7-G Quiet or concurrent changes', () async {
        final alex = await person('alex.group');
        for (final team in ['blue', 'twin']) {
          await grant(viewer, team, 'viewer');
        }
        await session.db.unsafeExecute("UPDATE team SET name='Same'");
        await put([
          for (final row in <Map<String, Object?>>[
            {
              'id': 1,
              'severity': 'critical',
              'team': 'blue',
              'owner': 'person:${alex.id}',
              'changed': 0,
            },
            {
              'id': 2,
              'severity': 'error',
              'rule': 'R',
              'owner': 'alex.group@example.test',
            },
            {'id': 3, 'severity': 'warning', 'team': 'twin'},
            {
              'id': 4,
              'severity': 'unknown',
              'team': 'blue',
              'rule': 'R',
              'owner': 'Alex.group@example.test',
            },
            {'id': 10, 'severity': 'info', 'owner': 'alex.group@example.test '},
            {'id': 9, 'severity': 'info', 'rule': 'R'},
            for (var n = 20; n < 516; n++)
              {
                'id': n,
                'team': 'twin',
                'rule': 'bulk',
                'owner': 'bulk',
                'changed': n == 515 ? 1 : null,
              },
            {'id': 600, 'status': 'closed', 'team': 'blue', 'changed': 2},
          ])
            {
              ...row,
              'parts': [part('item')],
            },
        ]);
        await waitForSetupActivity();
        final start = (await snapshot()).cursor;

        // Every read of one view, grouped and not.
        Future<
          List<
            (
              ConsoleIncidentGroup,
              ConsoleIncidentSnapshot,
              ConsoleIncidentFeed,
              ConsoleIncidentFeed,
            )
          >
        >
        views(IncidentReadSql sql) async {
          final reader = IncidentConsoleReader(sql, teamReader(viewer));
          return [
            for (final group in ConsoleIncidentGroup.values)
              for (final text in [null, 'item'])
                for (final from in [
                  start,
                  'v1.0.0',
                ].map(FeedCursor.parse))
                  (
                    group,
                    await reader.snapshot(search(text, group: group)),
                    await reader.feed(from, 100, search(text, group: group)),
                    await reader.feed(from, 100, search(text)),
                  ),
          ];
        }

        Map<String, Object?> facts(ConsoleIncidentView row) => row.toJson()
          ..remove('teamKey')
          ..remove('teamName');
        List<Object?> ledger(ConsoleIncidentFeed page) => [
          page.entries.map((entry) => entry.toJson()).toList(),
          [...page.updates, ...page.window.rows].map(facts).toList(),
          (page.more, page.heldBack, page.window.cursor),
          (page.window.accessStamp, page.window.hasRules),
          counts(page.window),
          page.window.summaryMatches,
        ];

        final viewed = Completer<void>();
        final release = Completer<void>();
        final held = reader.run(session, (sql) async {
          await sql.query('SELECT 1');
          viewed.complete();
          await release.future;
          return views(sql);
        });
        try {
          await viewed.future;
          // Nothing here writes an activity or a version.
          for (final change in [
            "UPDATE team SET name='Renamed' WHERE key='blue'",
            "UPDATE person SET active=false WHERE id='${alex.id}'",
            "UPDATE incidents SET owner_ref='person:${alex.id}' WHERE id=9",
            'UPDATE incidents SET team_id=NULL,owner_ref=NULL WHERE id=515',
          ]) {
            await session.db.unsafeExecute(change);
          }
        } finally {
          release.complete();
        }
        const alexAs = 'alex.group@example.test';
        for (final (pages, name, sizes) in [
          (
            await held,
            'Same',
            <ConsoleIncidentGroup, Map<String?, int>>{
              .team: {'blue': 2, 'twin': 497, null: 3},
              .rule: {'r': 3, 'R': 3, 'bulk': 496},
              .owner: {
                alexAs: 2,
                'Alex.group@example.test': 1,
                '$alexAs ': 1,
                null: 2,
                'bulk': 496,
              },
            },
          ),
          (
            await reader.run(session, views),
            'Renamed',
            <ConsoleIncidentGroup, Map<String?, int>>{
              .team: {'blue': 2, 'twin': 496, null: 4},
              .rule: {'r': 3, 'R': 3, 'bulk': 496},
              .owner: {
                alexAs: 3,
                'Alex.group@example.test': 1,
                '$alexAs ': 1,
                null: 2,
                'bulk': 495,
              },
            },
          ),
        ]) {
          for (final (group, list, page, plain) in pages) {
            expect(ledger(page), ledger(plain), reason: group.name);
            expect(plain.window.groupCounts, isNull);
            for (final window in [list, page.window]) {
              expect(ids(window).take(7), [
                '1',
                '2',
                '3',
                '4',
                '9',
                '10',
                '20',
              ]);
              expect(window.rows, hasLength(500));
              expect(window.groupCounts, {
                for (final row in window.rows)
                  row.id:
                      sizes[group]![switch (group) {
                        .team => row.teamKey,
                        .rule => row.ruleId,
                        .owner => row.owner,
                      }],
              }, reason: group.name);
            }
            final team = group == .team;
            String label(ConsoleIncidentView row) =>
                '${row.id} ${row.teamKey} ${row.teamName}';
            expect(page.window.rows.take(3).map(label), [
              team ? '1 blue $name' : '1 null null',
              '2 null null',
              team ? '3 twin Same' : '3 null null',
            ]);
            // Also the ended incident and the one behind the limit.
            expect(
              page.updates.map(label),
              page.entries.isEmpty
                  ? isEmpty
                  : [
                      team ? '1 blue $name' : '1 null null',
                      team && name == 'Same'
                          ? '515 twin Same'
                          : '515 null null',
                      team ? '600 blue $name' : '600 null null',
                    ],
            );
            expect(plain.updates.map((row) => row.teamKey), everyElement(null));
          }
        }
      });

      test('SG8-G Invisible competitors', () async {
        await grant(viewer, 'blue', 'viewer');
        await session.db.unsafeExecute(
          "INSERT INTO team VALUES ('red','red') ON CONFLICT DO NOTHING",
        );
        await session.db.unsafeExecute("UPDATE team SET name='Same'");
        await put([
          {'id': 1, 'severity': 'warning', 'team': 'blue', 'owner': 'one'},
          {
            'id': 2,
            'severity': 'info',
            'parts': [part('db-1')],
          },
          {'id': 3, 'status': 'closed', 'team': 'blue', 'changed': 0},
        ]);
        await place(1, 'DB slow');
        await waitForSetupActivity();
        final admin = await addReader(session, role: .admin);
        final queries = [
          for (final group in ConsoleIncidentGroup.values)
            for (final text in [null, 'db'])
              for (final sort in ConsoleIncidentSort.values)
                search(text, sort: sort, group: group),
        ];
        Future<List<String>> seen(PersonRow by) async => [
          for (final query in queries)
            for (final (window, updates) in [
              (await snapshot(by: by, query: query), null),
              await read(
                (r) => r.feed(FeedCursor.parse('v1.0.0'), 100, query),
                by: by,
              ).then((page) => (page.window, page.updates)),
            ])
              jsonEncode({
                ...window.toJson()..remove('cursor'),
                'updates': updates?.map((row) => row.toJson()).toList(),
              }),
        ];
        final alone = await seen(viewer);
        expect(alone.first, contains('"groupCounts":{"1":1,"2":1}'));

        // The same rule, owner and team name, with a higher rank.
        await put([
          for (var n = 1000; n < 1600; n++)
            {
              'id': n,
              'team': 'red',
              'severity': 'critical',
              'opened': 90,
              'changed': n == 1000 ? 90 : null,
              'owner': 'one',
              'parts': [part('db')],
            },
        ]);
        await place(1001, 'DB slower');
        while ((await read(
          (r) => r.feed(FeedCursor.parse('v1.0.0'), 100),
          by: admin,
        )).heldBack) {}
        expect(await seen(viewer), alone);

        Future<Map<String, int>?> sizes(
          ConsoleIncidentGroup group, {
          PersonRow? by,
        }) async => (await snapshot(
          by: by,
          query: search(null, group: group),
        )).groupCounts;
        for (final by in [admin, viewer]) {
          if (by == viewer) await grant(viewer, 'red', 'viewer');
          for (final (group, size) in [
            (ConsoleIncidentGroup.team, 600),
            (ConsoleIncidentGroup.rule, 602),
            (ConsoleIncidentGroup.owner, 601),
          ]) {
            expect(await sizes(group, by: by), {
              for (var n = 1000; n < 1500; n++) '$n': size,
            });
          }
        }
        await grant(viewer, 'red', null);
        expect(await seen(viewer), alone);
        await grant(viewer, 'blue', null);
        expect(await sizes(.rule), {'2': 1});
        for (final query in queries) {
          final (list, page) = await reader.run(session, (sql) async {
            final denied = IncidentConsoleReader(
              sql,
              teamReader(admin, const NoAccess()),
            );
            return (
              await denied.snapshot(query),
              await denied.feed(FeedCursor.parse('v1.0.0'), 100, query),
            );
          });
          for (final window in [list, page.window]) {
            expect(window.rows, isEmpty);
            expect(window.groupCounts, isEmpty);
            expect(counts(window), (0, 0, 0, 0, 0, 0));
          }
          expect([...page.entries, ...page.updates], isEmpty);
        }
      });

      test('IQ7 The window changes but the ledger does not', () async {
        final critical = query(.open, .critical, .newest);
        await put([
          for (final (index, severity) in [
            'critical',
            'critical',
            'warning',
            'error',
          ].indexed)
            {'id': index + 1, 'severity': severity, 'opened': index},
          {'id': 5, 'severity': 'critical', 'hidden': true},
        ]);
        await activity(1, 1, 'opened');
        await waitForSetupActivity();
        final start = (await snapshot(query: critical)).cursor;

        /// Reads the same page with and without the query, in one view.
        Future<(ConsoleIncidentFeed, ConsoleIncidentFeed)> both(
          IncidentReadSql sql,
          int limit,
        ) async {
          final reader = IncidentConsoleReader(sql, teamReader(viewer));
          final from = FeedCursor.parse(start);
          return (
            await reader.feed(from, limit, critical),
            await reader.feed(from, limit),
          );
        }

        void sameLedger((ConsoleIncidentFeed, ConsoleIncidentFeed) pages) {
          Object? ledger(ConsoleIncidentFeed page) => {
            ...page.toJson()..remove('window'),
            'updates': {for (final row in page.updates) row.id: row.toJson()},
            'cursor': page.window.cursor,
            'stamp': page.window.accessStamp,
            'rules': page.window.hasRules,
            'totals': '${totals(page.window)}',
          };
          expect(ledger(pages.$1), ledger(pages.$2));
        }

        // One match leaves, an error becomes critical without any activity and
        // a warning changes but still does not match.
        final viewed = Completer<void>();
        final release = Completer<void>();
        final held = reader.run(session, (sql) async {
          await sql.query('SELECT 1');
          viewed.complete();
          await release.future;
          return both(sql, 100);
        });
        try {
          await viewed.future;
          await session.db.transaction((tx) async {
            await session.db.unsafeExecute(
              "UPDATE incidents SET current_severity=CASE id WHEN 1 THEN 'info' "
              "ELSE 'critical' END WHERE id IN (1,4)",
              transaction: tx,
            );
            await activity(1, 2, 'severity_changed', tx: tx);
            await activity(3, 2, 'acknowledged', tx: tx);
          });
        } finally {
          release.complete();
        }
        final old = await held;
        sameLedger(old);
        expect(ids(old.$1.window), ['2', '1']);
        expect(counts(old.$1.window), (4, 0, 1, 0, 2, 0));
        expect(old.$1.entries, isEmpty);

        while ((await feed(start)).heldBack) {}
        final now = await reader.run(session, (sql) => both(sql, 100));
        sameLedger(now);
        expect(ids(now.$1.window), ['4', '2']);
        expect(counts(now.$1.window), (4, 0, 1, 0, 2, 0));
        expect(counts(now.$2.window), (4, 0, 1, 0, 4, 0));
        expect(now.$1.entries.map((e) => e.incidentId), ['1', '3']);
        expect(now.$1.updates.map((r) => r.id), unorderedEquals(['1', '3']));

        final short = await reader.run(session, (sql) => both(sql, 1));
        sameLedger(short);
        expect((short.$1.more, short.$1.entries.length), (true, 1));

        await blocking(() async {
          await activity(2, 2, 'acknowledged');
          final delayed = await reader.run(session, (sql) => both(sql, 100));
          sameLedger(delayed);
          expect(delayed.$1.heldBack, isTrue);
          expect(delayed.$1.entries, hasLength(2));
        });
      });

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

        // Both feeds, from a position that only an admin has seen.
        final admin = await addReader(session, role: .admin);
        final cursor = (await snapshot(by: admin)).cursor;
        final alert = await h.alertId('blue');
        await session.db.unsafeExecute(
          "UPDATE alerts SET team_id='blue' WHERE id=$alert",
        );
        await session.db.unsafeExecute('''
          INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
          VALUES (now(),'alert',$alert,1,'created','pipeline')''');
        await activity(int.parse(before.rows.first.id), 2, 'acknowledged');
        await settle(admin);
        final feeds = <Future<(String, String, int, bool)> Function()>[
          () async {
            final page = await alertFeed(viewer, cursor: cursor, limit: 1);
            return (
              page.accessStamp,
              page.alerts.map((alert) => alert.summary).join(),
              page.entries.length,
              page.more,
            );
          },
          () async {
            final page = await feed(cursor, limit: 1);
            final shown = [...page.window.rows, ...page.updates];
            return (
              page.window.accessStamp,
              '${shown.map((row) => row.id)} ${totals(page.window)}',
              page.entries.length,
              page.more,
            );
          },
        ];
        for (final read in feeds) {
          final old = await read();
          expect(old.$3, 1);
          final locked = Completer<int>();
          final change = Completer<void>();
          final other = builder.build();
          final changing = other.db.transaction((tx) async {
            final [pid] = (await other.db.unsafeQuery(
              'SELECT pg_backend_pid()',
              transaction: tx,
            )).single;
            await other.db.unsafeExecute(
              'LOCK TABLE team_member IN ACCESS EXCLUSIVE MODE',
              transaction: tx,
            );
            locked.complete(pid as int);
            await change.future;
            await other.db.unsafeExecute(
              teamGrant(viewer.id!, 'blue', null),
              transaction: tx,
            );
          });
          final (String, String, int, bool) during;
          try {
            final holder = await locked.future;
            // The read has its view and now waits for the roles.
            final reading = read();
            while ((await session.db.unsafeQuery(
              'SELECT 1 FROM pg_stat_activity '
              'WHERE $holder=ANY(pg_blocking_pids(pid))',
            )).isEmpty) {}
            change.complete();
            await changing;
            during = await reading;
          } finally {
            if (!change.isCompleted) change.complete();
            await changing;
            await other.close();
          }
          expect(during, old);
          final now = await read();
          expect(now.$1, isNot(old.$1));
          expect((now.$3, now.$4), (0, false));
          await grant(viewer, 'blue', 'viewer');
          expect(await read(), old);
        }
      });

      test('LV6 Incident activity and private notes', () async {
        h.publish([incidentRule('r', count: 2)]);
        for (final group in ['blue', 'open', 'red']) {
          await h.fire('$group a', t: 1, labels: {'grp': group});
          await h.fire('$group b', t: 1, labels: {'grp': group});
        }
        await h.fire('below', t: 1, labels: {'grp': 'below'});
        final [blue, open, red, below] = await h.incidentIds();
        final names = {
          blue: 'blue',
          open: 'open',
          red: 'red',
          below: 'below',
        };
        await session.db.unsafeExecute(teamIncident(blue, 'blue'));
        await session.db.unsafeExecute(teamIncident(red, 'red'));
        final blueOperator = await addReader(session);
        final operator = await addReader(session, role: .incidentOperator);
        final admin = await addReader(session, role: .admin);
        await grant(blueOperator, 'blue', 'operator');
        await grant(operator, 'blue', 'viewer');
        final people = [viewer, blueOperator, operator, admin];

        await session.db.unsafeExecute('DELETE FROM activity');
        for (final id in names.keys) {
          await activity(id, 1, 'opened');
          final version = (await ref(id)).version;
          await h.operate(
            id,
            (writer, tx, now) => writer.addNote(
              tx,
              id,
              expectedVersion: version,
              actor: const OperatorActor('note-author'),
              now: now,
              body: 'private-note',
            ),
          );
        }
        await activity(open, 9, 'unclassified');
        await activity(999999, 1, 'opened');
        await settle(admin);
        const public = [
          'open opened',
          'open unclassified',
          'below opened',
        ];
        final markers = [
          public,
          [...public, 'blue opened', 'blue note_added'],
          [
            ...public,
            'blue opened',
            'open note_added',
            'below note_added',
          ],
          [
            ...public,
            for (final name in ['blue', 'red']) '$name opened',
            for (final name in names.values) '$name note_added',
          ],
        ];
        for (final (index, person) in people.indexed) {
          final alerts = await alertFeed(person);
          expect(
            alerts.entries.map((e) => '${names[e.entityId]} ${e.changeKind}'),
            unorderedEquals(markers[index]),
          );
          final page = await feed('v1.0.0', by: person);
          expect(
            page.entries.map(
              (e) => '${names[int.parse(e.incidentId)]} ${e.kind}',
            ),
            [
              if (person != viewer) 'blue opened',
              'open opened',
              if (person == admin) 'red opened',
            ],
          );
          expect(totals(page.window), (page.entries.length, 0, 1, 0));
          for (final reply in [alerts.toJson(), page.toJson()]) {
            final text = jsonEncode(reply);
            expect(text, isNot(contains('private-note')));
            expect(text, isNot(contains('note-author')));
          }
        }

        // A note that the person may not see changes no paging fact either.
        await session.db.unsafeExecute('DELETE FROM activity');
        await activity(blue, 1, 'opened');
        await activity(blue, 2, 'note_added');
        await settle(admin);
        await blocking(() async {
          await activity(blue, 3, 'note_added');
          for (final person in people) {
            final page = await alertFeed(person, limit: 1);
            final sees = person == blueOperator || person == admin;
            expect((page.more, page.heldBack), (sees, sees));
            final incidents = await feed('v1.0.0', limit: 1, by: person);
            expect((incidents.more, incidents.heldBack), (false, false));
          }
        });

        // A change to an incident that has no place among the 500.
        await insertIncidents([(null, 'open', true, 'critical', 500)]);
        await settle(admin);
        final cursor = (await snapshot()).cursor;
        await activity(open, 10, 'acknowledged');
        final page = await readable(cursor);
        expect(ids(page.window), isNot(contains('$open')));
        expect(page.updates.map((row) => row.id), ['$open']);
        expect(totals(page.window), (501, 0, 1, 0));
      });

      test('LV7 A hidden end of a link or move', () async {
        h.publish([incidentRule('r', count: 1)]);
        for (final (t, name) in ['hub', 'peer', 'red1', 'red2'].indexed) {
          await h.fire(name, t: t, labels: {'grp': name});
        }
        final [hub, peer, red1, red2] = await h.incidentIds();
        for (final other in [peer, red1, red2]) {
          await action(LinkIncidents(await ref(hub), await ref(other)));
        }
        await session.db.unsafeExecute(teamIncident(red1, 'red'));
        await session.db.unsafeExecute(teamIncident(red2, 'red'));
        await session.db.unsafeExecute('DELETE FROM activity');
        const moves = [
          'merged_in',
          'merged_out',
          'split_opened',
          'split_out',
          'threshold_crossed',
        ];
        for (final other in [red1, peer, red2]) {
          for (final kind in ['linked', ...moves]) {
            await activity(hub, other, kind, related: other);
            await activity(other, hub, kind, related: hub);
          }
        }
        final admin = await addReader(session, role: .admin);
        await settle(admin);

        final alerts = await alertFeed(viewer);
        expect(
          alerts.entries.map(
            (e) => (e.entityId, e.entityVersion, e.changeKind),
          ),
          [
            for (final kind in moves) (hub, red1, kind),
            for (final kind in ['linked', ...moves]) ...[
              (hub, peer, kind),
              (peer, hub, kind),
            ],
            for (final kind in moves) (hub, red2, kind),
          ],
        );
        final page = await feed('v1.0.0');
        expect(
          page.entries.map((e) => (e.incidentId, e.kind, e.relatedIncidentId)),
          [
            for (final kind in moves) ('$hub', kind, null),
            for (final kind in ['linked', ...moves]) ...[
              ('$hub', kind, '$peer'),
              ('$peer', kind, '$hub'),
            ],
            for (final kind in moves) ('$hub', kind, null),
          ],
        );
        expect(
          {...ids(page.window), ...page.updates.map((row) => row.id)},
          {'$hub', '$peer'},
        );
        final relations = await read((r) => r.related(hub));
        expect(relations.links.map((link) => link.incidentId), ['$peer']);
        expect(relations.elsewhere, isTrue);

        final all = await feed('v1.0.0', by: admin);
        expect(all.entries, hasLength(36));
        expect(all.entries.where((e) => e.relatedIncidentId == null), isEmpty);
        expect((await alertFeed(admin)).entries, hasLength(36));

        // A link says nothing without its other end.
        final cursor = (await snapshot()).cursor;
        await activity(hub, 99, 'linked');
        await activity(hub, 99, 'linked', related: 999999);
        expect((await readable(cursor, by: admin)).entries, isEmpty);
      });

      test('SN6 Active names for authorized opening IDs', () async {
        h.publish([
          incidentRule('r', count: 1),
          incidentRule('small', keys: ['small'], count: 2),
          incidentRule(
            'wide',
            keys: ['wide'],
            count: 1,
            acrossNamespaces: true,
          ),
        ]);
        const label = 'grp';
        for (final (t, (key, namespace)) in [
          (label, namedSource(0)),
          (label, namedSource(1)),
          (label, 'fra-shared'),
          // Early configurations allowed any text as a namespace.
          (label, namedSource(0).toUpperCase()),
          (label, 'icinga-fra'),
          ('wide', namedSource(0)),
          ('small', namedSource(3)),
          (label, namedSource(2)),
        ].indexed) {
          await h.fire(
            'x$t',
            t: t,
            labels: {key: 'g$t'},
            namespace: namespace,
          );
        }
        final [named, unnamed, shared, upper, text, wide, _, hidden] = await h
            .incidentIds();
        await session.db.unsafeExecute(teamIncident(hidden, 'red'));
        // The member's own source has another name.
        await session.db.unsafeExecute(
          'UPDATE alerts SET "sourceInstance"=\'${namedSource(4)}\'',
        );
        await publishSourceNames(session, {namedSource(0): 'icinga-old'});
        await publishSourceNames(session, {
          namedSource(0): 'icinga-fra',
          namedSource(1): null,
          namedSource(2): 'payroll-fra',
          namedSource(3): 'below-limit',
          namedSource(4): 'am-prod',
        });
        final expected = {
          '$named': 'icinga-fra',
          for (final id in [unnamed, shared, upper, text, wide]) '$id': null,
        };
        Map<String, String?> names(Iterable<ConsoleIncidentView> rows) => {
          for (final row in rows) row.id: row.namespaceSourceName,
        };
        void silent(SerializableModel answer) {
          for (final name in [
            'payroll-fra',
            'below-limit',
            'am-prod',
            'icinga-old',
          ]) {
            expect('$answer', isNot(contains(name)));
          }
        }

        final initial = await snapshot();
        expect(names(initial.rows), expected);
        silent(initial);
        final live = await readable('v1.0.0');
        expect(names(live.window.rows), expected);
        expect(names(live.updates), expected);
        silent(live);
        // More urgent incidents push every one of these off the window.
        await insertIncidents([(null, 'open', true, 'critical', 500)]);
        final pushed = await readable('v1.0.0', limit: 100);
        expect(names(pushed.window.rows).values, everyElement(isNull));
        expect(pushed.window.rows, hasLength(500));
        expect({
          for (final row in pushed.updates)
            if (expected.containsKey(row.id)) row.id: row.namespaceSourceName,
        }, expected);
        silent(pushed);
        final admin = await addReader(session, role: .admin);
        final full = await readable('v1.0.0', by: admin);
        expect(names(full.updates)['$hidden'], 'payroll-fra');
      });

      test('SN8 One configuration per read', () async {
        h.publish([incidentRule('r', count: 1)]);
        await h.fire('x', t: 1, namespace: namedSource(0));
        final id = (await h.incidentIds()).single;
        final alert = await h.alertId('x');
        await session.db.unsafeExecute(
          'UPDATE alerts SET "sourceInstance"=\'${namedSource(0)}\'',
        );
        final other = builder.build();
        addTearDown(other.close);
        Future<(ConsoleIncidentView, ConsoleIncidentMember)> rows(
          IncidentReadSql sql,
        ) async {
          final reader = teamReader(viewer);
          final list = await IncidentConsoleReader(sql, reader).snapshot();
          final members = await IncidentMemberReader(
            sql,
            reader,
          ).refresh(id, [alert], includeRelated: false);
          return (list.rows.single, members.rows.single);
        }

        await publishSourceNames(session, {namedSource(0): 'icinga-fra'});
        final (view, member) = await reader.run(session, (sql) async {
          final (before, joined) = await rows(sql);
          await publishSourceNames(other, {namedSource(0): 'icinga-west'});
          final (after, same) = await rows(sql);
          expect(after.toJson(), before.toJson());
          expect(same.toJson(), joined.toJson());
          return (before, joined);
        });
        expect(
          (view.namespaceSourceName, member.sourceName),
          ('icinga-fra', 'icinga-fra'),
        );

        final alerts = FeedReader(session);
        await settle(viewer);
        final first = await alerts.snapshot(teamReader(viewer));
        for (final (sources, enabled, name) in [
          ({namedSource(0): 'icinga-west'}, true, 'icinga-west'),
          ({namedSource(0): 'icinga-west'}, false, 'icinga-west'),
          ({namedSource(0): null}, true, null),
          ({namedSource(0): 'icinga-ber'}, true, 'icinga-ber'),
          ({namedSource(1): 'icinga-ber'}, true, null),
        ]) {
          await publishSourceNames(session, sources, enabled: enabled);
          final (now, joined) = await reader.run(session, rows);
          final current = (await alerts.snapshot(
            teamReader(viewer),
          )).alerts.single;
          expect(
            [now.namespaceSourceName, joined.sourceName, current.sourceName],
            [name, name, name],
          );
          expect(
            [now.version, now.namespace, joined.source, current.version],
            [
              view.version,
              namedSource(0),
              namedSource(0),
              first.alerts.single.version,
            ],
          );
          // A new spelling is no activity, so nothing is sent again.
          FeedPage quiet;
          do {
            quiet = await alertFeed(viewer, cursor: first.cursor);
          } while (quiet.heldBack);
          expect([...quiet.entries, ...quiet.alerts], isEmpty);
        }

        // An answer from before the field, and one that has more than a
        // reader knows. The ID survives both.
        await publishSourceNames(session, {namedSource(0): 'icinga-fra'});
        final current = (await alerts.snapshot(
          teamReader(viewer),
        )).alerts.single;
        final (now, joined) = await reader.run(session, rows);
        for (final (json, name, source, read)
            in <
              (
                Map<String, dynamic>,
                String,
                String,
                SerializableModel Function(Map<String, dynamic>),
              )
            >[
              (
                current.toJson(),
                'sourceName',
                'sourceInstance',
                AlertView.fromJson,
              ),
              (
                joined.toJson(),
                'sourceName',
                'source',
                ConsoleIncidentMember.fromJson,
              ),
              (
                now.toJson(),
                'namespaceSourceName',
                'namespace',
                ConsoleIncidentView.fromJson,
              ),
            ]) {
          final sent = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
          final old = {...sent}..remove(name);
          expect(sent[name], 'icinga-fra');
          expect(read(old).toJson(), {...json}..remove(name));
          expect(old[source], namedSource(0));
          expect(read({...sent, 'laterField': 'x'}).toJson(), json);
        }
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
          'choices': () => choices(.team, ''),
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
        // The stored entries of the real merge and split name nobody hidden.
        final kinds = page.entries.map((entry) => entry.kind);
        expect(kinds, containsAll(['merged_out', 'split_opened']));
        expect(
          page.entries.where((entry) => entry.relatedIncidentId != null),
          isEmpty,
        );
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
          await insertIncidents([(null, 'open', true, 'warning', 1)]);
          final peer = (await h.incidentIds()).last;
          await waitForSetupActivity();
          final blocked = builder.build();
          addTearDown(blocked.close);
          final started = Completer<void>();
          final release = Completer<void>();
          final holding = blocked.db.transaction((tx) async {
            await activity(
              id,
              1,
              'linked',
              related: peer,
              tx: tx,
              via: blocked,
            );
            started.complete();
            await release.future;
          });
          int members(ConsoleIncidentSnapshot window) =>
              window.rows.singleWhere((row) => row.id == '$id').members;
          late ConsoleIncidentSnapshot initial;
          try {
            await Future.any([started.future, holding]);
            await h.fire('second', t: 2);
            initial = await snapshot();
            final held = await feed(initial.cursor, limit: 1);
            expect(held.heldBack, true);
            expect(held.entries, isEmpty);
            expect(members(held.window), 2);
          } finally {
            release.complete();
            await holding;
          }
          final first = await readable(initial.cursor, limit: 1);
          expect(first.entries.single.kind, 'linked');
          expect(first.entries.single.relatedIncidentId, '$peer');
          expect(first.more, true);
          final second = await readable(first.window.cursor, limit: 1);
          expect(second.entries.single.kind, 'member_joined');
          expect(second.more, false);
          expect(ids(second.window), ids(await snapshot()));
          expect(members(second.window), 2);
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
        h.publish([incidentRule('r', count: 1)]);
        await h.fire('one', t: 1);
        final id = (await h.incidentIds()).single;
        await waitForSetupActivity();
        final current = await snapshot();
        await expectLater(
          feed('v1.18446744073709551615.0'),
          throwsA(isA<InvalidCursorException>()),
        );
        final blocked = builder.build();
        addTearDown(blocked.close);
        final started = Completer<BigInt>();
        final release = Completer<void>();
        final holding = blocked.db.transaction((tx) async {
          final rows = await blocked.db.unsafeQuery(
            'SELECT pg_current_xact_id()::text',
            transaction: tx,
          );
          started.complete(BigInt.parse(rows.single[0] as String));
          await release.future;
        });
        try {
          await Future.any([started.future, holding]);
          final blocker = await started.future;
          await activity(id, 2, 'acknowledged');
          final page = await feed(current.cursor);
          expect(page.heldBack, true);
          // The page stops where the oldest open transaction does, at most.
          final end = FeedCursor.parse(page.window.cursor);
          expect(end.txid, lessThanOrEqualTo(blocker));
          expect(end.id, BigInt.zero);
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
