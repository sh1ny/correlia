@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart' show Connection;
import 'package:test/test.dart';

import '../support/approved_calls.dart';
import '../support/child_server.dart';
import '../support/incident_fixture.dart' show incidentRule;
import '../support/incident_operator_pipeline.dart';
import '../support/incident_operator_process.dart';
import '../support/incident_pipeline.dart' show problem;
import '../support/output_process.dart';
import '../support/readable_feed.dart';
import '../support/sign_in_process.dart';
import '../support/team_fixture.dart';
import '../support/test_people.dart';

const _unknown = '99999999-9999-4999-8999-999999999999';

/// Every open incident, but not in the default order.
const _query = {'status': 'open', 'severity': 'any', 'sort': 'changed'};

/// The same with a text that the list calls refuse.
const _wrongQuery = {..._query, 'q': ' '};

typedef _Call = (PersonRole minimum, String path, Map<String, Object?> input);

/// Every protected call the owner approved. [incident] exists. Where a call
/// takes input that can be wrong, it is, so a refusal that came after the
/// input was read would show.
List<_Call> _protected(int incident) => [
  (.viewer, 'me/get', {}),
  (.viewer, 'alertConsole/snapshot', {}),
  (.viewer, 'alertConsole/feed', {'cursor': 'bad-cursor', 'limit': 10}),
  (.viewer, 'incidentConsole/snapshot', {'query': _wrongQuery}),
  (
    .viewer,
    'incidentConsole/feed',
    {'cursor': 'bad-cursor', 'limit': 10, 'query': _wrongQuery},
  ),
  (.viewer, 'incidentConsole/choices', {'kind': 'team', 'prefix': 'bad\n'}),
  (.viewer, 'incidentConsole/members', {'incidentId': 'bad-id'}),
  (
    .viewer,
    'incidentConsole/refresh',
    {
      'incidentId': 'bad-id',
      'alertIds': ['bad-id'],
      'includeRelated': true,
    },
  ),
  (.viewer, 'incidentConsole/saveView', {'name': 'bad\n', 'description': ''}),
  (.viewer, 'incidentConsole/removeView', {'id': 'bad-id'}),
  for (final (serial, action) in [
    'close',
    'merge',
    'split',
    'link',
    'addNote',
    'unacknowledge',
    'acknowledge',
  ].indexed)
    (
      .incidentOperator,
      'incidentOperator/$action',
      {
        ...actionArgs(incident, 1, serial + 1),
        ...switch (action) {
          'merge' => {
            'targetIncidentId': 'bad-id',
            'targetExpectedVersion': '1',
          },
          'link' => {
            'relatedIncidentId': 'bad-id',
            'relatedExpectedVersion': '1',
          },
          'split' => {'alertId': 'bad-id'},
          'addNote' => {'body': 'a note'},
          _ => const {},
        },
      },
    ),
  (.incidentOperator, 'incidentOperator/listNotes', {'incidentId': 'bad-id'}),
  (.incidentOperator, 'icinga2Stream/status', {'sourceId': _unknown}),
  (
    .incidentOperator,
    'mappingPreview/preview',
    {'sourceId': _unknown, 'sample': 'bad', 'draftMapping': 'bad'},
  ),
  (.incidentOperator, 'ruleSimulator/simulate', {'draftMatcher': 'bad'}),
  (.admin, 'deadLetter/status', {}),
  (
    .admin,
    'deadLetter/list',
    {
      'filter': {'kind': 'raw'},
      'limit': -1,
    },
  ),
  (
    .admin,
    'deadLetter/replay',
    {'kind': 'raw', 'occurrence': 1},
  ),
  (
    .admin,
    'deadLetter/replayBatch',
    {
      'filter': {'kind': 'raw'},
      'limit': -1,
    },
  ),
  (.admin, 'people/invite', {'email': 'bad', 'role': 'viewer'}),
  (.admin, 'people/changeRole', {'email': 'bad', 'role': 'viewer'}),
  (.admin, 'people/remove', {'email': 'bad'}),
  (.admin, 'teams/create', {'key': 'bad', 'name': ''}),
  (.admin, 'teams/rename', {'key': 'bad', 'name': ''}),
  (.admin, 'teams/search', {'prefix': 'bad\n'}),
  (.admin, 'teams/listMembers', {'key': 'bad', 'after': 'bad'}),
  (
    .admin,
    'teams/setMember',
    {'key': 'bad', 'email': 'bad', 'role': 'bad'},
  ),
];

bool _isIncidentWork(_Call call) => call.$2.startsWith('incidentOperator/');

/// How a signed-in person without the role is refused.
final _roleRefusal = RegExp(
  '"message":"Console access denied"|"code":"operator_access_denied"|'
  '"reason":"notAdmin"',
);

Future<RawReply> _send(ChildServer child, _Call call, String? token) => rawCall(
  child,
  call.$2,
  call.$3,
  headers: {if (token != null) 'authorization': 'Bearer $token'},
);

Future<void> _expectAdmitted(
  ChildServer child,
  _Call call,
  TestPerson person,
) async {
  final reply = await _send(child, call, person.token);
  final reason = '${call.$2}: ${reply.status} ${reply.body}';
  expect(reply.status, anyOf(200, 400), reason: reason);
  expect(reply.body, isNot(contains(_roleRefusal)), reason: reason);
  // A reply about the arguments' shape would mean the call never ran.
  expect(reply.body, isNot(contains('parameter')), reason: reason);
}

Future<void> _expectRoleRefused(
  ChildServer child,
  _Call call,
  TestPerson person,
) async {
  final reply = await _send(child, call, person.token);
  final reason = '${call.$2}: ${reply.status} ${reply.body}';
  expect(reply.status, 400, reason: reason);
  expect(reply.body, contains(_roleRefusal), reason: reason);
  expect(reply.body, isNot(contains('bad')), reason: reason);
}

/// Everything a protected call could change.
Future<List<String>> _effects(Connection pg) async => [
  for (final table in [
    'incidents',
    'incident_notes',
    'incident_operator_requests',
    'activity',
    'outbox',
    'raw_inbox',
    'person',
    'team',
    'team_member',
    'incident_view',
  ])
    '${await pg.execute('SELECT t::text FROM $table t ORDER BY 1')}',
];

const _denied = 'operator_access_denied';

/// A view that everybody may save.
const _view = {'name': 'Disks', 'description': '/incidents?q=disk'};
const _wakeUps = 'alertConsole.wakeUps (stream)';
const _signOut = 'serverpod_auth_core.status.signOutDevice';

/// The team of the work in the persona test. No team is called `public`.
const _groups = ['red', 'blue', 'public'];

/// One kind of person, with what they may do written out by hand.
///
/// [sees] holds the work they may read. [work] is the answer to a valid action
/// on work of each team, `ok` when it is allowed.
typedef _Persona = ({
  String name,
  PersonRole? role,
  Map<String, String> teams,
  bool tools,
  Set<String> sees,
  Map<String, String> work,
});

extension on _Persona {
  bool get isAnonymous => role == null;
  bool get isAdmin => name == 'chief';
}

const _nowhere = {
  'red': _denied,
  'blue': _denied,
  'public': _denied,
  'missing': _denied,
};

/// Everybody who tries every protected call. The admin comes last.
const _personas = <_Persona>[
  (
    name: 'anonymous',
    role: null,
    teams: {},
    tools: false,
    sees: {},
    work: _nowhere,
  ),
  (
    name: 'viewer',
    role: .viewer,
    teams: {},
    tools: false,
    sees: {'public'},
    work: _nowhere,
  ),
  (
    // Was an admin when this session began.
    name: 'demoted',
    role: .admin,
    teams: {},
    tools: false,
    sees: {'public'},
    work: _nowhere,
  ),
  (
    name: 'operator',
    role: .incidentOperator,
    teams: {},
    tools: true,
    sees: {'public'},
    work: {
      'red': 'not_found',
      'blue': 'not_found',
      'public': 'ok',
      'missing': 'not_found',
    },
  ),
  (
    name: 'outsider',
    role: .viewer,
    teams: {'green': 'operator'},
    tools: false,
    sees: {'public'},
    work: {
      'red': 'not_found',
      'blue': 'not_found',
      'public': _denied,
      'missing': 'not_found',
    },
  ),
  (
    name: 'blue-operator',
    role: .viewer,
    teams: {'blue': 'operator', 'red': 'viewer'},
    tools: false,
    sees: {'red', 'blue', 'public'},
    work: {
      'red': _denied,
      'blue': 'ok',
      'public': _denied,
      'missing': 'not_found',
    },
  ),
  (
    name: 'red-operator',
    role: .incidentOperator,
    teams: {'blue': 'viewer', 'red': 'operator'},
    tools: true,
    sees: {'red', 'blue', 'public'},
    work: {
      'red': 'ok',
      'blue': _denied,
      'public': 'ok',
      'missing': 'not_found',
    },
  ),
  (
    name: 'chief',
    role: .admin,
    teams: {},
    tools: true,
    sees: {'red', 'blue', 'public'},
    work: {'red': 'ok', 'blue': 'ok', 'public': 'ok', 'missing': 'not_found'},
  ),
];

