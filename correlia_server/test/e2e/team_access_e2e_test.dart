@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart' show Connection;
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/team_fixture.dart';
import '../support/test_people.dart';

const _missing = 99999;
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
  static Future<ChildServer> start(OperatorProcess p, [String? gate]) =>
      p.start(
        overrides: {
          'CORRELIA_TEST_INCIDENT_RACE': 'true',
          'CORRELIA_TEST_INCIDENT_AFTER_WRITE_GATE': ?gate,
        },
      );

  /// Gives Sam exactly the team [roles].
  Future<void> become(Map<String, String> roles) async {
    await pg.execute("DELETE FROM team_member WHERE person_id='${sam.id}'");
    for (final MapEntry(key: team, value: role) in roles.entries) {
      await pg.execute(teamGrant(sam.id, team, role));
    }
  }

  /// Adds an incident of [team] with two firing members.
  Future<({int id, int alert})> incident(
    String team,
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
    await pg.execute(teamIncident(id, team));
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
      final holding = await _Teams.start(t.p, gate);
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
