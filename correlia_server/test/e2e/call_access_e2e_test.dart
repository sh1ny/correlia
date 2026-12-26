@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart' show Connection;
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/output_process.dart';
import '../support/readable_feed.dart';
import '../support/sign_in_process.dart';
import '../support/team_fixture.dart';
import '../support/test_people.dart';

const _unknown = '99999999-9999-4999-8999-999999999999';

typedef _Call = (PersonRole minimum, String path, Map<String, Object?> input);

/// Every protected call the owner approved. [incident] exists. Where a call
/// takes input that can be wrong, it is, so a refusal that came after the
/// input was read would show.
List<_Call> _protected(int incident) => [
  (.viewer, 'me/get', {}),
  (.viewer, 'alertConsole/snapshot', {}),
  (.viewer, 'alertConsole/feed', {'cursor': 'bad-cursor', 'limit': 10}),
  (.viewer, 'incidentConsole/snapshot', {}),
  (.viewer, 'incidentConsole/feed', {'cursor': 'bad-cursor', 'limit': 10}),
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
  ])
    '${await pg.execute('SELECT t::text FROM $table t ORDER BY 1')}',
];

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

      var serial = 0;

      /// The eight valid calls, each on two new incidents of [team].
      Future<List<_Call>> work(String? team) async {
        final calls = <_Call>[];
        for (var i = 0; i < 8; i++) {
          final [id, other] = [
            for (final side in ['a', 'b'])
              await operatorIncident(pg, group: '${++serial}$side'),
          ];
          final alert = await operatorMember(pg, id, '$serial-one');
          await operatorMember(pg, id, '$serial-two');
          if (team != null) {
            await pg.execute(teamIncident(id, team));
            await pg.execute(teamIncident(other, team));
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

      final [blue, unassigned] = [await work('blue'), await work(null)];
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
