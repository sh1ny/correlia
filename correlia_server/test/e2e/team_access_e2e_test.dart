@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart' show Connection;
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/incident_fixture.dart' show incidentRule;
import '../support/incident_operator_pipeline.dart';
import '../support/incident_operator_process.dart';
import '../support/incident_pipeline.dart' show problem;
import '../support/output_process.dart' show postOutputAlert;
import '../support/team_fixture.dart';
import '../support/test_people.dart';

const _missing = 99999;
const _noEvent = '99999999-9999-4999-8999-999999999999';
const _denied = 'operator_access_denied';

/// One server, its database and the installation viewer Sam.
final class _Teams {
  _Teams(this.p, this.api, this.pg, this.sam);

  final OperatorProcess p;
  final ChildServer api;
  final Connection pg;
  final TestPerson sam;

  static Future<void> run(Future<void> Function(_Teams) body) =>
      withOperatorProcess((p) async {
        final api = await start(p);
        final pg = await p.connect();
        await fixOperatorClock(pg);
        await body(
          _Teams(p, api, pg, await p.join(api, 'sam', PersonRole.viewer)),
        );
      });

  /// Starts a server on which a slow machine cannot use up the time limit.
  static Future<ChildServer> start(
    OperatorProcess p, {
    String? gate,
    String role = 'api',
  }) => p.start(
    role: role,
    overrides: {
      'CORRELIA_TEST_INCIDENT_RACE': 'true',
      'CORRELIA_TEST_INCIDENT_AFTER_WRITE_GATE': ?gate,
    },
  );

  /// Gives [person], or Sam, exactly the team [roles].
  Future<void> become(Map<String, String> roles, {TestPerson? person}) async {
    final id = (person ?? sam).id;
    await pg.execute("DELETE FROM team_member WHERE person_id='$id'");
    for (final MapEntry(key: team, value: role) in roles.entries) {
      await pg.execute(teamGrant(id, team, role));
    }
  }

  /// Adds an incident of [team], or of none, with two firing members.
  Future<({int id, int alert})> incident(
    String? team,
    String name, {
    String state = 'open',
    String rule = 'r',
  }) async {
    final id = await operatorIncident(
      pg,
      group: name,
      state: state,
      rule: rule,
    );
    if (team != null) await pg.execute(teamIncident(id, team));
    final alert = await operatorMember(pg, id, '$name-one');
    await operatorMember(pg, id, '$name-two');
    return (id: id, alert: alert);
  }

  /// Makes storage look full, or takes the limit away.
  Future<void> storageFull(bool full) => pg.execute(
    'UPDATE pipeline_queue_policy SET disk_watermark_percent=100,'
    'disk_budget_bytes=${full ? 1048576 : 'NULL'}',
  );

  Future<OperatorWireReply> send(
    String method,
    Map<String, Object?> args, {
    TestPerson? by,
    ChildServer? to,
  }) => operatorRpc(to ?? api, method, args, token: (by ?? sam).token);

  Future<Map<String, Object?>> succeed(
    String method,
    Map<String, Object?> args, {
    ChildServer? to,
  }) async {
    final reply = await send(method, args, to: to);
    expect(reply.status, 200, reason: '$method: ${reply.body}');
    return jsonDecode(reply.body) as Map<String, Object?>;
  }

  /// Checks that every one of [calls] gets the same refusal with [code] and
  /// changes nothing.
  Future<void> refuseAll(
    String code,
    Iterable<(String, Map<String, Object?>)> calls,
  ) async {
    final before = await operatorState(pg);
    final replies = {
      for (final (method, args) in calls) await send(method, args),
    };
    expect(replies, hasLength(1));
    expect(replies.single.status, 400);
    expect(operatorError(replies.single), code);
    expect(await operatorState(pg), before);
  }
}

/// One readable incident, one below its threshold and one stored event for
/// each of red, blue and no team ("public").
final class _Evidence {
  _Evidence._(this.t, this._incidents, this._events);

  final _Teams t;
  final Map<String, ({int id, int alert})> _incidents;
  final Map<String, Map<String, Object?>> _events;