/// The input of each admin call: first one that succeeds in this order, then
/// wrong ones.
const _adminInputs = <String, List<Map<String, Object?>>>{
  'deadLetter.list': [
    {
      'filter': {'kind': 'raw'},
      'limit': 10,
    },
    {
      'filter': {'kind': 'raw'},
      'limit': 10,
      'continuation': 'bad!',
    },
  ],
  'deadLetter.replay': [
    {'kind': 'raw', 'occurrence': 1},
    {'kind': 'raw', 'occurrence': -1},
  ],
  'deadLetter.replayBatch': [
    {
      'filter': {'kind': 'raw'},
      'limit': 10,
    },
    {
      'filter': {'kind': 'raw'},
      'limit': 10,
      'continuation': 'bad!',
    },
  ],
  'deadLetter.status': [{}],
  'people.invite': [
    {'email': 'new@example.test', 'role': 'viewer'},
    {'email': 'bad', 'role': 'viewer'},
  ],
  'people.changeRole': [
    {'email': 'new@example.test', 'role': 'incidentOperator'},
    {'email': 'bad', 'role': 'viewer'},
  ],
  'people.remove': [
    {'email': 'new@example.test'},
    {'email': 'bad'},
  ],
  'teams.create': [
    {'key': 'gold', 'name': 'Gold'},
    {'key': 'bad', 'name': ''},
  ],
  'teams.rename': [
    {'key': 'gold', 'name': 'Golden'},
    {'key': 'bad', 'name': ''},
  ],
  'teams.search': [
    {'prefix': 'gol'},
    {'prefix': 'bad\n'},
  ],
  'teams.setMember': [
    {'key': 'gold', 'email': 'viewer@example.test', 'role': 'viewer'},
    {'key': 'bad', 'email': 'viewer@example.test', 'role': 'bad'},
  ],
  'teams.listMembers': [
    {'key': 'gold', 'after': null},
    {'key': 'bad', 'after': 'bad'},
  ],
};

/// Correct input for a team and a person that exist while callers are refused.
const _existingInputs = <String, Map<String, Object?>>{
  'people.changeRole': {'email': 'viewer@example.test', 'role': 'admin'},
  'people.remove': {'email': 'viewer@example.test'},
  'teams.create': {'key': 'blue', 'name': 'Taken'},
  'teams.rename': {'key': 'blue', 'name': 'Taken'},
  'teams.search': {'prefix': 'blu'},
  'teams.setMember': {
    'key': 'blue',
    'email': 'viewer@example.test',
    'role': 'operator',
  },
  'teams.listMembers': {'key': 'blue', 'after': null},
};

/// What the reply to the admin's correct input says.
const _adminAnswers = {
  'deadLetter.list': '"failures":[]',
  'deadLetter.replay': '"queued":0,"refused":1',
  'deadLetter.replayBatch': '"queued":0,"refused":0',
  'teams.create': '"key":"gold","name":"Gold"',
  'teams.rename': '"key":"gold","name":"Golden"',
  'teams.search': '"key":"gold","name":"Golden"',
  'teams.listMembers': '"email":"viewer@example.test","role":"viewer"',
};

/// How the admin's wrong input is refused.
const _adminRefusals = {
  'deadLetter.list': 'invalid_continuation',
  'deadLetter.replay': 'invalid_occurrence',
  'deadLetter.replayBatch': 'invalid_continuation',
  'people.invite': 'invalidEmail',
  'people.changeRole': 'invalidEmail',
  'people.remove': 'invalidEmail',
  'teams.create': 'invalidName',
  'teams.rename': 'invalidName',
  'teams.search': 'invalidPrefix',
  'teams.setMember': 'invalidRole',
  'teams.listMembers': 'invalidCursor',
};

/// The code or reason of a refusal, or null when there is none.
String? _answer(RawReply reply) => switch (jsonDecode(reply.body)) {
  {'data': {'code': final String code}} => code,
  {'data': {'reason': final String reason}} => reason,
  {'data': {'message': final String message}} => message,
  _ => null,
};

/// Sends calls and remembers who made which.
final class _Caller {
  _Caller(this._child);

  final ChildServer _child;

  /// The calls each kind of person made.
  final calls = <String, Set<String>>{};

  /// Notes that [who] used [call].
  void used((_Persona, TestPerson?) who, String call) =>
      (calls[who.$1.name] ??= {}).add(call);

  /// Sends [call] with [input] as [who].
  Future<RawReply> send(
    (_Persona, TestPerson?) who,
    String call, [
    Map<String, Object?> input = const {},
  ]) {
    used(who, call);
    final cut = call.lastIndexOf('.');
    final path = '${call.substring(0, cut)}/${call.substring(cut + 1)}';
    return _send(_child, (.viewer, path, input), who.$2?.token);
  }

  /// The names of the saved views that [who] reads.
  Future<Set<Object?>> views((_Persona, TestPerson?) who) async {
    while (true) {
      final reply = await send(who, 'incidentConsole.snapshot');
      // Only a slow machine uses up the time limit of so small a read.
      if (_answer(reply) == 'console_read_failed') continue;
      final body = jsonDecode(reply.body) as Map<String, Object?>;
      return {
        for (final view in body['savedViews']! as List<Object?>)
          (view! as Map)['name'],
      };
    }
  }

  /// Opens the live view as [who].
  Stream<FeedWakeUp> wakeUps(SignInProcess p, (_Persona, TestPerson?) who) {
    used(who, _wakeUps);
    return p.client(_child, who.$2?.token).alertConsole.wakeUps();
  }
}

/// Checks that every scoped read of [who] shows the work they may see and
/// answers for the rest as if it did not exist.
Future<void> _expectReads(
  _Caller caller,
  (_Persona, TestPerson?) who,
  Map<String, ({int id, int other, int alert})> incidents,
  Map<String, Map<String, Object?>> events,
) async {
  final (persona, _) = who;
  final sees = persona.sees;
  Future<Map<String, Object?>> read(
    String call, [
    Map<String, Object?> input = const {},
  ]) async {
    while (true) {
      final reply = await caller.send(who, call, input);
      // Only a slow machine uses up the time limit of so small a read.
      if (_answer(reply) == 'console_read_failed') continue;
      expect(reply.status, 200, reason: '$call: ${reply.body}');
      final body = jsonDecode(reply.body) as Map<String, Object?>;
      if (body['heldBack'] != true) return body;
    }
  }

  final ids = {for (final group in sees) '${incidents[group]!.id}'};
  Set<Object?> column(Object? rows, String name) => {
    for (final row in rows! as List<Object?>) (row! as Map)[name],
  };
  final summaries = {
    for (final group in sees) ...[group, '$group-one', '$group-two'],
  };
  final alerts = await read('alertConsole.snapshot');
  expect(column(alerts['alerts'], 'summary'), summaries);
  expect(alerts['omittedCount'], 0);
  const start = {'cursor': 'v1.0.0', 'limit': 100};
  for (final query in const [
    <String, Object?>{},
    {'query': _query},
  ]) {
    final list = await read('incidentConsole.snapshot', query);
    expect(column(list['rows'], 'id'), ids);
    expect((list['openTotal'], list['hiddenOpen']), (ids.length, ids.length));
    expect((list['matchedOpen'], list['matchedEnded']), (ids.length, 0));
    final feed = await read('incidentConsole.feed', {...start, ...query});
    expect(column(feed['entries'], 'incidentId'), ids);
    expect(column((feed['window']! as Map)['rows'], 'id'), ids);
  }

  for (final group in _groups) {
    final list = await read('incidentConsole.snapshot', {
      'query': {..._query, 'q': '$group-ONE'},
    });
    final found = [if (sees.contains(group)) '${incidents[group]!.id}'];
    expect(column(list['rows'], 'id'), found);
    expect(list['summaryMatches'], {for (final id in found) id: true});
    expect(list['matchedOpen'], found.length);
  }

  final teams = persona.isAdmin ? {'red', 'blue', 'green'} : persona.teams.keys;
  for (final (kind, names) in [
    ('team', teams),
    ('owner', const <String>{}),
    ('rule', const {'r'}),
    ('source', const {'test'}),
  ]) {
    final found = await read('incidentConsole.choices', {
      'kind': kind,
      'prefix': '',
    });
    expect(column(found['items'], 'id'), names, reason: kind);
    expect(
      (found['more'], found['accessStamp']),
      (false, alerts['accessStamp']),
    );
  }

  final live = await read('alertConsole.feed', start);
  expect(column(live['alerts'], 'summary'), sees);

  Future<List<RawReply>> parent(int id, int alert) async => [
    await caller.send(who, 'incidentConsole.members', {'incidentId': '$id'}),
    await caller.send(who, 'incidentConsole.refresh', {
      'incidentId': '$id',
      'alertIds': ['$alert'],
      'includeRelated': true,
    }),
  ];
  Future<RawReply> simulate(Map<String, Object?> event) =>
      caller.send(who, 'ruleSimulator.simulate', event);
  Object? text((int, String?, String) reply) => reply;
  (int, String?, String) flat(RawReply reply) =>
      (reply.status, _answer(reply), reply.body);

  final absent = (await parent(99999, 99999)).map(flat).toList();
  expect(absent.map((reply) => reply.$2), ['not_found', 'not_found']);
  final noEvent = flat(
    await simulate({...events['public']!, 'eventId': _unknown}),
  );
  expect(
    noEvent.$3,
    contains(persona.tools ? 'event_not_found' : 'Console access denied'),
  );
  for (final group in _groups) {
    final (:id, other: _, :alert) = incidents[group]!;
    final replies = (await parent(id, alert)).map(flat).toList();
    final simulation = flat(await simulate(events[group]!));
    if (sees.contains(group)) {
      expect(replies.map((reply) => reply.$1), [200, 200], reason: group);
    } else {
      expect(replies.map(text), absent.map(text), reason: group);
    }
    if (persona.tools && sees.contains(group)) {
      expect(simulation.$3, contains('"storedSnapshotId"'), reason: group);
      expect(simulation.$3, isNot(contains('event_not_found')));
    } else {
      expect(simulation, noEvent, reason: group);
    }
  }

  for (final (call, input) in [
    ('icinga2Stream.status', {'sourceId': outputSource}),
    (
      'mappingPreview.preview',
      {'sourceId': outputSource, 'sample': '{}', 'draftMapping': 'bad'},
    ),
    ('ruleSimulator.simulate', {'eventJson': '{}', 'draftMatcher': 'bad'}),
  ]) {
    final reply = await caller.send(who, call, input);
    expect(
      (reply.status, _answer(reply)),
      persona.tools ? (200, null) : (400, 'Console access denied'),
      reason: '${persona.name} $call',
    );
  }
}

