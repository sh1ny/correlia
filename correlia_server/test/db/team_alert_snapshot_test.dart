@Timeout(Duration(minutes: 5))
library;

import 'package:correlia_server/src/feed/feed_reader.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/counting_session.dart';
import '../support/incident_fixture.dart';
import '../support/source_names.dart';
import '../support/team_fixture.dart';

void main() {
  withServerpod(
    'team alert snapshot',
    (builder, _) {
      late Session session;
      late IncidentHarness h;
      late Map<String, PersonRow> people;

      setUp(() async {
        session = builder.build();
        h = IncidentHarness(session);
        await IncidentHarness.reset(session);
        await session.db.unsafeSimpleExecute('TRUNCATE team,person CASCADE');
        people = {
          'outsider': await addReader(session),
          'admin': await addReader(session, role: .admin),
        };
      });

      /// Adds a person who has only [role] in [team].
      Future<void> member(String team, {String role = 'viewer'}) async {
        final person = people[team] = await addReader(session);
        await session.db.unsafeExecute(teamGrant(person.id!, team, role));
      }

      Future<void> assign(int incident, String team) =>
          session.db.unsafeExecute(teamIncident(incident, team));

      Future<void> label(
        String alert,
        String key,
      ) async => session.db.unsafeExecute(
        "UPDATE alerts SET team_id='$key' WHERE id=${await h.alertId(alert)}",
      );

      Future<AlertSnapshot> snapshot(String person) =>
          FeedReader(session).snapshot(teamReader(people[person]!));

      /// The people who see each firing alert, by its summary.
      Future<Map<String, Set<String>>> readers() async {
        final seen = <String, Set<String>>{};
        for (final person in people.keys) {
          final result = await snapshot(person);
          expect(result.omittedCount, 0);
          for (final alert in result.alerts) {
            expect((seen[alert.summary] ??= {}).add(person), isTrue);
          }
        }
        return seen;
      }

      test('TR1 Past teams win', () async {
        await member('red');
        await member('blue');
        await member('green', role: 'operator');
        h.publish([incidentRule('r', count: 1)]);
        Future<int> move(String group, int t) async {
          await h.fire('moving', t: t, labels: {'grp': group});
          final [id] = await h.activeIn('moving');
          await h.clear('moving', t: t + 1);
          return id;
        }

        await h.fire('control', t: 1, labels: {'grp': 'control'});
        final old = await move('old', 2);
        await label('moving', 'green');
        const everyone = {'outsider', 'admin', 'red', 'blue', 'green'};
        expect(await readers(), {
          'control': everyone,
          'moving': {'admin', 'green'},
        });
        final red = await move('red', 4);
        await assign(red, 'red');
        final blue = await move('blue', 6);
        await assign(blue, 'blue');
        expect({old, red, blue}, hasLength(3));
        final expected = {
          'control': everyone,
          'moving': {'admin', 'red', 'blue'},
        };
        expect(await readers(), expected);

        for (final id in [red, blue]) {
          await h.close(id);
          expect(await h.status(id), 'closed');
        }
        final id = await h.alertId('moving');
        await session.db.unsafeExecute(
          "UPDATE alerts SET status='resolved' WHERE id=$id",
        );
        expect(await readers(), {'control': everyone});
        await move('new', 8);
        await session.db.unsafeExecute(
          "UPDATE alerts SET status='firing' WHERE id=$id",
        );
        expect(await readers(), expected);
      });

      test('TR2 Crossing changes access', () async {
        await member('payments');
        await member('red');
        h.publish([
          incidentRule('public', keys: ['public'], count: 1),
          incidentRule('red', keys: ['red'], count: 2),
        ]);
        for (final name in ['labelled', 'plain']) {
          await h.fire(name, t: 1, labels: {'public': name, 'red': name});
        }
        await label('labelled', 'payments');
        for (final id in await h.incidentsOf('red')) {
          await assign(id, 'red');
        }
        const everyone = {'outsider', 'admin', 'payments', 'red'};
        expect(await readers(), {
          'labelled': {'admin', 'payments'},
          'plain': everyone,
        });

        Future<List<Map<String, Object?>>> alerts() => h.rows(
          'SELECT * FROM alerts '
          "WHERE summary IN ('labelled','plain') ORDER BY id",
        );
        final before = await alerts();
        for (final name in ['labelled', 'plain']) {
          await h.fire('$name peer', t: 2, labels: {'red': name});
        }
        expect(await alerts(), before);
        const red = {'admin', 'red'};
        expect(await readers(), {
          'labelled': red,
          'labelled peer': red,
          'plain': red,
          'plain peer': red,
        });
      });

      test('TR3 Registered key', () async {
        for (final name in ['keyed', 'other key', 'no key']) {
          await h.alertId(name);
        }
        await label('keyed', 'pay');
        await label('other key', 'nobody');
        await member('x');
        await session.db.unsafeExecute("UPDATE team SET name='pay'");
        const public = {'outsider', 'admin', 'x'};
        expect(await readers(), {
          'keyed': public,
          'other key': public,
          'no key': public,
        });

        await session.db.unsafeExecute("INSERT INTO team VALUES ('pay','Pay')");
        final restricted = {
          'keyed': {'admin'},
          'other key': public,
          'no key': public,
        };
        expect(await readers(), restricted);
        await session.db.unsafeExecute(
          "UPDATE team SET name='Nobody' WHERE key='pay'",
        );
        expect(await readers(), restricted);
        await session.db.unsafeExecute(
          teamGrant(people['x']!.id!, 'pay', 'viewer'),
        );
        expect(await readers(), {
          ...restricted,
          'keyed': {'admin', 'x'},
        });
      });

      test('LV5 Historical alert, current rights', () async {
        for (final team in ['red', 'blue', 'green']) {
          await member(team);
        }
        h.publish([
          incidentRule('r', count: 1),
          incidentRule('pair', keys: ['pair'], count: 2),
        ]);
        for (final (index, group) in ['old', 'red', 'blue'].indexed) {
          await h.fire('moving', t: 2 * index, labels: {'grp': group});
          final [id] = await h.activeIn('moving');
          if (group != 'old') await assign(id, group);
          if (group != 'blue') await h.clear('moving', t: 2 * index + 1);
        }
        await label('moving', 'green');
        // Its only incident has a team but is below its threshold.
        await h.fire('single', t: 9, labels: {'pair': 'x'});
        await assign((await h.incidentsOf('pair')).single, 'red');
        final moving = await h.alertId('moving');
        final single = await h.alertId('single');

        Future<void> change(int version, String status) =>
            session.db.unsafeExecute(
              "UPDATE alerts SET version=$version,status='$status' "
              'WHERE id=$moving',
            );
        await session.db.unsafeSimpleExecute('''
DELETE FROM activity;
INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
SELECT now(),'alert',id,n,'changed','pipeline'
FROM (VALUES (1,$single),(2,$moving),(3,999999),(4,$moving),(5,$single)) v(n,id)
ORDER BY n;
''');
        Future<FeedPage> feed(String person, {int limit = 100}) async {
          while (true) {
            final page = await FeedReader(
              session,
            ).feed(teamReader(people[person]!), 'v1.0.0', limit);
            if (!page.heldBack) return page;
          }
        }

        const everyone = {'outsider', 'admin', 'red', 'blue', 'green'};
        for (final (version, status, key, owners) in [
          (5, 'firing', null, everyone),
          (6, 'resolved', 'nobody', everyone),
          (7, 'firing', 'blue', {'admin', 'blue'}),
        ]) {
          await change(version, status);
          if (key != null) await label('single', key);
          final expected = {
            'moving': {'admin', 'red', 'blue'},
            'single': owners,
          };
          expect(await readers(), {
            for (final MapEntry(key: alert, value: readers) in expected.entries)
              if (alert == 'single' || status == 'firing') alert: readers,
          });
          for (final person in everyone) {
            final page = await feed(person);
            final shown = [
              for (final alert in ['single', 'moving'])
                if (expected[alert]!.contains(person)) alert,
            ];
            expect(page.entries.map((entry) => entry.entityVersion), [
              if (shown.contains('single')) 1,
              if (shown.contains('moving')) ...[2, 4],
              if (shown.contains('single')) 5,
            ]);
            expect(
              page.alerts.map((a) => (a.summary, a.version, a.status)),
              unorderedEquals([
                if (shown.contains('single')) ('single', 1, 'firing'),
                if (shown.contains('moving')) ('moving', version, status),
              ]),
            );
          }
        }
        // The next entry sets `more` but adds no alert to the page.
        final first = await feed('admin', limit: 1);
        expect(first.more, isTrue);
        expect(first.alerts.single.summary, 'single');
      });

      test('TR11 Omitted alerts', () async {
        await member('red');
        await member('blue');
        // Every hidden alert would rank before all others.
        await session.db.unsafeExecute(
          '''
INSERT INTO alerts (tenant,fingerprint,status,severity,summary,"sourceInstance",
  "firingSince","fenceEffectiveSeconds","fenceEffectiveNanos",
  "fenceObservedSeconds","fenceObservedNanos","fenceEventId","lastObservedAt",
  version,"createdAt","updatedAt",team_id)
SELECT 'default',team||n,'firing',CASE team WHEN 'blue' THEN 'critical' ELSE 'info' END,
  team||n,'test',timestamp '2026-11-10'+n*interval '1 second',0,0,0,0,
  '00000000-0000-4000-8000-000000000001',now(),1,now(),now(),team
FROM (VALUES ('blue',501),('red',502)) t(team,total), generate_series(1,total) n''',
        );
        // The newest alert is in two incidents of its team.
        h.publish([
          for (final rule in ['a', 'b']) incidentRule(rule, count: 1),
        ]);
        await h.fire('twice', t: 1);
        for (final id in await h.incidentIds()) {
          await assign(id, 'red');
        }
        await session.db.unsafeExecute(
          'UPDATE alerts SET severity=\'error\' WHERE id=${await h.alertId('twice')}',
        );

        final red = await snapshot('red');
        expect(red.alerts.map((alert) => alert.summary), [
          'twice',
          for (var n = 502; n > 3; n--) 'red$n',
        ]);
        expect(red.omittedCount, 3);
        final admin = await snapshot('admin');
        expect(admin.alerts.map((alert) => alert.summary), [
          for (var n = 501; n > 1; n--) 'blue$n',
        ]);
        expect(admin.omittedCount, 504);
        final outsider = await snapshot('outsider');
        expect(outsider.alerts, isEmpty);
        expect(outsider.omittedCount, 0);

        // Around the limit, with only the alert ID to order equal times.
        await session.db.unsafeExecute(
          'UPDATE alerts SET "firingSince"=now() WHERE team_id=\'red\'',
        );
        for (final total in [501, 500, 499]) {
          await session.db.unsafeExecute(
            "DELETE FROM alerts WHERE team_id='red' AND id NOT IN (SELECT id "
            "FROM alerts WHERE team_id='red' ORDER BY id LIMIT ${total - 1})",
          );
          final ids = [
            for (final row in await h.rows(
              "SELECT id FROM alerts WHERE team_id='red' ORDER BY id",
            ))
              '${row['id']}',
          ];
          final limited = await snapshot('red');
          expect(limited.alerts.map((alert) => '${alert.id}'), [
            '${await h.alertId('twice')}',
            ...ids.take(499),
          ]);
          expect(limited.alerts, hasLength(total > 500 ? 500 : total));
          expect(limited.omittedCount, total > 500 ? 1 : 0);
        }
      });

      test('SN5 Names follow returned alerts', () async {
        await member('red');
        final ids = <String, int>{};
        for (final (index, alert) in [
          'named',
          'resolved',
          'unnamed',
          'hidden',
          'later',
        ].indexed) {
          final id = ids[alert] = await h.alertId(alert);
          await session.db.unsafeExecute(
            'UPDATE alerts SET "sourceInstance"=\'${namedSource(index)}\','
            "status='${alert == 'resolved' ? 'resolved' : 'firing'}' "
            'WHERE id=$id',
          );
        }
        await label('hidden', 'red');
        // Rewrites the first row, so that it no longer comes first on disk.
        await session.db.unsafeExecute(
          'UPDATE alerts SET version=2 WHERE id=${ids['named']}',
        );
        await session.db.unsafeSimpleExecute('''
DELETE FROM activity;
INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
SELECT now(),'alert',id,n,'changed','pipeline'
FROM (VALUES (1,${ids['unnamed']}),(2,${ids['named']}),(3,${ids['hidden']}),
  (4,999999),(5,${ids['named']}),(6,${ids['resolved']}),(7,${ids['later']})) v(n,id)
ORDER BY n;
''');
        Future<(AlertSnapshot, FeedPage)> read(String person) async {
          final reader = teamReader(people[person]!);
          while (true) {
            final page = await FeedReader(session).feed(reader, 'v1.0.0', 4);
            if (!page.heldBack) return (await snapshot(person), page);
          }
        }

        Map<String, Object?> plain(SerializableModel model) {
          final json = model.toJson() as Map<String, Object?>;
          for (final row
              in (json['alerts']! as List).cast<Map<String, Object?>>()) {
            row.remove('sourceName');
          }
          return json;
        }

        // Without any active configuration there are no names.
        final (unnamed, unnamedPage) = await read('outsider');
        expect(unnamed.alerts.map((a) => a.sourceName), everyElement(isNull));
        await publishSourceNames(session, {
          namedSource(0): 'icinga-fra',
          namedSource(1): 'old-west',
          namedSource(2): null,
          namedSource(3): 'payroll-fra',
          namedSource(4): 'am-prod',
        });
        final (named, page) = await read('outsider');
        expect(
          {for (final a in named.alerts) a.summary: a.sourceName},
          {'named': 'icinga-fra', 'unnamed': null, 'later': 'am-prod'},
        );
        expect(
          [for (final a in page.alerts) (a.summary, a.status, a.sourceName)],
          [
            ('named', 'firing', 'icinga-fra'),
            ('resolved', 'resolved', 'old-west'),
            ('unnamed', 'firing', null),
          ],
        );
        expect(page.entries.map((e) => e.entityVersion), [1, 2, 5, 6]);
        expect(page.more, isTrue);
        expect('$page', isNot(contains('am-prod')));
        for (final answer in ['$named', '$page']) {
          expect(answer, isNot(contains('payroll-fra')));
        }
        expect(plain(page), plain(unnamedPage));
        expect(
          plain(named)..remove('cursor'),
          plain(unnamed)..remove('cursor'),
        );
        final (full, _) = await read('red');
        expect(
          full.alerts.singleWhere((a) => a.summary == 'hidden').sourceName,
          'payroll-fra',
        );
      });

      test('More teams need no more statements', () async {
        await h.alertId('alert');
        Future<int> statements() async {
          final counted = CountingSession(session);
          await FeedReader(counted).snapshot(teamReader(people['outsider']!));
          await counted.close();
          return counted.statements;
        }

        final none = await statements();
        await publishSourceNames(session, {
          for (var n = 0; n < 10; n++) namedSource(n): 'source-$n',
        });
        expect(await statements(), none);
        await session.db.unsafeSimpleExecute('''
INSERT INTO team SELECT 'team'||n,'Team' FROM generate_series(1,1000) n;
INSERT INTO team_member SELECT '${people['outsider']!.id}','team'||n,'viewer'
FROM generate_series(1,50) n;
''');
        expect(await statements(), none);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