  /// The stamp of the roles in the last [readable] answers.
  String? stamp;

  /// Stores everything. The [receiver] of the alerts is another process than
  /// the one that [_Teams.send] asks.
  static Future<_Evidence> add(_Teams t, ChildServer receiver) async {
    final incidents = <String, ({int id, int alert})>{};
    for (final group in ['red', 'blue', 'public']) {
      final team = group == 'public' ? null : group;
      await t.incident(team, '$group-hidden');
      final (:id, :alert) = await t.incident(team, group);
      incidents[group] = (id: id, alert: alert);
      await t.pg.execute(
        'UPDATE incidents SET crossed_version=1,crossed_seconds=0,'
        'crossed_nanos=0 WHERE id=$id',
      );
    }
    await postOutputAlert(
      receiver,
      alerts: [
        for (final group in incidents.keys) {'alertname': group},
      ],
    );
    List<List<Object?>> stored;
    do {
      stored = await t.pg.execute(
        'SELECT a.summary,e.event_id::text,e.observed_at FROM events e '
        'JOIN alerts a ON a.fingerprint=correlia_event_subject(e.payload)',
      );
    } while (stored.length < incidents.length);
    // Nothing in this release gives an alert its key.
    await t.pg.execute(
      "UPDATE alerts SET team_id=summary WHERE summary IN ('red','blue')",
    );
    return _Evidence._(t, incidents, {
      for (final [group, id, observed] in stored)
        group as String: {
          'eventId': id,
          'observedAt': (observed as DateTime).toUtc().toIso8601String(),
        },
    });
  }

  /// The groups that [person] reads on [server], once every protected read
  /// agrees on them. A group that is not returned was answered as absent.
  Future<Set<String>> readable(
    TestPerson person, {
    ChildServer? server,
    bool simulates = true,
  }) async {
    Future<OperatorWireReply> ask(
      String endpoint,
      String method, [
      Map<String, Object?> args = const {},
    ]) async {
      while (true) {
        final reply = await operatorRpc(
          server ?? t.api,
          method,
          args,
          token: person.token,
          endpoint: endpoint,
        );
        // Only a slow machine uses up the time limit of so small a read.
        if (operatorError(reply) != 'console_read_failed') return reply;
      }
    }

    Map<String, Object?> body(OperatorWireReply reply) {
      expect(reply.status, 200, reason: reply.body);
      return jsonDecode(reply.body) as Map<String, Object?>;
    }

    final list = body(await ask('incidentConsole', 'snapshot'));
    final shown = {for (final row in list['rows'] as List) (row as Map)['id']};
    final groups = {
      for (final MapEntry(key: group, value: incident) in _incidents.entries)
        if (shown.contains('${incident.id}')) group,
    };
    expect(shown, hasLength(groups.length));
    expect(
      [
        for (final total in [
          'openTotal',
          'endedTotal',
          'hiddenOpen',
          'hiddenResolved',
        ])
          list[total],
      ],
      [groups.length, 0, groups.length, 0],
    );
    expect(list['cursor'], matches(r'^v1\.\d+\.\d+$'));

    // The alerts of incidents below their threshold follow their own key, and
    // these have none.
    final alerts = body(await ask('alertConsole', 'snapshot'));
    expect(
      {for (final alert in alerts['alerts'] as List) (alert as Map)['summary']},
      {
        for (final group in groups) ...[group, '$group-one', '$group-two'],
        for (final group in _incidents.keys) ...[
          '$group-hidden-one',
          '$group-hidden-two',
        ],
      },
    );
    expect(alerts['omittedCount'], 0);
    expect(alerts['cursor'], matches(r'^v1\.\d+\.\d+$'));
    expect(alerts['accessStamp'], list['accessStamp']);
    stamp = alerts['accessStamp'] as String?;

    Future<List<OperatorWireReply>> parent(int id, int alert) async => [
      await ask('incidentConsole', 'members', {'incidentId': '$id'}),
      await ask('incidentConsole', 'refresh', {
        'incidentId': '$id',
        'alertIds': ['$alert'],
        'includeRelated': true,
      }),
    ];
    final absent = await parent(_missing, _missing);
    expect(absent.map(operatorError), ['not_found', 'not_found']);
    final noEvent = await ask('ruleSimulator', 'simulate', {
      ..._events['public']!,
      'eventId': _noEvent,
    });
    for (final group in _incidents.keys) {
      final (:id, :alert) = _incidents[group]!;
      final replies = await parent(id, alert);
      final simulation = await ask(
        'ruleSimulator',
        'simulate',
        _events[group]!,
      );
      if (groups.contains(group)) {
        final [members, refresh] = [...replies.map(body)];
        expect((members['total'], members['firing']), (2, 2));
        expect(refresh['rows'], hasLength(1));
      } else {
        expect(replies, absent, reason: group);
      }
      if (!simulates) {
        expect(simulation.status, 400);
        expect(simulation.body, contains('Console access denied'));
        expect(simulation, noEvent);
      } else if (groups.contains(group)) {
        expect(body(simulation)['error'], isNull);
        expect(body(simulation)['storedSnapshotId'], isNotNull);
      } else {
        expect(simulation, noEvent, reason: group);
        expect(simulation.body, contains('event_not_found'));
      }
    }
    return groups;
  }