/// Runs [body] while two calls of [read] hold both places of the incident
/// reads. A round counts only when both still waited for the table afterwards.
Future<void> _whileFull(
  SignInProcess p,
  Future<RawReply> Function() read,
  Future<void> Function() body,
) async {
  final pg = await p.operator.connect();
  final locker = await p.operator.connect();
  Future<int> waiting() async =>
      (await pg.execute(
            'SELECT count(*) FROM pg_locks '
            "WHERE relation='incidents'::regclass AND NOT granted",
          )).single[0]!
          as int;
  for (var held = false; !held;) {
    final locked = Completer<void>();
    final release = Completer<void>();
    final lock = locker.runTx((tx) async {
      await tx.execute('LOCK TABLE incidents IN ACCESS EXCLUSIVE MODE');
      locked.complete();
      await release.future;
    });
    await locked.future;
    var settled = 0;
    final reads = [
      for (var n = 0; n < 2; n++) read().whenComplete(() => settled++),
    ];
    try {
      while (settled == 0 && await waiting() < 2) {}
      await body();
      held = await waiting() == 2;
    } finally {
      release.complete();
      await lock;
      await Future.wait(reads);
    }
  }
}

void main() {
  test(
    'AC1 Admitted calls',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      final incident = await operatorIncident(pg);
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      final operator = await p.join(child, 'operator');
      final admin = await p.join(child, 'admin2', PersonRole.admin);
      for (final call in _protected(incident)) {
        for (final (role, person) in [
          (PersonRole.viewer, viewer),
          (PersonRole.incidentOperator, operator),
          (PersonRole.admin, admin),
        ]) {
          if (_rank(role) >= _rank(call.$1)) {
            await _expectAdmitted(child, call, person);
          }
        }
      }
      // In an incident of a team, the role in that team is the one that counts.
      final member = await p.join(child, 'member', PersonRole.viewer);
      final blue = await operatorIncident(pg, group: 'blue');
      await pg.execute(teamIncident(blue, 'blue'));
      await pg.execute(teamGrant(member.id, 'blue', 'operator'));
      for (final call in _protected(blue).where(_isIncidentWork)) {
        await _expectAdmitted(child, call, member);
      }
      for (final person in [viewer, operator, admin]) {
        final client = p.client(child, person.token);
        final wake = client.alertConsole.wakeUps().first;
        await postOutputAlert(child);
        await wake;
        await client.modules.serverpod_auth_core.status.signOutDevice();
      }

      // Nobody has to be signed in for these four. Their own rules answer.
      final anyone = p.client(child);
      await anyone.codeSignIn.requestCode('stranger@example.test');
      final refused = throwsA(isA<SignInRefusedException>());
      await expectLater(
        anyone.codeSignIn.signIn('stranger@example.test', '123456'),
        refused,
      );
      await expectLater(
        anyone.firstAdmin.requestCode('wrong', 'stranger@example.test'),
        refused,
      );
      await expectLater(
        anyone.firstAdmin.claim('wrong', 'stranger@example.test', '123456'),
        refused,
      );
    }),
  );

  test(
    'AC13 Team rights stop at the incident',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      final member = await p.join(child, 'member', PersonRole.viewer);
      final operator = await p.join(child, 'operator');
      await pg.execute(teamGrant(member.id, 'blue', 'operator'));
      await pg.execute(teamGrant(operator.id, 'blue', 'viewer'));

      final work = _Work(pg);
      final [blue, unassigned] = [
        await work.calls('blue'),
        await work.calls(null),
      ];
      final before = await _effects(pg);
      for (final call in _protected(0)) {
        if (call.$1 == PersonRole.viewer || _isIncidentWork(call)) continue;
        await _expectRoleRefused(child, call, member);
        await (call.$1 == PersonRole.admin
            ? _expectRoleRefused
            : _expectAdmitted)(child, call, operator);
      }
      for (final (calls, person) in [(unassigned, member), (blue, operator)]) {
        for (final call in calls) {
          await _expectRoleRefused(child, call, person);
        }
      }
      expect(await _effects(pg), before);
      for (final (calls, person) in [(blue, member), (unassigned, operator)]) {
        for (final call in calls) {
          final reply = await _send(child, call, person.token);
          expect(reply.status, 200, reason: '${call.$2}: ${reply.body}');
        }
      }
    }),
  );

  test(
    'AC16 All calls and streams',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      final people = await p.admin(child);
      final caller = _Caller(child);
      final everyone = <(_Persona, TestPerson?)>[
        for (final persona in _personas)
          (
            persona,
            persona.role == null
                ? null
                : await p.join(child, persona.name, persona.role!),
          ),
      ];
      await people.changeRole('demoted@example.test', PersonRole.viewer);
      final admin = everyone.last;
      expect(admin.$1.name, 'chief');

      // Only the calls under test make the teams.
      for (final key in ['red', 'blue', 'green']) {
        final reply = await caller.send(admin, 'teams.create', {
          'key': key,
          'name': key,
        });
        expect(reply.status, 200, reason: reply.body);
      }
      for (final (persona, _) in everyone) {
        for (final MapEntry(key: team, value: role) in persona.teams.entries) {
          final reply = await caller.send(admin, 'teams.setMember', {
            'key': team,
            'email': '${persona.name}@example.test',
            'role': role,
          });
          expect(reply.status, 200, reason: reply.body);
        }
      }

      final incidents = <String, ({int id, int other, int alert})>{};
      for (final group in _groups) {
        final [id, other] = [
          for (final name in [group, '$group-other'])
            await operatorIncident(pg, group: name),
        ];
        final alert = await operatorMember(pg, id, '$group-one');
        await operatorMember(pg, id, '$group-two');
        if (group != 'public') {
          await pg.execute(teamIncident(id, group));
          await pg.execute(teamIncident(other, group));
        }
        incidents[group] = (id: id, other: other, alert: alert);
      }

      // Every refusal first, while nothing else changes the tables.
      final before = await _effects(pg);
      for (final who in everyone) {
        final (persona, person) = who;
        if (person == null) {
          for (final call in callsWhere((rule) => rule != .open)) {
            if (call == _wakeUps) {
              await expectLater(
                caller.wakeUps(p, who).first,
                throwsA(isA<Exception>()),
              );
              continue;
            }
            for (final input in [
              ..._adminInputs[call] ?? const <Map<String, Object?>>[{}],
              ?_existingInputs[call],
            ]) {
              final reply = await caller.send(who, call, input);
              expect(reply.status, 401, reason: '$call: ${reply.body}');
            }
          }
        } else {
          final me = await caller.send(who, 'me.get');
          expect(jsonDecode(me.body), {
            '__className__': 'CurrentPerson',
            'id': '${person.id}',
            'email': '${persona.name}@example.test',
            'role': persona.name == 'demoted' ? 'viewer' : persona.role!.name,
          });
          if (!persona.isAdmin) {
            for (final call in callsWhere((rule) => rule == .admin)) {
              for (final input in [
                ..._adminInputs[call]!,
                ?_existingInputs[call],
              ]) {
                final reply = await caller.send(who, call, input);
                expect(reply.status, 400, reason: call);
                expect(
                  _answer(reply),
                  call.startsWith('deadLetter') ? _denied : 'notAdmin',
                );
                expect(reply.body, isNot(contains('bad')));
              }
            }
          }
          for (final group in [..._groups, 'missing']) {
            final (:id, :other, :alert) =
                incidents[group] ?? (id: 99998, other: 99999, alert: 99999);
            final wanted = persona.work[group]!;
            if (wanted == 'ok') continue;
            for (final (method, args) in operatorCalls(id, other, alert)) {
              final reply = await caller.send(
                who,
                'incidentOperator.$method',
                args,
              );
              expect(
                (reply.status, _answer(reply)),
                (400, wanted),
                reason: '${persona.name} $group $method',
              );
            }
          }
        }
        if (persona.isAnonymous || persona.name == 'viewer') {
          final codes = p.mail.codesFor('stranger@example.test').length;
          for (final (call, input) in [
            ('codeSignIn.requestCode', {'email': 'stranger@example.test'}),
            (
              'codeSignIn.signIn',
              {'email': 'stranger@example.test', 'code': '123456'},
            ),
            (
              'firstAdmin.requestCode',
              {'token': 'wrong', 'email': 'stranger@example.test'},
            ),
            (
              'firstAdmin.claim',
              {
                'token': 'wrong',
                'email': 'stranger@example.test',
                'code': '123456',
              },
            ),
          ]) {
            final reply = await caller.send(who, call, input);
            expect(reply.body, isNot(contains('"token"')), reason: call);
            if (call == 'codeSignIn.requestCode') {
              expect(reply.status, 200, reason: reply.body);
            } else {
              expect(reply.status, 400, reason: reply.body);
              expect(reply.body, contains('SignInRefusedException'));
            }
          }
          expect(p.mail.codesFor('stranger@example.test'), hasLength(codes));
        }
      }
      expect(await _effects(pg), before);

      // Stored alerts and events. The third label names no team.
      for (final (:id, other: _, alert: _) in incidents.values) {
        await pg.execute(
          'UPDATE incidents SET crossed_version=1,crossed_seconds=0,'
          'crossed_nanos=0 WHERE id=$id',
        );
        await pg.execute(
          'INSERT INTO activity(occurred_at,entity_kind,entity_id,'
          'entity_version,change_kind,actor_kind) '
          "VALUES (now(),'incident',$id,1,'opened','pipeline')",
        );
      }
      await postOutputAlert(
        child,
        alerts: [
          for (final group in _groups) {'alertname': group, 'team': group},
        ],
      );
      final events = <String, Map<String, Object?>>{};
      while (events.length < _groups.length) {
        for (final [group, id, observed] in await pg.execute(
          'SELECT a.summary,e.event_id::text,e.observed_at FROM events e '
          'JOIN alerts a ON a.fingerprint=correlia_event_subject(e.payload)',
        )) {
          events[group! as String] = {
            'eventId': id,
            'observedAt': (observed! as DateTime).toUtc().toIso8601String(),
          };
        }
      }
      for (final who in everyone.skip(1)) {
        await _expectReads(caller, who, incidents, events);
      }

      // Then everything that is allowed, on work of its own.
      final work = _Work(pg);
      for (final who in everyone.skip(1)) {
        await caller.send(who, 'incidentConsole.saveView', _view);
        expect(await caller.views(who), {'Disks'}, reason: who.$1.name);
        await caller.send(who, 'incidentConsole.removeView', {'id': 'bad-id'});
        for (final group in _groups) {
          if (who.$1.work[group] != 'ok') continue;
          for (final (_, path, input) in await work.calls(
            group == 'public' ? null : group,
          )) {
            final call = path.replaceAll('/', '.');
            final reply = await caller.send(who, call, input);
            expect(reply.status, 200, reason: '$call: ${reply.body}');
          }
        }
        final list = await _LiveList.open(
          p.client(child, who.$2!.token),
          child,
        );
        caller.used(who, _wakeUps);
        await list.close();
      }
      for (final call in _adminInputs.keys) {
        final [allowed, ...wrong] = _adminInputs[call]!;
        final reply = await caller.send(admin, call, allowed);
        final reason = '$call: ${reply.body}';
        expect(reply.status, 200, reason: reason);
        expect(reply.body, contains(_adminAnswers[call] ?? ''));
        for (final input in wrong) {
          final reply = await caller.send(admin, call, input);
          expect(
            (reply.status, _answer(reply)),
            (400, _adminRefusals[call]),
            reason: call,
          );
        }
      }
      expect(
        await pg.execute(
          'SELECT p.email,p.role,p.active,m.team_id,m.role FROM person p '
          'LEFT JOIN team_member m ON m.person_id=p.id '
          "WHERE p.email IN ('new@example.test','viewer@example.test') "
          'ORDER BY p.email',
        ),
        [
          ['new@example.test', 'incidentOperator', false, null, null],
          ['viewer@example.test', 'viewer', true, 'gold', 'viewer'],
        ],
      );

      // Each person ends only their own session. The next one still works.
      for (final (index, who) in everyone.indexed.skip(1)) {
        expect(
          (await caller.send(who, _signOut)).status,
          200,
          reason: who.$1.name,
        );
        expect((await caller.send(who, 'me.get')).status, 401);
        if (index + 1 < everyone.length) {
          expect(
            (await caller.send(everyone[index + 1], 'me.get')).status,
            200,
          );
        }
      }

      final open = callsWhere((rule) => rule == .open);
      final protected = callsWhere((rule) => rule != .open);
      expect(protected, hasLength(35));
      expect(
        {
          for (final (_, path, _) in _protected(0)) path.replaceAll('/', '.'),
          _wakeUps,
          _signOut,
        },
        protected,
      );
      expect(caller.calls, {
        for (final persona in _personas)
          persona.name: {
            ...protected,
            if (persona.isAnonymous || persona.name == 'viewer') ...open,
          },
      });
    }),
  );

  test(
    'IQ8 Mixed versions and invalid input',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      for (final (group, state) in [('one', 'open'), ('two', 'resolved')]) {
        final id = await operatorIncident(pg, group: group, state: state);
        await pg.execute(
          'UPDATE incidents SET crossed_version=1,crossed_seconds=0,'
          'crossed_nanos=0 WHERE id=$id',
        );
      }
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      const defaults = {'status': 'all', 'severity': 'any', 'sort': 'severity'};
      for (final (path, input) in [
        ('incidentConsole/snapshot', const <String, Object?>{}),
        ('incidentConsole/feed', {'cursor': 'v1.0.0', 'limit': 10}),
      ]) {
        Future<RawReply> send(Map<String, Object?> more) =>
            _send(child, (.viewer, path, {...input, ...more}), viewer.token);
        Future<Map<String, Object?>> window(Map<String, Object?> more) async {
          final reply = await send(more);
          expect(reply.status, 200, reason: reply.body);
          final body = jsonDecode(reply.body) as Map<String, Object?>;
          return (body['window'] ?? body) as Map<String, Object?>;
        }

        // An older caller sends no query.
        final old = await window(const {});
        expect(
          [
            for (final name in [
              'openTotal',
              'endedTotal',
              'matchedOpen',
              'matchedEnded',
            ])
              old[name],
          ],
          [1, 1, 1, 1],
        );
        expect(old['rows'], hasLength(2));
        for (final query in [null, defaults]) {
          expect(
            await window({'query': query})
              ..remove('cursor'),
            {...old}..remove('cursor'),
          );
        }
        for (final wrong in <Object>[
          {...defaults, 'status': 'bad'},
          {...defaults, 'status': 'Open'},
          {...defaults, 'status': 1},
          {...defaults, 'severity': 'info'},
          {...defaults, 'severity': 'critical,error'},
          {...defaults, 'sort': null},
          {'status': 'open'},
          const <String, Object?>{},
          const ['open'],
          'open',
          7,
        ]) {
          final reply = await send({'query': wrong});
          expect(reply.status, anyOf(400, 500), reason: '$wrong');
          for (final name in ['rows', 'Total', 'cursor', 'matched']) {
            expect(reply.body, isNot(contains(name)), reason: '$wrong');
          }
          // The format of the call is wrong for a stranger as well.
          final stranger = await _send(child, (
            .viewer,
            path,
            {...input, 'query': wrong},
          ), null);
          expect(stranger.status, anyOf(400, 401), reason: '$wrong');
          expect(stranger.body, isNot(contains('rows')));
        }
      }
    }),
  );

  test(
    'SG10 Mixed clients and servers',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      final ids = <String>[];
      for (final (group, state) in [('one', 'open'), ('two', 'resolved')]) {
        final id = await operatorIncident(pg, group: group, state: state);
        await pg.execute(
          'UPDATE incidents SET crossed_version=1,crossed_seconds=0,'
          'crossed_nanos=0 WHERE id=$id',
        );
        await operatorMember(pg, id, 'Disk $group');
        ids.add('$id');
      }
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      final console = p.client(child, viewer.token).incidentConsole;
      const old = {'status': 'all', 'severity': 'any', 'sort': 'severity'};
      const past = '1970-01-01T00:00:00Z';
      for (final (path, input) in [
        ('incidentConsole/snapshot', const <String, Object?>{}),
        ('incidentConsole/feed', {'cursor': 'v1.0.0', 'limit': 10}),
      ]) {
        Future<Map<String, Object?>> window(Map<String, Object?> more) async {
          final reply = await _send(child, (
            .viewer,
            path,
            {
              ...input,
              'query': {...old, ...more},
            },
          ), viewer.token);
          expect(reply.status, 200, reason: reply.body);
          final body = jsonDecode(reply.body) as Map<String, Object?>;
          return ((body['window'] ?? body) as Map<String, Object?>)
            ..remove('cursor');
        }

        // An older caller does not send the new keys.
        final before = await window(const {});
        expect(before['rows'], hasLength(2));
        expect((before['matchedOpen'], before['matchedEnded']), (1, 1));
        expect(before['summaryMatches'], isEmpty);
        expect(
          await window(const {'q': null, 'from': null, 'until': null}),
          before,
        );
        for (final (more, rows, reasons) in [
          (const {'q': 'disk'}, 2, {for (final id in ids) id: true}),
          (const {'q': 'absent'}, 0, isEmpty),
          (const {'from': past}, 2, isEmpty),
          (const {'until': past}, 0, isEmpty),
          (const {'q': 'one', 'from': past}, 1, {ids.first: true}),
          (const {'status': 'ended', 'q': 'one'}, 0, isEmpty),
        ]) {
          final found = await window(more);
          expect(found['rows'], hasLength(rows), reason: '$more');
          expect(found['summaryMatches'], reasons, reason: '$more');
        }
      }
      final query = ConsoleIncidentQuery(
        status: .all,
        severity: .any,
        sort: .severity,
        q: 'one',
      );
      final list = await console.snapshot(query: query);
      final page = await console.feed('v1.0.0', 10, query: query);
      for (final window in [list, page.window]) {
        expect(window.summaryMatches, {ids.first: true});
      }
      // An older server leaves the map out.
      expect(
        ConsoleIncidentSnapshot.fromJson(
          list.toJson()..remove('summaryMatches'),
        ).summaryMatches,
        isNull,
      );
    }),
  );

  test(
    'SG9 ID-5 before list work',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      final gone = await p.join(child, 'gone', PersonRole.viewer);
      await (await p.admin(child)).remove('gone@example.test');
      const good = '2026-12-30T13:10:00Z';
      final calls = <(Map<String, Object?>, String)>[
        ({'q': ' ', 'from': 'leak', 'until': 'leak'}, 'invalid_q'),
        ({'q': 'leak' * 33}, 'invalid_q'),
        (
          {'q': 'a', 'from': '2026-12-30T13:10:00', 'until': ''},
          'invalid_from',
        ),
        ({'from': good, 'until': '2026-02-29T13:10:00Z'}, 'invalid_until'),
        ({'from': good, 'until': good}, 'until_not_after_from'),
        (
          {'from': '2026-12-30T13:10:00-01:00', 'until': good},
          'until_not_after_from',
        ),
      ];
      const paths = [
        ('incidentConsole/snapshot', <String, Object?>{}),
        ('incidentConsole/feed', {'cursor': 'bad-cursor', 'limit': 10}),
      ];
      Future<RawReply> send(
        (String, Map<String, Object?>) path,
        Map<String, Object?> more, {
        String? token,
        String? origin,
      }) => rawCall(
        child,
        path.$1,
        {
          ...path.$2,
          'query': {..._query, ...more},
        },
        headers: {
          if (token != null) 'authorization': 'Bearer $token',
          'origin': ?origin,
        },
      );
      Future<void> refuseAll() async {
        for (final path in paths) {
          final replies = await Future.wait([
            for (final (more, _) in calls)
              send(path, more, token: viewer.token),
          ]);
          for (final (index, reply) in replies.indexed) {
            expect((reply.status, _answer(reply)), (400, calls[index].$2));
            expect(jsonDecode(reply.body), {
              'className': 'IncidentConsoleException',
              'data': {
                '__className__': 'IncidentConsoleException',
                'code': calls[index].$2,
              },
            });
          }
        }
      }

      await refuseAll();
      for (final path in paths) {
        for (final (more, code) in calls) {
          for (final reply in [
            await send(path, more),
            await send(path, more, token: gone.token),
            await send(
              path,
              more,
              token: viewer.token,
              origin: 'http://other.test',
            ),
          ]) {
            expect(reply.status, isNot(200));
            expect(reply.body, isNot(contains(code)));
            expect(reply.body, isNot(contains('leak')));
          }
        }
        for (final wrong in [
          {'q': 1},
          {
            'from': ['leak'],
          },
          {'until': true},
        ]) {
          final reply = await send(path, wrong, token: viewer.token);
          expect(reply.status, anyOf(400, 500), reason: '$wrong');
          for (final name in ['rows', 'Total', 'cursor', 'leak']) {
            expect(reply.body, isNot(contains(name)), reason: '$wrong');
          }
        }
        for (final more in [
          {'from': '2026-12-30T13:10:00.123456789+23:59'},
          {'until': '9999-12-31T23:59:59.9Z', 'from': '0001-01-01T00:00:00Z'},
        ]) {
          final reply = await send(path, more, token: viewer.token);
          expect(
            _answer(reply),
            path == paths.last ? contains('cursor') : null,
          );
        }
      }

      await _whileFull(
        p,
        () => send(paths.first, const {'q': 'a'}, token: viewer.token),
        refuseAll,
      );
    }),
  );

  test(
    'NF2 Validate decoded requests',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      const person = 'abcdef00-0000-4000-8000-00000000000a';
      const bad = {
        'q': 'le\nak',
        'from': 'leak',
        'team': 'leak',
        'owner': 'leak',
        'rule': 'leak leak',
        'source': 'leak',
      };
      const good = {
        'q': 'a',
        'from': '2026-12-30T13:10:00Z',
        'until': '2026-12-30T13:10:00Z',
      };
      final refused = <(Map<String, Object?>, String)>[
        (bad, 'invalid_q'),
        ({...bad, 'q': 'a'}, 'invalid_from'),
        ({...bad, ...good}, 'until_not_after_from'),
        for (final field in ['team', 'owner', 'rule', 'source'])
          (
            {...bad, 'q': null, 'from': null}..removeWhere(
              (name, _) => switch (field) {
                'owner' => name == 'team',
                'rule' => name == 'team' || name == 'owner',
                'source' => name != 'source',
                _ => false,
              },
            ),
            'invalid_$field',
          ),
        for (final team in [
          '',
          'key:',
          'key: ',
          'Mine',
          'storage',
          ' key:a',
          'key:a\u0085',
          'key:a\ud800',
          'key:${'x' * 129}',
        ])
          ({'team': team}, 'invalid_team'),
        for (final id in [
          '',
          person.toUpperCase(),
          person.replaceAll('-', ''),
          '{$person}',
          '$person\n',
          ' $person',
        ]) ...[
          ({'owner': id}, 'invalid_owner'),
          ({'source': id}, 'invalid_source'),
        ],
        ({'owner': 'person:$person'}, 'invalid_owner'),
        ({'source': 'free'}, 'invalid_source'),
        for (final rule in ['', '-a', 'a b', 'é', 'a\n', 'x' * 65])
          ({'rule': rule}, 'invalid_rule'),
      ];
      const paths = [
        ('incidentConsole/snapshot', <String, Object?>{}),
        ('incidentConsole/feed', {'cursor': 'v1.0.0', 'limit': 10}),
      ];
      Future<RawReply> send(
        (String, Map<String, Object?>) path,
        Map<String, Object?> more,
      ) => _send(child, (
        .viewer,
        path.$1,
        {
          ...path.$2,
          'query': {..._query, ...more},
        },
      ), viewer.token);
      Future<void> refuse(List<(Map<String, Object?>, String)> refused) async {
        for (final path in paths) {
          final replies = await Future.wait([
            for (final (more, _) in refused) send(path, more),
          ]);
          for (final (index, reply) in replies.indexed) {
            final (more, code) = refused[index];
            expect(reply.status, 400, reason: '$more');
            expect(jsonDecode(reply.body), {
              'className': 'IncidentConsoleException',
              'data': {
                '__className__': 'IncidentConsoleException',
                'code': code,
              },
            }, reason: '$more');
          }
        }
      }

      await refuse(refused);
      // The two reads give up after two seconds, so only the first of each.
      await _whileFull(
        p,
        () => send(paths.first, const {}),
        () => refuse(refused.sublist(0, 7)),
      );
      for (final path in paths) {
        for (final more in [
          {'team': 'mine', 'owner': 'me'},
          {'team': 'none', 'owner': 'free'},
          for (final key in ['mine', ' a:+ ', '\u{1d4d0}' * 128])
            {'team': 'key:$key', 'owner': person},
          {'rule': 'A${'._-z' * 15}123', 'source': person},
        ]) {
          var reply = await send(path, more);
          // Only a slow machine uses up the time limit of so small a read.
          while (_answer(reply) == 'console_read_failed') {
            reply = await send(path, more);
          }
          expect(reply.status, 200, reason: '$more ${reply.body}');
          expect(reply.body, contains('"selectedNames":[]'));
        }
        for (final field in ['team', 'owner', 'rule', 'source']) {
          for (final wrong in <Object>[
            1,
            true,
            ['leak'],
            {'leak': 1},
          ]) {
            final reply = await send(path, {field: wrong});
            expect(reply.status, anyOf(400, 500), reason: '$field $wrong');
            expect(reply.body, isNot(contains('rows')));
          }
        }
      }
    }),
  );

  test(
    'NF7 Bound the request',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      Future<RawReply> send(Object? kind, Object? prefix) => _send(child, (
        .viewer,
        'incidentConsole/choices',
        {'kind': kind, 'prefix': prefix},
      ), viewer.token);
      await _whileFull(
        p,
        () => _send(child, (
          .viewer,
          'incidentConsole/snapshot',
          const {},
        ), viewer.token),
        () async {
          for (final kind in ['team', 'owner', 'rule', 'source']) {
            for (final prefix in [
              'leak\n',
              'leak\u0000',
              'leak\u007f',
              'leak\u0085',
              'leak\ud800',
              'x' * 255,
              '\u{1d4d0}' * 255,
            ]) {
              final reply = await send(kind, prefix);
              expect(reply.status, 400);
              expect(jsonDecode(reply.body), {
                'className': 'IncidentConsoleException',
                'data': {
                  '__className__': 'IncidentConsoleException',
                  'code': 'invalid_choices',
                },
              });
            }
          }
        },
      );
      for (final prefix in ['', ' ', 'x' * 254, '\u{1d4d0}' * 254]) {
        var reply = await send('team', prefix);
        // Only a slow machine uses up the time limit of so small a read.
        while (_answer(reply) == 'console_read_failed') {
          reply = await send('team', prefix);
        }
        expect(reply.status, 200, reason: reply.body);
      }
      for (final (kind, prefix) in [
        ('host', 'leak'),
        ('Team', 'leak'),
        ('', 'leak'),
        (1, 'leak'),
        (null, 'leak'),
        ('team', 1),
        ('team', null),
        ('team', ['leak']),
      ]) {
        final reply = await send(kind, prefix);
        expect(reply.status, anyOf(400, 500), reason: '$kind $prefix');
        for (final name in ['items', 'accessStamp', 'leak']) {
          expect(reply.body, isNot(contains(name)), reason: '$kind $prefix');
        }
      }
    }),
  );

  test(
    'NF14 Old calls and new admission',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      final id = await operatorIncident(pg);
      await pg.execute(
        'UPDATE incidents SET crossed_version=1,crossed_seconds=0,'
        'crossed_nanos=0 WHERE id=$id',
      );
      await pg.execute(teamIncident(id, 'blue'));
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      final gone = await p.join(child, 'gone', PersonRole.viewer);
      await pg.execute(teamGrant(viewer.id, 'blue', 'viewer'));
      await (await p.admin(child)).remove('gone@example.test');

      const old = {'status': 'all', 'severity': 'any', 'sort': 'severity'};
      for (final (path, input) in [
        ('incidentConsole/snapshot', const <String, Object?>{}),
        ('incidentConsole/feed', {'cursor': 'v1.0.0', 'limit': 10}),
      ]) {
        for (final query in [null, old]) {
          final reply = await _send(child, (
            .viewer,
            path,
            {...input, 'query': query},
          ), viewer.token);
          expect(reply.status, 200, reason: reply.body);
          expect(reply.body, contains('"ruleId":"r"'));
          expect(reply.body, isNot(contains('selectedNames')));
        }
      }

      const call = (
        PersonRole.viewer,
        'incidentConsole/choices',
        {'kind': 'team', 'prefix': ''},
      );
      final found = await p
          .client(child, viewer.token)
          .incidentConsole
          .choices(.team, '');
      expect(
        [for (final name in found.items) (name.kind, name.id, name.label)],
        [(ConsoleChoiceKind.team, 'blue', 'blue')],
      );
      expect(found.more, isFalse);
      expect(
        jsonDecode((await _send(child, call, viewer.token)).body),
        jsonDecode(jsonEncode(found.toJsonForProtocol())),
      );
      for (final token in [null, 'nonsense', gone.token]) {
        final reply = await _send(child, call, token);
        expect(reply.status, 401, reason: reply.body);
        expect(reply.body, isNot(contains('blue')));
      }
      // Neither another spelling nor the admin's own search opens with it.
      for (final path in ['incidentConsole/Choices', 'teams/search']) {
        final reply = await _send(child, (
          .viewer,
          path,
          {'kind': 'team', 'prefix': 'blue'},
        ), viewer.token);
        expect(reply.status, isNot(200));
        expect(reply.body, isNot(contains('blue')));
      }
    }),
  );

  test(
    'SG9-G Wire choices',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      for (final (group, state) in [
        ('one', 'open'),
        ('two', 'open'),
        ('three', 'resolved'),
      ]) {
        final id = await operatorIncident(pg, group: group, state: state);
        await pg.execute(
          'UPDATE incidents SET crossed_version=1,crossed_seconds=0,'
          'crossed_nanos=0 WHERE id=$id',
        );
        if (group == 'one') await pg.execute(teamIncident(id, 'blue'));
      }
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      await pg.execute(teamGrant(viewer.id, 'blue', 'viewer'));
      const old = {'status': 'all', 'severity': 'any', 'sort': 'severity'};
      for (final (path, input) in [
        ('incidentConsole/snapshot', const <String, Object?>{}),
        ('incidentConsole/feed', {'cursor': 'v1.0.0', 'limit': 10}),
      ]) {
        Future<RawReply> send(Object? query, {String? token}) => _send(child, (
          .viewer,
          path,
          {...input, 'query': query},
        ), token);

        /// The window without its cursor, and its counts and teams apart.
        Future<(Map<String, Object?>, Object?, Set<Object?>)> window(
          Map<String, Object?> more,
        ) async {
          final reply = await send({...old, ...more}, token: viewer.token);
          expect(reply.status, 200, reason: reply.body);
          final body = jsonDecode(reply.body) as Map<String, Object?>;
          final window = (body['window'] ?? body) as Map<String, Object?>
            ..remove('cursor');
          final counts = window.remove('groupCounts');
          final teams = {
            for (final row in window['rows']! as List<Object?>)
              if (row case final Map<String, Object?> row)
                (row.remove('teamKey'), row.remove('teamName')),
          };
          return (window, counts, teams);
        }

        final (plain, none, unnamed) = await window(const {});
        expect(plain['rows'], hasLength(3));
        expect(none, isNull);
        expect(unnamed, {(null, null)});
        for (final group in [null, 'team', 'rule', 'owner']) {
          final (found, counts, teams) = await window({'group': group});
          expect(found, plain, reason: group);
          expect(counts, switch (group) {
            null => isNull,
            'team' => {'1': 1, '2': 1},
            _ => {'1': 2, '2': 2},
          }, reason: group);
          expect(teams, {
            if (group == 'team') ('blue', 'blue'),
            (null, null),
          });
        }
        for (final wrong in <Object>[
          'none',
          'other',
          'Team',
          '',
          1,
          true,
          ['team'],
          {'team': 'leak'},
        ]) {
          for (final token in [viewer.token, null]) {
            final reply = await send({...old, 'group': wrong}, token: token);
            expect(
              reply.status,
              token == null ? anyOf(400, 401) : anyOf(400, 500),
              reason: '$wrong',
            );
            for (final name in ['rows', 'Total', 'cursor', 'Counts', 'blue']) {
              expect(reply.body, isNot(contains(name)), reason: '$wrong');
            }
          }
        }
      }
    }),
  );

  test(
    'SG8-G Invisible competitors',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      final admin = await p.join(child, 'admin2', PersonRole.admin);
      final gone = await p.join(child, 'gone', PersonRole.viewer);
      await (await p.admin(child)).remove('gone@example.test');
      for (final group in ['open', 'hidden']) {
        final id = await operatorIncident(pg, group: group);
        await pg.execute(
          'UPDATE incidents SET crossed_version=1,crossed_seconds=0,'
          "crossed_nanos=0,owner_ref='$group-owner' WHERE id=$id",
        );
        if (group == 'hidden') await pg.execute(teamIncident(id, 'red'));
      }
      await pg.execute("UPDATE team SET name='Secret'");

      /// What both calls answer to [token], for every grouping.
      Future<List<RawReply>> replies(String? token) async => [
        for (final group in ['team', 'rule', 'owner'])
          for (final (path, input) in [
            ('incidentConsole/snapshot', const <String, Object?>{}),
            ('incidentConsole/feed', {'cursor': 'v1.0.0', 'limit': 10}),
          ])
            await _send(child, (
              .viewer,
              path,
              {
                ...input,
                'query': {..._query, 'group': group},
              },
            ), token),
      ];
      Future<void> hidden() async {
        for (final reply in await replies(viewer.token)) {
          expect(reply.status, 200, reason: reply.body);
          expect(reply.body, contains('"groupCounts":{"1":1}'));
          for (final name in ['Secret', 'red"', 'hidden-owner']) {
            expect(reply.body, isNot(contains(name)));
          }
        }
      }

      await hidden();
      await pg.execute(teamGrant(viewer.id, 'red', 'viewer'));
      for (final token in [viewer.token, admin.token]) {
        for (final (index, reply) in (await replies(token)).indexed) {
          expect(reply.status, 200, reason: reply.body);
          final [first, second] = [
            for (final id in ['1', '2'])
              RegExp('"$id":([0-9]+)').firstMatch(reply.body)?.group(1),
          ];
          final byRule = index ~/ 2 == 1;
          expect((first, second), byRule ? ('2', '2') : ('1', '1'));
          expect(reply.body.contains('Secret'), index < 2);
        }
      }
      await pg.execute(teamGrant(viewer.id, 'red', null));
      await hidden();
      for (final token in [null, gone.token]) {
        for (final reply in await replies(token)) {
          expect(reply.status, isNot(200));
          for (final name in ['rows', 'Counts', 'Secret', 'owner', 'cursor']) {
            expect(reply.body, isNot(contains(name)));
          }
        }
      }
    }),
  );

  test('SG8 No hidden influence', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([incidentRule('r', count: 1)]);
    await f.commit([problem('a', 1)], 1);
    await f.session.db.unsafeExecute("UPDATE person SET role='admin'");
    final [id] = await f.ids();
    final [[summary as String]] = await f.session.db.unsafeQuery(
      'SELECT summary FROM alerts',
    );
    final console = f.client.incidentConsole;
    Future<List<Object?>> told(String text) async {
      final query = ConsoleIncidentQuery(
        status: .all,
        severity: .any,
        sort: .newest,
        q: text,
      );
      final list = await console.snapshot(query: query);
      final page = await console.feed('v1.0.0', 100, query: query);
      return [
        for (final window in [list, page.window])
          (
            window.rows.length,
            window.matchedOpen,
            window.matchedEnded,
            '${window.summaryMatches}',
          ),
      ];
    }

    await readableFeed(f.client, 'v1.0.0');
    expect(await told(summary), everyElement((1, 1, 0, '{$id: true}')));
    f.runtime.teamAccessForTest = const NoAccess();
    expect(await told(summary), everyElement((0, 0, 0, '{}')));
    expect(await told('absent'), await told(summary));
  });

  test('IQ10 No second route to data', () async {
    final f = await OperatorPipeline.open();
    await f.p.publish([incidentRule('r', count: 1)]);
    await f.commit([
      problem('a', 1),
      problem('b', 1, labels: {'grp': 'other'}),
    ], 1);
    await f.session.db.unsafeExecute("UPDATE person SET role='admin'");
    final [first, second] = await f.ids();
    await f.session.db.unsafeExecute(
      "UPDATE incidents SET status='closed' WHERE id=$second",
    );
    Future<void> record() => f.session.db.unsafeExecute(
      'INSERT INTO activity(occurred_at,entity_kind,entity_id,'
      'entity_version,change_kind,actor_kind) '
      "VALUES (now(),'incident',$first,1,'acknowledged','pipeline')",
    );
    final query = ConsoleIncidentQuery(
      status: .all,
      severity: .any,
      sort: .changed,
    );
    final console = f.client.incidentConsole;

    /// Everything both calls say about incidents, except cursor and stamp.
    Future<List<Object>> told() async {
      final list = await console.snapshot(query: query);
      final feed = await console.feed('v1.0.0', 1, query: query);
      final whole = await console.feed('v1.0.0', 100, query: query);
      return [
        for (final s in [list, feed.window])
          for (final count in [
            s.rows.length,
            s.openTotal,
            s.endedTotal,
            s.matchedOpen!,
            s.matchedEnded!,
          ])
            count > 0,
        feed.entries.isNotEmpty,
        feed.updates.isNotEmpty,
        feed.more,
        whole.heldBack,
      ];
    }

    await record();
    await readableFeed(f.client, 'v1.0.0');
    final started = Completer<void>();
    final release = Completer<void>();
    final holding = f.session.db.transaction((tx) async {
      await f.session.db.unsafeQuery(
        'SELECT pg_current_xact_id()',
        transaction: tx,
      );
      started.complete();
      await release.future;
    });
    try {
      await started.future;
      await record();
      expect(await told(), everyElement(isTrue));
      f.runtime.teamAccessForTest = const NoAccess();
      expect(await told(), everyElement(isFalse));
    } finally {
      release.complete();
      await holding;
    }
  });

  test(
    'AC2 Refused calls',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      final incident = await operatorIncident(pg);
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      final operator = await p.join(child, 'operator');
      final before = await _effects(pg);
      for (final call in _protected(incident)) {
        for (final token in [null, 'nonsense', outputToken]) {
          final reply = await _send(child, call, token);
          expect(reply.status, 401, reason: '${call.$2}: ${reply.body}');
          expect(reply.body, isNot(contains('bad')), reason: call.$2);
        }
        for (final (role, person) in [
          (PersonRole.viewer, viewer),
          (PersonRole.incidentOperator, operator),
        ]) {
          if (_rank(role) < _rank(call.$1)) {
            await _expectRoleRefused(child, call, person);
          }
        }
      }
      expect(await _effects(pg), before);

      final seen = <Object>[];
      final closed = Completer<void>();
      p
          .client(child)
          .alertConsole
          .wakeUps()
          .listen(
            seen.add,
            onError: seen.add,
            onDone: closed.complete,
          );
      await closed.future;
      expect(seen, [isA<Exception>()]);
      await postOutputAlert(child);
      expect(seen, hasLength(1));
    }),
  );

  test(
    'AC3 Absent even for admins',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final admin = await p.claimAdmin(child, 'admin@example.test');
      final client = p.client(child, admin);
      for (final (endpoint, method) in [
        ('serverpod_auth_core.status', 'isSignedIn'),
        ('serverpod_auth_core.status', 'signOutAllDevices'),
        ('serverpod_auth_core.userProfileInfo', 'get'),
        ('serverpod_auth_idp.emailIdp', 'hasAccount'),
        ('serverpod_cloud_storage', 'file'),
        ('serverpod_cloud_storage', 'upload'),
        ('serverpod_cloud_storage', 'temporaryFile'),
      ]) {
        const input = {'storage': 'public', 'path': 'a', 'key': 'k'};
        for (final (path, body) in [
          ('$endpoint/$method', input),
          (endpoint, {...input, 'method': method}),
          ('$endpoint?method=$method&storage=public&path=a&key=k', input),
        ]) {
          final reply = await rawCall(
            child,
            path,
            body,
            headers: {'authorization': 'Bearer $admin'},
          );
          expect(
            reply.status,
            anyOf(HttpStatus.notFound, HttpStatus.badRequest),
            reason: '$path: ${reply.body}',
          );
        }
        await expectLater(
          (client.callStreamingServerEndpoint<Stream<Object?>, Object?>(
                    endpoint,
                    method,
                    {},
                    {},
                  )
                  as Stream<Object?>)
              .first,
          throwsException,
          reason: '$endpoint.$method',
        );
      }
      expect((await client.me.get()).role, PersonRole.admin);
    }),
  );

  test(
    'PV1 Private even from admins',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final pg = await p.operator.connect();
      final people = <String, EndpointIncidentConsole>{
        for (final (name, role) in [
          ('ann', PersonRole.viewer),
          ('bob', PersonRole.viewer),
          ('chief', PersonRole.admin),
        ])
          name: p
              .client(child, (await p.join(child, name, role)).token)
              .incidentConsole,
      };
      Future<List<ConsoleSavedView>> views(String name) async {
        while (true) {
          try {
            return (await people[name]!.snapshot()).savedViews!;
          } on IncidentConsoleException catch (error) {
            // Only a slow machine uses up the time limit of so small a read.
            if (error.code != 'console_read_failed') rethrow;
          }
        }
      }

      for (final name in people.keys) {
        await people[name]!.saveView('Disks', '/incidents?q=$name');
      }
      final stored = await _effects(pg);
      final [foreign] = await views('bob');
      for (final name in ['ann', 'chief']) {
        for (final id in [foreign.id, _unknown, 'bad-id', '', 'a\u0000b']) {
          await people[name]!.removeView(id);
        }
      }
      expect(await _effects(pg), stored);
      for (final name in people.keys) {
        final [view] = await views(name);
        expect((view.name, view.description), ('Disks', '/incidents?q=$name'));
      }

      // A full account changes the answer for nobody else.
      for (var n = 1; n < 10; n++) {
        await people['bob']!.saveView('View $n', '/incidents');
      }
      await people['bob']!.removeView(foreign.id);
      expect(await views('bob'), hasLength(9));
      for (final name in ['ann', 'chief']) {
        await people[name]!.saveView('View 1', '/incidents');
        expect(await views(name), hasLength(2));
      }
    }),
  );

  test(
    'AC4 Installation boundary',
    () => withSignInProcess((p) async {
      // The same private values everywhere, so one session is valid on all
      // four servers and only the place of the call can refuse it.
      final shared = {
        'SERVERPOD_PASSWORD_emailSecretHashPepper': 'test-email-pepper' * 3,
        'SERVERPOD_PASSWORD_serverSideSessionKeyHashPepper':
            'test-session-pepper' * 3,
      };
      final api = await p.start(role: 'api', overrides: shared);
      final pg = await p.operator.connect();
      final incident = await operatorIncident(pg);
      final person = await p.join(api, 'operator', PersonRole.admin);
      final worker = await p.start(role: 'worker', overrides: shared);
      // Production takes no plain HTTP output, so this server gets its own file.
      final config = File('${p.operator.environment['TEST_GATE_PATH']}-config');
      await config.writeAsString(
        '{"format_version":1,"revision":2,"sources":[],"outputs":[]}',
      );
      final production = await p.start(
        mode: 'production',
        role: 'api',
        overrides: {
          ...shared,
          'CORRELIA_INGEST_CONFIG': config.path,
          'SERVERPOD_DATABASE_REQUIRE_SSL': 'false',
          'SERVERPOD_PASSWORD_database': 'unused-test-unix-socket-password',
        },
      );
      final path = '${p.operator.environment['TEST_GATE_PATH']}-unready';
      final gate = File(path).openSync(mode: FileMode.write);
      await gate.lock();
      try {
        final unready = await p.start(
          wait: false,
          overrides: {
            ...shared,
            'CORRELIA_INGEST_CONFIG': config.path,
            'CORRELIA_TEST_SUBSYSTEM_START_GATE': path,
          },
        );
        await unready.waitForOutput(
          RegExp('test subsystem start gate: waiting'),
          timeout: null,
        );
        const denied = 'Console access denied';
        const starting = 'server_starting';
        const foreign = {'host': 'bad.example'};
        for (final (who, server, headers, message) in [
          ('worker', worker, const <String, String>{}, denied),
          ('unready', unready, const <String, String>{}, starting),
          ('host', api, foreign, denied),
          // Somebody who may not call at all learns nothing about the start.
          ('unready host', unready, foreign, denied),
        ]) {
          for (final call in _protected(incident)) {
            final reply = await rawCall(
              server,
              call.$2,
              call.$3,
              headers: {'authorization': 'Bearer ${person.token}', ...headers},
            );
            final reason = '$who ${call.$2}: ${reply.body}';
            expect(reply.status, 400, reason: reason);
            expect(
              reply.body,
              contains('"message":"$message"'),
              reason: reason,
            );
          }
          if (headers.isEmpty) {
            await expectLater(
              p.client(server, person.token).alertConsole.wakeUps().first,
              throwsA(
                isA<ConsoleAccessDeniedException>().having(
                  (e) => e.message,
                  'message',
                  message,
                ),
              ),
              reason: who,
            );
          }
        }
      } finally {
        await gate.close();
      }
      await p.client(api, person.token).me.get();
      // Production serves a signed-in person under any host name.
      await p.client(production, person.token).me.get();
      final anonymous = await rawCall(
        production,
        'me/get',
        const {},
        headers: {'host': 'bad.example'},
      );
      expect(anonymous.status, 401, reason: anonymous.body);
    }),
  );

  test(
    'AC5 Same session',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final incident = await operatorIncident(await p.operator.connect());
      final sam = await p.join(child, 'sam', PersonRole.viewer);
      final client = p.client(child, sam.token);
      final people = await p.admin(child);
      Matcher refused<T>() => throwsA(isA<T>());

      for (final role in <PersonRole>[
        .viewer,
        .incidentOperator,
        .admin,
        .incidentOperator,
        .viewer,
      ]) {
        await people.changeRole('sam@example.test', role);
        await client.alertConsole.snapshot();
        await client.incidentConsole.snapshot();
        await expectLater(
          client.incidentOperator.listNotes(incidentId: '$incident'),
          role == .viewer ? refused<IncidentOperatorException>() : completes,
          reason: '$role',
        );
        await expectLater(
          client.deadLetter.status(),
          role == .admin ? completes : refused<QueueOperatorException>(),
          reason: '$role',
        );
      }
    }),
  );

  test(
    'AC6 Removal, sign-out or expiry',
    () => withSignInProcess((p) async {
      final other = await p.start(role: 'api');
      final child = await p.start();
      final sam = await p.join(child, 'sam', PersonRole.viewer);
      final desk = p.client(child, sam.token);
      final phone = p.client(
        child,
        await p.signIn(child, 'sam@example.test'),
      );
      final beside = p.client(other, await p.signIn(child, 'sam@example.test'));

      final deskList = await _LiveList.open(desk, child);
      final phoneList = await _LiveList.open(phone, child);
      final farList = await _LiveList.open(beside, child);
      Future<void> refused(Client client) async {
        final unauthorized = throwsA(isA<ServerpodClientUnauthorized>());
        await expectLater(client.alertConsole.snapshot(), unauthorized);
        await expectLater(client.incidentConsole.snapshot(), unauthorized);
        await expectLater(
          client.incidentConsole.snapshot(
            query: ConsoleIncidentQuery.fromJson(_query),
          ),
          unauthorized,
        );
        await expectLater(
          client.alertConsole.wakeUps().first,
          throwsA(isA<Exception>()),
        );
      }

      // Signing one device out leaves the others working.
      final cursor = (await phone.alertConsole.snapshot()).cursor;
      await desk.modules.serverpod_auth_core.status.signOutDevice();
      await deskList.over.future;
      await refused(desk);
      await phoneList.next(child);
      // A late wake-up for an earlier alert can end that wait too soon.
      while ((await phone.alertConsole.feed(cursor, 100)).entries.isEmpty) {}

      // Removal ends the rest. The other server gets no notice of it, so its
      // stream ends at its next check.
      await (await p.admin(child)).remove('sam@example.test');
      await refused(phone);
      await refused(beside);
      await phoneList.over.future;
      await farList.over.future;
      final seen = [deskList.wakes, phoneList.wakes, farList.wakes];

      // A new session picks the feed up where the old one left it.
      final reader = await p.reader(child);
      final readerList = await _LiveList.open(reader, child);
      expect((await readableFeed(reader, cursor)).entries, isNotEmpty);
      expect([deskList.wakes, phoneList.wakes, farList.wakes], seen);
      await readerList.close();
    }),
  );

  test(
    'AC8 No status for viewers',
    () => withSignInProcess((p) async {
      final child = await p.start();
      final viewer = await p.join(child, 'viewer', PersonRole.viewer);
      final replies = [
        for (final source in [outputSource, _unknown])
          await _send(child, (
            .incidentOperator,
            'icinga2Stream/status',
            {'sourceId': source},
          ), viewer.token),
      ];
      expect(replies.map((reply) => reply.status), [400, 400]);
      expect(replies.first.body, contains('Console access denied'));
      expect(replies.first.body, replies.last.body);
    }),
  );

  for (final (name, path, inputs) in [
    (
      'AC9 Preview is not ingestion',
      'mappingPreview/preview',
      [
        {'sourceId': outputSource, 'sample': 'bad'},
        {'sourceId': outputSource, 'sample': '{}', 'draftMapping': 'bad'},
      ],
    ),
    (
      'AC10 No lookup for viewers',
      'ruleSimulator/simulate',
      [
        {'eventId': _unknown, 'observedAt': '2026-11-10T12:00:00Z'},
        {'eventJson': '{}', 'draftMatcher': 'bad'},
      ],
    ),
  ]) {
    test(
      name,
      () => withSignInProcess((p) async {
        final child = await p.start();
        final viewer = await p.join(child, 'viewer', PersonRole.viewer);
        final operator = await p.join(child, 'operator');
        for (final input in inputs) {
          final _Call call = (.incidentOperator, path, input);
          await _expectRoleRefused(child, call, viewer);
          expect((await _send(child, call, outputToken)).status, 401);
          // The same input gets its real answer once the role allows it.
          final answer = await _send(child, call, operator.token);
          expect(answer.status, 200, reason: answer.body);
          expect(answer.body, matches(RegExp('"(validationError|error)":{')));
        }
      }),
    );
  }
}

/// Makes valid calls on new incidents, so no call depends on another one.
final class _Work {
  _Work(this._pg);

  final Connection _pg;
  var _serial = 0;

  /// The eight valid calls, each on two new incidents of [team].
  Future<List<_Call>> calls(String? team) async {
    final calls = <_Call>[];
    for (var i = 0; i < 8; i++) {
      final serial = ++_serial;
      final [id, other] = [
        for (final side in ['a', 'b'])
          await operatorIncident(_pg, group: '$serial$side'),
      ];
      final alert = await operatorMember(_pg, id, '$serial-one');
      await operatorMember(_pg, id, '$serial-two');
      if (team != null) {
        await _pg.execute(teamIncident(id, team));
        await _pg.execute(teamIncident(other, team));
      }
      final (method, args) = operatorCalls(id, other, alert)[i];
      calls.add((
        .incidentOperator,
        'incidentOperator/$method',
        {...args, if (i < 7) 'requestId': actionKey(serial)},
      ));
    }
    return calls;
  }
}

int _rank(PersonRole role) => switch (role) {
  PersonRole.viewer => 0,
  PersonRole.incidentOperator => 1,
  PersonRole.admin => 2,
};

/// One device's open wake-up stream.
final class _LiveList {
  _LiveList._(this._client) {
    _subscription = _client.alertConsole.wakeUps().listen(
      (_) => wakes++,
      onError: (Object _) {},
      onDone: over.complete,
    );
  }

  final Client _client;

  /// Opens the stream and waits until it has delivered a wake-up.
  static Future<_LiveList> open(Client client, ChildServer child) async {
    final list = _LiveList._(client);
    await list.next(child);
    return list;
  }

  late final StreamSubscription<FeedWakeUp> _subscription;

  /// Completes when the server has ended the stream.
  final over = Completer<void>();

  /// The number of wake-ups received.
  int wakes = 0;

  /// Sends [child] alerts until one brings a wake-up.
  ///
  /// The first can arrive before the server knows this stream.
  Future<void> next(ChildServer child) async {
    final before = wakes;
    var cursor = (await _client.alertConsole.snapshot()).cursor;
    while (wakes == before) {
      await postOutputAlert(child);
      var page = await _client.alertConsole.feed(cursor, 100);
      while (wakes == before && page.entries.isEmpty) {
        page = await _client.alertConsole.feed(cursor, 100);
      }
      cursor = page.nextCursor;
    }
  }

  /// Stops listening.
  Future<void> close() => _subscription.cancel();
}