  /// How the server answers when [person] asks for the notes of each group.
  Future<Map<String, String>> notes(TestPerson person) async => {
    for (final MapEntry(key: group, value: incident) in _incidents.entries)
      group: switch (await t.send('listNotes', {
        'incidentId': '${incident.id}',
      }, by: person)) {
        (status: 200, body: _) => 'allowed',
        final refused => operatorError(refused)!,
      },
  };
}

Map<String, Object?> _pair(
  String method,
  (int, int) source,
  (int, int) other,
  int serial,
) => {
  ...actionArgs(source.$1, source.$2, serial),
  if (method == 'merge') ...{
    'targetIncidentId': '${other.$1}',
    'targetExpectedVersion': '${other.$2}',
  } else ...{
    'relatedIncidentId': '${other.$1}',
    'relatedExpectedVersion': '${other.$2}',
  },
};

void main() {
  test(
    'TR5 Same session across a grant change',
    () => _Teams.run((t) async {
      final other = await _Teams.start(t.p, role: 'all');
      final evidence = await _Evidence.add(t, other);
      final olga = await t.p.join(t.api, 'olga');
      final stamps = <String?>{};
      Future<void> reads(Set<String> groups) async {
        final own = <String?>{};
        for (final server in [t.api, other]) {
          expect(await evidence.readable(olga, server: server), groups);
          own.add(evidence.stamp);
        }
        // Both servers agree, and no two sets of roles give the same stamp.
        expect(own, {matches(r'^[0-9a-f]{32}$')});
        expect(stamps.add(own.single), isTrue);
      }

      await t.become({'blue': 'viewer'}, person: olga);
      // The other server delivers events meanwhile, which changes the outbox.
      Future<List<String>> state() async =>
          (await operatorState(t.pg))..removeLast();
      final before = await state();
      await reads({'blue', 'public'});
      await t.become({}, person: olga);
      await reads({'public'});
      await t.become({'blue': 'operator', 'red': 'viewer'}, person: olga);
      await reads({'red', 'blue', 'public'});
      await t.become({'red': 'viewer'}, person: olga);
      await reads({'red', 'public'});
      expect(await state(), before);
    }),
  );

  test('TR6 Refusing check', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([incidentRule('r', count: 2)]);
    await f.commit([
      problem('a', 1),
      problem('b', 1),
      problem('c', 1, labels: {'grp': 'below-threshold'}),
    ], 1);
    await f.session.db.unsafeExecute("UPDATE person SET role='admin'");
    final [event, notice, _] = await f.p.rows(
      'SELECT event_id::text AS id,observed_at FROM events ORDER BY event_id',
    );
    await f.session.db.unsafeExecute(
      'UPDATE events SET raw_observed_at=NULL,raw_id=NULL,system_activity_id=1 '
      "WHERE event_id='${notice['id']}'",
    );
    final incident = (await f.ids()).first;
    final alert = await f.alertId('a');
    final console = f.client.incidentConsole;
    Future<Map<String, Object?>> simulate(Object? id) async =>
        (await f.client.ruleSimulator.simulate(
          eventId: id as String,
          observedAt: (event['observed_at'] as DateTime)
              .toUtc()
              .toIso8601String(),
        )).toJson();
    Object? error(Map<String, Object?> result) =>
        (result['error'] as Map?)?['code'];

    /// Everything the admin can count, then both reads of one incident.
    Future<List<int>> counts() async {
      final list = await console.snapshot();
      final alerts = await f.client.alertConsole.snapshot();
      return [
        list.rows.length,
        list.openTotal,
        list.endedTotal,
        list.hiddenOpen,
        list.hiddenResolved,
        alerts.alerts.length,
        alerts.omittedCount,
      ];
    }

    List<Future<Object> Function()> parent(int id) => [
      () => console.members('$id'),
      () => console.refresh('$id', ['$alert'], includeRelated: true),
    ];

    Future<void> allowed() async {
      expect(await counts(), [1, 1, 0, 1, 0, 3, 0]);
      for (final read in parent(incident)) {
        await read();
      }
      expect(error(await simulate(event['id'])), isNull);
      expect(error(await simulate(notice['id'])), 'raw_unavailable');
    }

    await allowed();
    f.runtime.teamAccessForTest = const NoAccess();
    expect(await counts(), everyElement(0));
    for (final id in [incident, _missing]) {
      for (final read in parent(id)) {
        await expectLater(
          read(),
          throwsA(
            isA<IncidentConsoleException>().having(
              (e) => e.code,
              'code',
              'not_found',
            ),
          ),
        );
      }
    }
    final unknown = await simulate(_noEvent);
    expect(error(unknown), 'event_not_found');
    for (final stored in [event, notice]) {
      expect(await simulate(stored['id']), unknown);
    }
    f.runtime.teamAccessForTest = null;
    await allowed();
  });

  test(
    'TR7 Separate roles',
    () => _Teams.run((t) async {
      final evidence = await _Evidence.add(
        t,
        await _Teams.start(t.p, role: 'all'),
      );
      final olga = await t.p.join(t.api, 'olga');
      await t.become({'blue': 'operator'});
      await t.become({'red': 'viewer'}, person: olga);
      expect(await evidence.readable(t.sam, simulates: false), {
        'blue',
        'public',
      });
      expect(await evidence.readable(olga), {'red', 'public'});
      expect(await evidence.notes(t.sam), {
        'red': 'not_found',
        'blue': 'allowed',
        'public': _denied,
      });
      expect(await evidence.notes(olga), {
        'red': _denied,
        'blue': 'not_found',
        'public': 'allowed',
      });
    }),
  );

  test(
    'P10 Removal clears every team role',
    () => _Teams.run((t) async {
      final people = await t.p.admin(t.api);
      final kim = await t.p.join(t.api, 'kim', PersonRole.viewer);
      const email = 'sam@example.test';
      await t.become({'red': 'viewer', 'blue': 'operator'});
      await t.pg.execute(teamGrant(kim.id, 'blue', 'operator'));
      Future<List<String>> roles(TestPerson person) async => [
        for (final row in await t.pg.execute(
          'SELECT team_id,role FROM team_member '
          "WHERE person_id='${person.id}' ORDER BY team_id",
        ))
          '${row[0]} ${row[1]}',
      ];
      final blue = await t.incident('blue', 'blue');
      final note = {...actionArgs(blue.id, 1, 1), 'body': 'private-note'};
      final saved = await t.send('addNote', note);
      expect(saved.status, 200, reason: saved.body);

      await people.changeRole(email, PersonRole.incidentOperator);
      expect(await roles(t.sam), ['blue operator', 'red viewer']);
      await people.remove(email);
      expect(await roles(t.sam), isEmpty);
      expect((await t.send('addNote', note)).status, 401);

      Future<void> comeBack(PersonRole role, String refusal) async {
        await people.invite(email, role);
        final token = await t.p.signIn(t.api, email);
        final me = await t.p.client(t.api, token).me.get();
        expect((me.id, me.role), (t.sam.id, role));
        expect(await roles(t.sam), isEmpty);
        for (final (method, args) in [
          ('addNote', note),
          ('listNotes', {'incidentId': '${blue.id}'}),
        ]) {
          final reply = await t.send(
            method,
            args,
            by: (token: token, id: me.id),
          );
          expect(operatorError(reply), refusal, reason: '$role $method');
        }
        await people.remove(email);
      }

      await comeBack(PersonRole.viewer, _denied);
      await comeBack(PersonRole.incidentOperator, 'not_found');
      expect(await roles(kim), ['blue operator']);
      expect(await t.send('addNote', note, by: kim), isNot(saved));
    }),
  );

  test(
    'I5 Losing access hides a saved result',
    () => _Teams.run((t) async {
      const both = {'red': 'operator', 'blue': 'operator'};
      await t.become(both);
      final requests = <(String, Map<String, Object?>, OperatorWireReply)>[];
      for (final (serial, method) in [
        'merge',
        'link',
        'split',
        'addNote',
      ].indexed) {
        final red = await t.incident('red', 'red-$method');
        final blue = await t.incident('blue', 'blue-$method');
        final args = switch (method) {
          'split' => {
            ...actionArgs(red.id, 1, serial),
            'alertId': '${red.alert}',
          },
          'addNote' => {...actionArgs(red.id, 1, serial), 'body': 'private'},
          _ => _pair(method, (red.id, 1), (blue.id, 1), serial),
        };
        final reply = await t.send(method, args);
        expect(reply.status, 200, reason: reply.body);
        requests.add((method, args, reply));
      }
      // The exact requests, changed ones that still name the hidden incident,
      // and the same for an incident that does not exist.
      final retries = [
        for (final (method, args, _) in requests)
          for (final change in [
            const <String, Object?>{},
            {'expectedVersion': '7'},
            {'incidentId': '$_missing'},
          ])
            (method, {...args, ...change}),
      ];
      final stored = await operatorState(t.pg);
      for (final full in [false, true]) {
        await t.storageFull(full);
        await t.become({'blue': 'operator'});
        await t.refuseAll('not_found', retries);
        await t.become({'blue': 'viewer'});
        await t.refuseAll(_denied, retries);
        await t.become({'red': 'viewer', 'blue': 'viewer'});
        await t.refuseAll(_denied, retries);
        // Seeing an incident is not enough, even for its own saved result.
        await t.become({'red': 'viewer', 'blue': 'operator'});
        await t.refuseAll(_denied, [
          for (final (method, args, _) in requests) (method, args),
        ]);
        await t.become(both);
        for (final (method, args, reply) in requests) {
          expect(await t.send(method, args), reply);
        }
      }
      expect(await operatorState(t.pg), stored);
    }),
  );

  test(
    'I6 Changed request names only accessible incidents',
    () => _Teams.run((t) async {
      await t.become({'red': 'operator', 'blue': 'operator'});
      final red = await t.incident('red', 'red');
      final blue = await t.incident('blue', 'blue');
      final other = await t.incident('blue', 'other');
      final link = _pair('link', (red.id, 1), (blue.id, 1), 1);
      final merge = _pair('merge', (blue.id, 2), (red.id, 2), 2);
      final linked = await t.succeed('link', link);
      await t.succeed('merge', merge);
      // A link has no direction. A merge has one.
      expect(
        await t.succeed('link', _pair('link', (blue.id, 1), (red.id, 1), 1)),
        linked,
      );
      await t.refuseAll('idempotency_conflict', [
        ('merge', _pair('merge', (red.id, 2), (blue.id, 2), 2)),
      ]);

      await t.become({'blue': 'operator'});
      await t.refuseAll('idempotency_conflict', [
        for (final serial in [1, 2]) ...[
          ('acknowledge', actionArgs(blue.id, 1, serial)),
          ('link', _pair('link', (blue.id, 1), (other.id, 1), serial)),
          ('merge', _pair('merge', (blue.id, 2), (other.id, 2), serial)),
        ],
      ]);
    }),
  );

  test(
    'I9 Hidden, absent and readable controls',
    () => _Teams.run((t) async {
      final hidden = await t.incident('red', 'hidden');
      final closed = await t.incident('red', 'closed', state: 'closed');
      final target = await t.incident('blue', 'target');
      await t.pg.execute(
        'INSERT INTO incident_notes(incident_id,note_version,actor_ref,created_at,body) '
        "VALUES (${hidden.id},1,'person:x',correlia_now(),'private-note')",
      );

      /// The same calls on a red incident and on none, and what is wrong with
      /// them.
      List<(String, Map<String, Object?>, String?)> calls(int id, int shut) => [
        for (final (method, args) in operatorCalls(id, target.id, hidden.alert))
          (method, args, null),
        for (final (method, args) in operatorCalls(
          id,
          target.id,
          7,
          version: 9,
        ))
          (method, args, 'stale_version'),
        for (final (method, args) in operatorCalls(
          shut,
          target.id,
          closed.alert,
        ))
          (
            method,
            // The note before the link raises the closed incident's version.
            {...args, if (method == 'link') 'expectedVersion': '2'},
            'closed',
          ),
        for (final (method, args) in operatorCalls(id, target.id, 7)) ...[
          (method, {...args, 'requestId': 'bad', 'limit': 0}, 'invalid_input'),
          (
            method,
            {...args, 'expectedVersion': '0', 'afterVersion': '0'},
            'invalid_input',
          ),
        ],
        ('split', {...actionArgs(id, 1, 18), 'alertId': '7'}, 'inactive'),
        ('listNotes', {'incidentId': '$id', 'afterVersion': '1'}, null),
      ];

      final red = calls(hidden.id, closed.id);
      final none = calls(_missing, _missing);
      final before = await operatorState(t.pg);
      for (final (roles, valid, invalid) in [
        (<String, String>{}, _denied, _denied),
        ({'blue': 'viewer'}, _denied, _denied),
        ({'blue': 'operator'}, 'not_found', 'invalid_input'),
      ]) {
        await t.become(roles);
        for (final (index, (method, args, wrong)) in red.indexed) {
          final reply = await t.send(method, args);
          final reason = '$roles $method $args';
          expect(reply.status, 400, reason: reason);
          expect(
            operatorError(reply),
            wrong == 'invalid_input' ? invalid : valid,
            reason: reason,
          );
          expect(await t.send(method, none[index].$2), reply, reason: reason);
        }
      }
      expect(await operatorState(t.pg), before);

      // An operator of both teams gets the answer the incident itself gives.
      await t.become({'red': 'operator', 'blue': 'operator'});
      for (final (method, args, wrong) in red.skip(8)) {
        final reply = await t.send(method, args);
        final code = operatorError(reply);
        final reason = '$method $args: ${reply.body}';
        if (method == 'listNotes' && wrong != 'invalid_input') {
          expect(reply.status, 200, reason: reason);
        } else if (wrong == 'closed') {
          expect(
            (reply.status, code),
            switch (method) {
              'acknowledge' || 'unacknowledge' => (400, 'incident_closed'),
              'close' => (400, 'already_closed'),
              'merge' || 'split' => (400, 'incident_not_open'),
              'addNote' || 'link' => (200, null),
              _ => throw StateError('No expected answer for $method'),
            },
            reason: reason,
          );
        } else if (wrong == 'inactive') {
          expect(code, 'member_not_active', reason: reason);
        } else {
          expect(code, wrong, reason: reason);
        }
      }
      await t.succeed(red.first.$1, red.first.$2);
    }),
  );

  test(
    'I10 Both sides before either state',
    () => _Teams.run((t) async {
      final blue = (await t.incident('blue', 'blue')).id;
      final green = (await t.incident('green', 'green')).id;
      final red = (await t.incident('red', 'red')).id;
      final foreign = (await t.incident('green', 'foreign', rule: 'q')).id;
      List<(String, Map<String, Object?>)> pairs(List<(int, int)> sides) => [
        for (final (one, two) in sides)
          for (final (first, second) in [(one, two), (two, one)])
            for (final method in ['merge', 'link'])
              for (final version in [1, 9])
                (method, _pair(method, (first, version), (second, 1), 1)),
      ];
      for (final full in [false, true]) {
        await t.storageFull(full);
        final hidden = pairs([
          for (final side in [red, _missing])
            for (final other in [blue, green, foreign]) (side, other),
          (red, _missing),
        ]);
        await t.become({'blue': 'operator', 'green': 'viewer'});
        await t.refuseAll('not_found', hidden);
        await t.refuseAll(_denied, pairs([(blue, green), (blue, foreign)]));
        await t.become({'blue': 'viewer', 'green': 'viewer'});
        await t.refuseAll(_denied, hidden);
      }
    }),
  );

  test(
    'I11 Private pages require current parent rights',
    () => _Teams.run((t) async {
      const both = {'red': 'operator', 'blue': 'operator'};
      await t.become(both);
      final red = (await t.incident('red', 'red')).id;
      final target = (await t.incident('blue', 'blue')).id;
      for (final version in [1, 2]) {
        await t.succeed('addNote', {
          ...actionArgs(red, version, version),
          'body': 'private-$version',
        });
      }
      Future<Map<String, Object?>> page([Object? after]) =>
          t.succeed('listNotes', {
            'incidentId': '$red',
            'limit': 1,
            'afterVersion': ?after,
          });
      final first = await page();
      final cursor = first['nextVersion'];
      expect(cursor, '2');
      final second = await page(cursor);
      expect('$second', contains('private-2'));

      // The merge closes the source. Its notes stay with it.
      await t.succeed('merge', _pair('merge', (red, 3), (target, 1), 3));
      expect(await page(cursor), second);
      Iterable<(String, Map<String, Object?>)> pages(Iterable<int> parents) => [
        for (final id in parents)
          for (final after in [null, '2', '3'])
            (
              'listNotes',
              {'incidentId': '$id', 'limit': 1, 'afterVersion': ?after},
            ),
      ];
      await t.become({'red': 'viewer', 'blue': 'operator'});
      await t.refuseAll(_denied, pages([red]));
      await t.become({'blue': 'operator'});
      await t.refuseAll('not_found', pages([red, _missing]));
      await t.become({});
      await t.refuseAll(_denied, pages([red, _missing]));

      await t.become(both);
      expect(await page(cursor), second);
      final empty = await page('3');
      expect(empty['notes'], isEmpty);
      expect(empty['nextVersion'], isNull);
    }),
  );

  test(
    'AC14 Same session after a team change',
    () => _Teams.run((t) async {
      final gate = '${t.p.environment['TEST_GATE_PATH']}-team';
      final holding = await _Teams.start(t.p, gate: gate);
      await t.become({'red': 'operator', 'blue': 'operator'});
      final red = (await t.incident('red', 'red')).id;
      final blue = (await t.incident('blue', 'blue')).id;
      final merge = _pair('merge', (blue, 1), (red, 1), 1);
      final writing = t.send('merge', merge, to: holding);
      try {
        await waitForOperatorWrite(gate, writing);
        await t.become({'blue': 'operator'});
      } finally {
        await signalOperatorGate(gate, 'continue');
      }
      // Already let in, so it finishes. The next call is checked again.
      final merged = await writing;
      expect(merged.status, 200, reason: merged.body);
      await t.refuseAll('not_found', [
        ('merge', merge),
        ('acknowledge', actionArgs(red, 2, 2)),
      ]);

      await t.become({'red': 'operator', 'blue': 'operator'});
      final stored = await operatorState(t.pg);
      for (final server in [t.api, holding]) {
        expect(await t.send('merge', merge, to: server), merged);
      }
      expect(await operatorState(t.pg), stored);
      final version = (jsonDecode(merged.body) as Map)['relatedVersion'];
      await t.succeed(
        'acknowledge',
        actionArgs(red, int.parse('$version'), 2),
        to: holding,
      );
    }),
  );
}
