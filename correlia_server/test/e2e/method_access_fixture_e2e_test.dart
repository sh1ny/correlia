@Tags(['e2e'])
@Timeout(Duration(minutes: 8))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart' show Connection, Sql;
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/output_process.dart';
import '../support/person_access.dart';
import '../support/queue_operator.dart';

// The fixture is this test's own statement of who may call what. It is
// never read from the server's access table, so a wrong entry there fails
// here.

/// A rule as the fixture names it.
enum _Rule {
  public,
  signOut,
  signedIn,
  viewer,
  operator,
  admin,
  personOrIncident,
  deadLetter,
  local,
}

/// Every method of the generated protocol and its rule.
const _fixture = <String, _Rule>{
  'alertConsole.snapshot': _Rule.viewer,
  'alertConsole.feed': _Rule.viewer,
  'alertConsole.wakeUps': _Rule.viewer,
  'deadLetter.list': _Rule.deadLetter,
  'deadLetter.replay': _Rule.deadLetter,
  'deadLetter.replayBatch': _Rule.deadLetter,
  'deadLetter.status': _Rule.deadLetter,
  'icinga2Stream.status': _Rule.viewer,
  'incidentConsole.snapshot': _Rule.viewer,
  'incidentConsole.feed': _Rule.viewer,
  'incidentConsole.members': _Rule.viewer,
  'incidentConsole.refresh': _Rule.viewer,
  'incidentOperator.acknowledge': _Rule.personOrIncident,
  'incidentOperator.unacknowledge': _Rule.personOrIncident,
  'incidentOperator.close': _Rule.personOrIncident,
  'incidentOperator.merge': _Rule.personOrIncident,
  'incidentOperator.split': _Rule.personOrIncident,
  'incidentOperator.link': _Rule.personOrIncident,
  'incidentOperator.addNote': _Rule.personOrIncident,
  'incidentOperator.listNotes': _Rule.personOrIncident,
  'mappingPreview.preview': _Rule.local,
  'ruleSimulator.simulate': _Rule.local,
  'signIn.requestCode': _Rule.public,
  'signIn.enterCode': _Rule.public,
  'signIn.signOut': _Rule.signOut,
  'firstAdmin.requestCode': _Rule.public,
  'firstAdmin.enterCode': _Rule.public,
  'me.whoAmI': _Rule.signedIn,
  'sessions.listMine': _Rule.signedIn,
  'sessions.end': _Rule.signedIn,
  'sessions.endAllOthers': _Rule.signedIn,
  'people.list': _Rule.admin,
  'people.invite': _Rule.admin,
  'people.changeRole': _Rule.admin,
  'people.remove': _Rule.admin,
  'people.endSessions': _Rule.admin,
};

/// Arguments each method decodes, chosen so an allowed call changes nothing
/// the next caller depends on.
/// The installation id of the running test's install, which a sign-out
/// names; each test sets it once its database is up.
var _installation = '0' * 32;

Map<String, Object?> _arguments(String method) => switch (method) {
  'alertConsole.feed' || 'incidentConsole.feed' => {'cursor': '0', 'limit': 1},
  'deadLetter.list' || 'deadLetter.replayBatch' => {
    'filter': {'kind': 'raw'},
    'limit': 1,
  },
  'deadLetter.replay' => {'kind': 'raw', 'occurrence': 999999},
  'icinga2Stream.status' => {
    'sourceId': '00000000-0000-4000-8000-000000000000',
  },
  'incidentConsole.members' => {'incidentId': '999999'},
  'incidentConsole.refresh' => {
    'incidentId': '999999',
    'alertIds': <String>[],
    'includeRelated': false,
  },
  'incidentOperator.acknowledge' ||
  'incidentOperator.unacknowledge' ||
  'incidentOperator.close' => actionArgs(999999, 1, 1),
  'incidentOperator.merge' => {
    ...actionArgs(999999, 1, 2),
    'targetIncidentId': '999998',
    'targetExpectedVersion': '1',
  },
  'incidentOperator.split' => {...actionArgs(999999, 1, 3), 'alertId': '1'},
  'incidentOperator.link' => {
    ...actionArgs(999999, 1, 4),
    'relatedIncidentId': '999998',
    'relatedExpectedVersion': '1',
  },
  'incidentOperator.addNote' => {...actionArgs(999999, 1, 5), 'body': 'n'},
  'incidentOperator.listNotes' => {'incidentId': '999999'},
  'mappingPreview.preview' => {'sourceId': outputSource, 'sample': '{}'},
  'ruleSimulator.simulate' => {'eventId': '1'},
  'signIn.requestCode' => {'address': 'nobody@example.test'},
  'signIn.enterCode' => {'address': 'nobody@example.test', 'code': '000000'},
  'signIn.signOut' => {
    'expectedSession': unknownHandle,
    'expectedInstallation': _installation,
  },
  'firstAdmin.requestCode' => {
    'token': 'fa1.${'A' * 43}',
    'address': 'nobody@example.test',
  },
  'firstAdmin.enterCode' => {
    'token': 'fa1.${'A' * 43}',
    'address': 'nobody@example.test',
    'code': '000000',
  },
  'sessions.end' => {'handle': unknownHandle},
  'people.list' => {'limit': 1},
  'people.invite' => {
    'address': 'invited-${DateTime.now().microsecondsSinceEpoch}@example.test',
    'role': 'viewer',
  },
  'people.changeRole' => {'personId': 999999, 'role': 'viewer'},
  'people.remove' || 'people.endSessions' => {'personId': 999999},
  _ => const {},
};

/// A caller of the fixture, on the api process unless [worker].
enum _Caller { none, viewer, operator, admin, incident, deadLetter }

/// The answer the fixture expects.
enum _Answer {
  allowed,
  unauthorized,
  forbidden,
  notFound,
  operatorDenied,
  consoleDenied,
  unavailable,
  notSignedIn,
}

_Answer _expected(_Rule rule, _Caller caller, {required bool worker}) {
  final person = switch (caller) {
    _Caller.viewer || _Caller.operator || _Caller.admin => true,
    _ => false,
  };
  final machine = caller == _Caller.incident || caller == _Caller.deadLetter;
  if (worker) {
    return switch (rule) {
      _Rule.deadLetter => _Answer.operatorDenied,
      _Rule.personOrIncident when machine => _Answer.operatorDenied,
      _Rule.local => _Answer.consoleDenied,
      _ => _Answer.notFound,
    };
  }
  final rank = switch (caller) {
    _Caller.viewer => 1,
    _Caller.operator => 2,
    _Caller.admin => 3,
    _ => 0,
  };
  _Answer atLeast(int needed) => !person
      ? _Answer.unauthorized
      : rank >= needed
      ? _Answer.allowed
      : _Answer.forbidden;
  return switch (rule) {
    _Rule.public || _Rule.local => _Answer.allowed,
    // Only a person sends a cookie; a machine's header means no cookie is
    // read, so sign-out finds no session.
    _Rule.signOut => person ? _Answer.allowed : _Answer.notSignedIn,
    _Rule.signedIn || _Rule.viewer => atLeast(1),
    _Rule.operator => atLeast(2),
    _Rule.admin => atLeast(3),
    _Rule.personOrIncident => switch (caller) {
      _Caller.incident => _Answer.allowed,
      _Caller.deadLetter => _Answer.operatorDenied,
      _ => atLeast(2),
    },
    _Rule.deadLetter =>
      caller == _Caller.deadLetter ? _Answer.allowed : _Answer.operatorDenied,
  };
}

/// Reads the generated method list from the server's generated dispatch.
Map<String, bool> _generatedMethods() {
  final source = File('lib/src/generated/endpoints.dart').readAsStringSync();
  final endpoints = RegExp(
    r"connectors\['(\w+)'\] = _\w+\.EndpointConnector\(",
  ).allMatches(source).toList();
  final methods = <String, bool>{};
  for (var i = 0; i < endpoints.length; i++) {
    final end = i + 1 < endpoints.length
        ? endpoints[i + 1].start
        : source.length;
    final block = source.substring(endpoints[i].start, end);
    for (final match in RegExp(
      r"'(\w+)': _\w+\.(MethodConnector|MethodStreamConnector)\(",
    ).allMatches(block)) {
      methods['${endpoints[i][1]}.${match[1]}'] =
          match[2] == 'MethodStreamConnector';
    }
  }
  return methods;
}

/// Reads the method list from the generated client's endpoint classes.
Set<String> _clientMethods() {
  final source = File(
    '../correlia_client/lib/src/protocol/client.dart',
  ).readAsStringSync();
  final methods = <String>{};
  for (final match in RegExp(
    r"caller\.(?:callServerEndpoint|callStreamingServerEndpoint)<[^(]*\(\s*'(\w+)',\s*'(\w+)',",
  ).allMatches(source)) {
    methods.add('${match[1]}.${match[2]}');
  }
  return methods;
}

_Answer _classify(AccessReply reply) {
  if (reply.status == 200 && reply.body.contains('notSignedIn')) {
    return _Answer.notSignedIn;
  }
  // A method can answer unavailable itself, as the sign-out does when its
  // own session read fails.
  if (reply.status == 503 && reply.body.isEmpty) return _Answer.unavailable;
  if (reply.stage == 'method') return _Answer.allowed;
  if (accessErrorCode(reply) == 'operator_access_denied') {
    return _Answer.operatorDenied;
  }
  if (accessErrorCode(reply) == 'ConsoleAccessDeniedException') {
    return _Answer.consoleDenied;
  }
  return switch (reply.status) {
    401 when reply.body.isEmpty => _Answer.unauthorized,
    403 when reply.body.isEmpty => _Answer.forbidden,
    404 when reply.body.isEmpty => _Answer.notFound,
    503 when reply.body.isEmpty => _Answer.unavailable,
    _ => throw StateError(
      'unexpected answer ${reply.status} ${reply.stage} ${reply.body}',
    ),
  };
}

/// [_classify], or null for an answer no caller should get.
_Answer? _classifyOrNull(AccessReply reply) {
  try {
    return _classify(reply);
  } on StateError {
    return null;
  }
}

/// An unexpected answer as the mismatch list shows it.
String _shown(AccessReply reply) =>
    '${reply.status} ${reply.stage} ${reply.body}';

/// One method of each rule, the rows MA1b repeats.
const _representatives = {
  _Rule.public: 'signIn.requestCode',
  _Rule.signOut: 'signIn.signOut',
  _Rule.signedIn: 'me.whoAmI',
  _Rule.viewer: 'alertConsole.snapshot',
  _Rule.admin: 'people.list',
  _Rule.personOrIncident: 'incidentOperator.listNotes',
  _Rule.deadLetter: 'deadLetter.status',
  _Rule.local: 'mappingPreview.preview',
};

/// Calls each of [_representatives] on [child] as [person], with the
/// dead-letter credential on the dead-letter rule unless [bearerAll] sends
/// one bearer on every call.
Future<Map<_Rule, _Answer>> _probe(
  ChildServer child,
  SeededPerson person, {
  String? handle,
  String? origin,
  String? bearerAll,
}) async => {
  for (final MapEntry(key: rule, value: method) in _representatives.entries)
    rule: _classify(
      await accessRpc(
        child,
        method.split('.').first,
        method.split('.').last,
        _arguments(method),
        origin: origin ?? consoleOrigin(child),
        cookie: sessionCookie(person),
        handle: handle ?? person.handle,
        bearer: bearerAll ?? (rule == _Rule.deadLetter ? operatorToken : null),
      ),
    ),
};

/// A digest of each incident, alert, note, dead-letter, person and session
/// table, every column included (MA5).
Future<Map<String, String>> _world(Connection pg) async {
  final tables = await pg.execute('''
    SELECT table_name::text FROM information_schema.tables
    WHERE table_schema='public' AND table_type='BASE TABLE'
      AND (table_name ~ '^(incident|alert|person)' OR table_name ~ 'note'
        OR table_name='pipeline_failures')
    ORDER BY 1
  ''');
  return {
    for (final name in [for (final row in tables) row[0]! as String])
      name:
          (await pg.execute(
                'SELECT md5(coalesce(string_agg(t::text, \',\' ORDER BY t::text), \'\')) '
                'FROM "$name" t',
              )).single[0]!
              as String,
  };
}

/// The check file of the running test, absent until a test writes it.
File _checkFile(OperatorProcess p) {
  final file = File('${p.environment['TEST_GATE_PATH']}-check');
  if (file.existsSync()) file.deleteSync();
  addTearDown(() {
    if (file.existsSync()) file.deleteSync();
  });
  return file;
}

/// The decoded body of an answered call.
Object? _answer(AccessReply reply) {
  expect([reply.status, reply.stage], [200, 'method'], reason: reply.body);
  return jsonDecode(reply.body);
}

/// [_answer] of a call that answers an object.
Map<String, Object?> _body(AccessReply reply) =>
    _answer(reply)! as Map<String, Object?>;

void main() {
  test(
    'MA1 the access test covers the generated protocol',
    () => withOperatorProcess((p) async {
      final generated = _generatedMethods();
      expect(generated, isNotEmpty, reason: 'the generated dispatch parsed');
      expect(
        _clientMethods(),
        generated.keys.toSet(),
        reason: 'the generated client and dispatch list the same methods',
      );
      expect(
        generated.keys.toSet().difference(_fixture.keys.toSet()),
        isEmpty,
        reason: 'generated methods the fixture lacks',
      );
      expect(
        _fixture.keys.toSet().difference(generated.keys.toSet()),
        isEmpty,
        reason: 'fixture methods the server lacks',
      );

      final api = await p.startAccess();
      final worker = await p.startAccess(role: 'worker');
      final pg = await p.connect();
      _installation = await installationIdOf(pg);
      final viewer = await seedPerson(pg, 'viewer');
      final operator = await seedPerson(pg, 'operator');
      final admin = await seedPerson(pg, 'admin');
      final people = {
        _Caller.viewer: viewer,
        _Caller.operator: operator,
        _Caller.admin: admin,
      };
      final origin = consoleOrigin(api);

      Future<AccessReply> call(
        ChildServer child,
        String method,
        _Caller caller,
      ) {
        final [endpoint, name] = method.split('.');
        final person = people[caller];
        return accessRpc(
          child,
          endpoint,
          name,
          _arguments(method),
          cookie: person == null ? null : sessionCookie(person),
          origin: person == null ? null : origin,
          handle: person?.handle,
          bearer: switch (caller) {
            _Caller.incident => alphaToken,
            _Caller.deadLetter => operatorToken,
            _ => null,
          },
        );
      }

      final mismatches = <String>[];
      for (final MapEntry(key: method, value: rule) in _fixture.entries) {
        if (generated[method] ?? false) continue;
        for (final caller in _Caller.values) {
          final want = _expected(rule, caller, worker: false);
          final reply = await call(api, method, caller);
          final got = _classifyOrNull(reply);
          if (got != want) {
            mismatches.add(
              'api $method $caller: ${got ?? _shown(reply)} != $want',
            );
          }
        }
        for (final caller in [_Caller.viewer, _Caller.incident]) {
          final want = _expected(rule, caller, worker: true);
          final reply = await call(worker, method, caller);
          final got = _classifyOrNull(reply);
          if (got != want) {
            mismatches.add(
              'worker $method $caller: ${got ?? _shown(reply)} != $want',
            );
          }
        }
      }

      // Streams: an allowed open delivers one wake-up the test triggers.
      for (final MapEntry(key: method, value: rule) in _fixture.entries) {
        if (!(generated[method] ?? false)) continue;
        final [endpoint, name] = method.split('.');
        for (final caller in _Caller.values) {
          final person = people[caller];
          final open = await openAccessStream(
            api,
            endpoint,
            name,
            {'expectedSession': person?.handle ?? unknownHandle},
            cookie: person == null ? null : sessionCookie(person),
            origin: person == null ? null : origin,
            bearer: switch (caller) {
              _Caller.incident => alphaToken,
              _Caller.deadLetter => operatorToken,
              _ => null,
            },
          );
          try {
            final want = _expected(rule, caller, worker: false);
            final expected = switch (want) {
              _Answer.allowed => OpenMethodStreamResponseType.success,
              _Answer.unauthorized =>
                OpenMethodStreamResponseType.authenticationFailed,
              _Answer.forbidden =>
                OpenMethodStreamResponseType.authorizationDeclined,
              _ => OpenMethodStreamResponseType.endpointNotFound,
            };
            if (open.response != expected) {
              mismatches.add(
                'stream $method $caller: ${open.response} != $expected',
              );
              continue;
            }
            if (want != _Answer.allowed) continue;
            final wake = open.messages
                .firstWhere(
                  (m) =>
                      m is MethodStreamMessage ||
                      m is MethodStreamSerializableException ||
                      m is CloseMethodStreamCommand,
                )
                .timeout(const Duration(seconds: 30));
            await postAlert(api, 'ma1-$caller');
            final message = await wake;
            if (message is! MethodStreamMessage ||
                message.object is! FeedWakeUp) {
              mismatches.add('stream $method $caller: got $message');
            }
          } finally {
            await open.close();
          }
        }
        final workerOpen = await openAccessStream(
          worker,
          endpoint,
          name,
          {'expectedSession': viewer.handle},
          cookie: sessionCookie(viewer),
          origin: origin,
        );
        await workerOpen.close();
        if (workerOpen.response !=
            OpenMethodStreamResponseType.endpointNotFound) {
          mismatches.add('worker stream $method: ${workerOpen.response}');
        }
      }
      expect(mismatches, isEmpty);
    }),
  );

  test(
    'MA1b the access test covers the exceptional cases',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      _installation = await installationIdOf(pg);
      final viewer = await seedPerson(pg, 'viewer');
      final other = await seedPerson(pg, 'viewer');
      final odd = await seedPerson(pg, 'viewer');
      await pg.execute(
        Sql.named('UPDATE person SET "role"=@role WHERE id=@id'),
        parameters: {'role': 'superuser', 'id': odd.personId},
      );
      const a = _Answer.allowed;
      const u = _Answer.unauthorized;
      const f = _Answer.forbidden;
      const od = _Answer.operatorDenied;
      const na = _Answer.unavailable;
      final mismatches = <String>[];
      void check(String label, Map<_Rule, _Answer> got, List<_Answer> want) {
        final expected = Map.fromIterables(_representatives.keys, want);
        for (final MapEntry(:key, :value) in expected.entries) {
          if (got[key] != value) {
            mismatches.add('$label ${_representatives[key]}: ${got[key]}');
          }
        }
      }

      // Order: public, signOut, signedIn, viewer, admin, personOrIncident,
      // deadLetter, local.
      check('lookup ok', await _probe(api, viewer), [a, a, a, a, f, f, a, a]);
      check(
        'unknown role',
        await _probe(api, odd),
        [a, a, f, f, f, f, a, a],
      );
      check(
        'machine header and cookie',
        await _probe(api, viewer, bearerAll: alphaToken),
        [a, _Answer.notSignedIn, u, u, u, a, od, a],
      );
      check(
        'unlisted origin',
        await _probe(api, viewer, origin: 'http://evil.example'),
        [f, f, f, f, f, f, f, f],
      );
      check(
        'another session header',
        await _probe(api, viewer, handle: other.handle),
        [a, a, a, u, u, u, a, a],
      );

      // Further api processes of this install share its console origin
      // and serve no web port of their own.
      final sameInstall = {
        'SERVERPOD_ALLOWED_ORIGINS': consoleOrigin(api),
        'CORRELIA_TEST_WEB_SERVER': 'off',
      };
      final failing = await p.startAccess(
        overrides: {...sameInstall, 'CORRELIA_TEST_ACCESS_LOOKUP': 'fail'},
      );
      check(
        'lookup failing',
        await _probe(failing, viewer, origin: consoleOrigin(api)),
        [a, na, na, na, na, na, a, a],
      );

      final noFiles = await p.startAccess(
        overrides: {
          ...sameInstall,
          'CORRELIA_INCIDENT_OPERATOR_CREDENTIALS_FILE': '',
          'CORRELIA_DEAD_LETTER_CREDENTIALS_FILE': '',
        },
      );
      final machineless = await _probe(
        noFiles,
        viewer,
        bearerAll: alphaToken,
        origin: consoleOrigin(api),
      );
      for (final rule in [_Rule.personOrIncident, _Rule.deadLetter]) {
        if (machineless[rule] != od) {
          mismatches.add(
            'no files ${_representatives[rule]}: '
            '${machineless[rule]}',
          );
        }
      }
      check(
        'no files, person',
        await _probe(noFiles, viewer, origin: consoleOrigin(api)),
        [a, a, a, a, f, f, od, a],
      );

      final path = '${p.environment['TEST_GATE_PATH']}-unready';
      final gate = File(path).openSync(mode: FileMode.write);
      await gate.lock();
      try {
        final unready = await p.startAccess(
          wait: false,
          webServer: false,
          overrides: {'CORRELIA_TEST_SUBSYSTEM_START_GATE': path},
        );
        await unready.waitForOutput(
          RegExp('test subsystem start gate: waiting'),
          timeout: null,
        );
        check(
          'before startup',
          await _probe(unready, viewer),
          [na, na, na, na, na, na, od, _Answer.consoleDenied],
        );
      } finally {
        await gate.unlock();
        await gate.close();
      }

      final worker = await p.startAccess(role: 'worker');
      final open = await openAccessStream(
        worker,
        'alertConsole',
        'wakeUps',
        {'expectedSession': viewer.handle},
        cookie: sessionCookie(viewer),
        origin: consoleOrigin(worker),
      );
      expect(open.response, OpenMethodStreamResponseType.endpointNotFound);
      await open.close();
      expect(mismatches, isEmpty);

      // A signed-out call and a call naming another session look the same.
      await pg.execute(
        Sql.named(
          'UPDATE person_session SET "endedAt"=now(), "endReason"=@r '
          'WHERE id=@id',
        ),
        parameters: {'r': 'signedOut', 'id': viewer.sessionId},
      );
      final ended = await accessRpc(
        api,
        'alertConsole',
        'snapshot',
        const {},
        origin: consoleOrigin(api),
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      final changed = await accessRpc(
        api,
        'alertConsole',
        'snapshot',
        const {},
        origin: consoleOrigin(api),
        cookie: sessionCookie(other),
        handle: viewer.handle,
      );
      expect([ended.status, ended.body], [401, '']);
      expect([changed.status, changed.body], [401, '']);
      await api.waitForOutput(
        RegExp(r'access refused: alertConsole\.snapshot reason=signed_out'),
      );
      await api.waitForOutput(
        RegExp(
          r'access refused: alertConsole\.snapshot reason=session_changed',
        ),
      );
    }),
  );

  test(
    'MA2 a new method without an entry is refused',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess(
        overrides: const {'CORRELIA_TEST_UNLISTED_METHODS': '1'},
      );
      final pg = await p.connect();
      _installation = await installationIdOf(pg);
      await pg.execute('CREATE TABLE access_probe_marker(name text)');
      final admin = await seedPerson(pg, 'admin');
      for (final (label, person, bearer) in [
        ('no session', null, null),
        ('admin', admin, null),
        ('incident machine', null, alphaToken),
      ]) {
        final reply = await accessRpc(
          api,
          'accessProbe',
          'unlisted',
          const {},
          origin: consoleOrigin(api),
          cookie: person == null ? null : sessionCookie(person),
          handle: person?.handle,
          bearer: bearer,
        );
        expect([reply.status, reply.body], [403, ''], reason: label);
        final open = await openAccessStream(
          api,
          'accessProbe',
          'unlistedStream',
          const {},
          cookie: person == null ? null : sessionCookie(person),
          origin: consoleOrigin(api),
          bearer: bearer,
        );
        expect(
          open.response,
          OpenMethodStreamResponseType.authorizationDeclined,
          reason: label,
        );
        await open.close();
      }
      expect(await countRows(pg, 'access_probe_marker'), 0);
    }),
  );

  test(
    'MA2b a method without an entry before startup and on a worker',
    () => withOperatorProcess((p) async {
      const unlisted = {'CORRELIA_TEST_UNLISTED_METHODS': '1'};
      final api = await p.startAccess(overrides: unlisted);
      final worker = await p.startAccess(role: 'worker', overrides: unlisted);
      final pg = await p.connect();
      _installation = await installationIdOf(pg);
      await pg.execute('CREATE TABLE access_probe_marker(name text)');
      final admin = await seedPerson(pg, 'admin');

      Future<AccessReply> probe(
        ChildServer child, {
        String endpoint = 'accessProbe',
        String method = 'unlisted',
        SeededPerson? person,
        List<String>? authorization,
      }) => accessRpc(
        child,
        endpoint,
        method,
        const {},
        origin: consoleOrigin(child),
        cookie: person == null ? null : sessionCookie(person),
        handle: person?.handle,
        authorization: authorization,
      );

      final path = '${p.environment['TEST_GATE_PATH']}-unready';
      final gate = File(path).openSync(mode: FileMode.write);
      await gate.lock();
      try {
        final unready = await p.startAccess(
          wait: false,
          webServer: false,
          overrides: {
            ...unlisted,
            'CORRELIA_TEST_SUBSYSTEM_START_GATE': path,
          },
        );
        await unready.waitForOutput(
          RegExp('test subsystem start gate: waiting'),
          timeout: null,
        );
        final early = await probe(unready, person: admin);
        expect([early.status, early.body], [503, '']);
      } finally {
        await gate.unlock();
        await gate.close();
      }
      final onWorker = await probe(worker, person: admin);
      expect([onWorker.status, onWorker.body], [404, '']);
      final malformed = await probe(
        api,
        authorization: const ['Bearer not a token'],
      );
      expect([malformed.status, malformed.body], [403, '']);

      final filtered = await probe(
        api,
        endpoint: 'incidentOperator',
        method: 'unlistedProbe',
        authorization: const ['Bearer not a token'],
      );
      expect(filtered.status, 400);
      expect(accessErrorCode(filtered), 'operator_access_denied');
      for (final authorization in [
        ['Bearer $alphaToken'],
        null,
      ]) {
        final reply = await probe(
          api,
          endpoint: 'incidentOperator',
          method: 'unlistedProbe',
          authorization: authorization,
        );
        expect([reply.status, reply.body], [403, '']);
      }
      expect(await countRows(pg, 'access_probe_marker'), 0);
    }),
  );

  test(
    'MA15 a rule is met or not',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      _installation = await installationIdOf(pg);
      final callers = {
        'viewer': await seedPerson(pg, 'viewer'),
        'operator': await seedPerson(pg, 'operator'),
        'admin': await seedPerson(pg, 'admin'),
        'incident': null,
      };
      final allowed = <String, List<String>>{};
      for (final method in [
        'alertConsole.snapshot',
        'people.list',
        'incidentOperator.listNotes',
      ]) {
        final [endpoint, name] = method.split('.');
        for (final MapEntry(key: label, value: person) in callers.entries) {
          final reply = await accessRpc(
            api,
            endpoint,
            name,
            _arguments(method),
            origin: consoleOrigin(api),
            cookie: person == null ? null : sessionCookie(person),
            handle: person?.handle,
            bearer: person == null ? alphaToken : null,
          );
          if (reply.stage == 'method') (allowed[method] ??= []).add(label);
        }
      }
      expect(allowed, {
        'alertConsole.snapshot': ['viewer', 'operator', 'admin'],
        'people.list': ['admin'],
        'incidentOperator.listNotes': ['operator', 'admin', 'incident'],
      });
    }),
  );

  test(
    'MA16 the existing reads need a viewer',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      _installation = await installationIdOf(pg);
      final viewer = await seedPerson(pg, 'viewer');
      for (final method in [
        'alertConsole.snapshot',
        'incidentConsole.snapshot',
        'icinga2Stream.status',
      ]) {
        final [endpoint, name] = method.split('.');
        final anonymous = await accessRpc(
          api,
          endpoint,
          name,
          _arguments(method),
          origin: consoleOrigin(api),
        );
        expect([anonymous.status, anonymous.body], [401, ''], reason: method);
        final read = await accessRpc(
          api,
          endpoint,
          name,
          _arguments(method),
          origin: consoleOrigin(api),
          cookie: sessionCookie(viewer),
          handle: viewer.handle,
        );
        expect(read.stage, 'method', reason: method);
        expect(read.status, 200, reason: method);
      }
    }),
  );

  test(
    'MA17 sign-in needs no session and people need an admin',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      _installation = await installationIdOf(pg);
      final operator = await seedPerson(pg, 'operator');
      final origin = consoleOrigin(api);
      final code = await accessRpc(api, 'signIn', 'requestCode', const {
        'address': 'nobody@example.test',
      }, origin: origin);
      // This run has no sign-in mail setting, so the usual answer is
      // `mail_not_configured`, given by the method itself.
      expect(code.stage, 'method');
      expect(
        [code.status, accessErrorCode(code)],
        [400, 'mail_not_configured'],
      );
      final anonymous = await accessRpc(
        api,
        'people',
        'list',
        const {'limit': 1},
        origin: origin,
      );
      expect([anonymous.status, anonymous.body], [401, '']);
      final asOperator = await accessRpc(
        api,
        'people',
        'list',
        const {'limit': 1},
        origin: origin,
        cookie: sessionCookie(operator),
        handle: operator.handle,
      );
      expect([asOperator.status, asOperator.body], [403, '']);
    }),
  );

  test(
    'MA5 a check that refuses everything',
    () => withOperatorProcess((p) async {
      final check = _checkFile(p)..writeAsStringSync('refuse');
      final api = await p.startAccess(
        overrides: {'CORRELIA_TEST_CHECK': check.path},
      );
      final generated = _generatedMethods();
      final pg = await p.connect();
      _installation = await installationIdOf(pg);
      final admin = await seedPerson(pg, 'admin');
      // A use is due, so a call the check let through would record one.
      await pg.execute(
        Sql.named(
          'UPDATE person_session SET "lastUsedAt"="lastUsedAt"-interval '
          "'10 minutes' WHERE id=@id",
        ),
        parameters: {'id': admin.sessionId},
      );
      final incident = await operatorIncident(pg);
      final origin = consoleOrigin(api);
      Map<String, Object?> arguments(String method) => switch (method) {
        'incidentOperator.acknowledge' => actionArgs(incident, 1, 1),
        'incidentOperator.addNote' => {
          ...actionArgs(incident, 1, 2),
          'body': 'n',
        },
        'incidentOperator.listNotes' ||
        'incidentConsole.members' => {'incidentId': '$incident'},
        _ => _arguments(method),
      };
      Future<AccessReply> call(String method, _Caller caller) {
        final [endpoint, name] = method.split('.');
        final person = caller == _Caller.admin;
        return accessRpc(
          api,
          endpoint,
          name,
          arguments(method),
          cookie: person ? sessionCookie(admin) : null,
          origin: person ? origin : null,
          handle: person ? admin.handle : null,
          bearer: switch (caller) {
            _Caller.incident => alphaToken,
            _Caller.deadLetter => operatorToken,
            _ => null,
          },
        );
      }

      final before = await _world(pg);
      expect(
        before.keys,
        containsAll(['alerts', 'incidents', 'person', 'person_session']),
      );
      final answers = <String>[];
      var calls = 0;
      for (final MapEntry(key: method, value: rule) in _fixture.entries) {
        if (rule == _Rule.public || rule == _Rule.signOut) continue;
        if (generated[method] ?? false) {
          final [endpoint, name] = method.split('.');
          final open = await openAccessStream(
            api,
            endpoint,
            name,
            {'expectedSession': admin.handle},
            cookie: sessionCookie(admin),
            origin: origin,
          );
          await open.close();
          calls++;
          answers.add('$method admin ${open.response?.name}');
          continue;
        }
        final callers = switch (rule) {
          _Rule.deadLetter => [_Caller.deadLetter],
          _Rule.personOrIncident => [_Caller.admin, _Caller.incident],
          _Rule.local => [_Caller.none],
          _ => [_Caller.admin],
        };
        for (final caller in callers) {
          final reply = await call(method, caller);
          calls++;
          answers.add('$method ${caller.name} ${_classifyOrNull(reply)}');
        }
      }
      expect(calls, greaterThan(30));
      final refused = answers
          .where(
            (a) =>
                !a.endsWith(' _Answer.forbidden') &&
                !a.endsWith(' _Answer.operatorDenied') &&
                !a.endsWith(' _Answer.consoleDenied') &&
                !a.endsWith(' authorizationDeclined'),
          )
          .toList();
      expect(refused, isEmpty, reason: 'every call is refused');
      expect(await _world(pg), before);

      // Control: with the rules back, the same acknowledgement and a
      // session read change what the refusals left alone.
      check.deleteSync();
      expect(
        (await call('incidentOperator.acknowledge', _Caller.admin)).stage,
        'method',
      );
      final after = await _world(pg);
      expect(after['incidents'], isNot(before['incidents']));
      expect(after['person_session'], isNot(before['person_session']));
    }),
  );

  test(
    'MA5b a check that allows nothing in scope',
    () => withOperatorProcess((p) async {
      final check = _checkFile(p);
      final api = await p.startAccess(
        overrides: {'CORRELIA_TEST_CHECK': check.path},
      );
      // The worker turns the posted alert into a row the readers show.
      await p.startAccess(
        role: 'worker',
        overrides: {'CORRELIA_TEST_CHECK': check.path},
      );
      final pg = await p.connect();
      _installation = await installationIdOf(pg);
      final admin = await seedPerson(pg, 'admin');
      final a = await operatorIncident(pg);
      final b = await operatorIncident(pg, group: 'b');
      // Crossed, so the console shows them.
      await pg.execute(
        'UPDATE incidents SET crossed_version=1, crossed_seconds=0, '
        'crossed_nanos=0',
      );
      final origin = consoleOrigin(api);
      Future<AccessReply> call(
        String method,
        Map<String, Object?> args, {
        bool machine = false,
      }) {
        final [endpoint, name] = method.split('.');
        return accessRpc(
          api,
          endpoint,
          name,
          args,
          cookie: machine ? null : sessionCookie(admin),
          origin: machine ? null : origin,
          handle: machine ? null : admin.handle,
          bearer: switch (method) {
            'deadLetter.list' => operatorToken,
            _ when machine => alphaToken,
            _ => null,
          },
        );
      }

      // Under the rules the readers see the data.
      await postAlert(api, 'ma5b');
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while ((_body(await call('alertConsole.snapshot', const {}))['alerts']!
              as List)
          .isEmpty) {
        if (DateTime.now().isAfter(deadline)) fail('no alert became visible');
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final shown = _body(await call('incidentConsole.snapshot', const {}));
      expect(shown['rows'], isNotEmpty);
      const unscoped = {
        'people.list': {'limit': 10},
        'sessions.listMine': <String, Object?>{},
        'deadLetter.list': {
          'filter': {'kind': 'raw'},
          'limit': 10,
        },
      };
      final plain = {
        for (final MapEntry(:key, :value) in unscoped.entries)
          key: _answer(await call(key, value)),
      };

      check.writeAsStringSync('none');
      final before = await _world(pg);
      final alerts = _body(await call('alertConsole.snapshot', const {}));
      expect([alerts['alerts'], alerts['omittedCount']], [isEmpty, 0]);
      final alertPage = _body(
        await call('alertConsole.feed', {
          'cursor': alerts['cursor'],
          'limit': 100,
        }),
      );
      expect(
        [
          alertPage['entries'],
          alertPage['alerts'],
          alertPage['more'],
          alertPage['heldBack'],
        ],
        [isEmpty, isEmpty, false, false],
      );
      Matcher emptyWindow() => allOf(
        containsPair('rows', isEmpty),
        containsPair('openTotal', 0),
        containsPair('endedTotal', 0),
        containsPair('hiddenOpen', 0),
        containsPair('hiddenResolved', 0),
        containsPair('hasRules', shown['hasRules']),
      );
      final incidents = _body(await call('incidentConsole.snapshot', const {}));
      expect(incidents, emptyWindow());
      final incidentPage = _body(
        await call('incidentConsole.feed', {
          'cursor': incidents['cursor'],
          'limit': 100,
        }),
      );
      expect(incidentPage['window'], emptyWindow());
      expect(
        [
          incidentPage['entries'],
          incidentPage['updates'],
          incidentPage['more'],
          incidentPage['heldBack'],
        ],
        [isEmpty, isEmpty, false, false],
      );

      final named = <String, Map<String, Object?>>{
        'incidentConsole.members': {'incidentId': '$a'},
        'incidentConsole.refresh': {
          'incidentId': '$a',
          'alertIds': <String>[],
          'includeRelated': true,
        },
        'incidentOperator.listNotes': {'incidentId': '$a'},
        'incidentOperator.acknowledge': actionArgs(a, 1, 11),
        'incidentOperator.unacknowledge': actionArgs(a, 1, 12),
        'incidentOperator.close': actionArgs(a, 1, 13),
        'incidentOperator.merge': {
          ...actionArgs(a, 1, 14),
          'targetIncidentId': '$b',
          'targetExpectedVersion': '1',
        },
        'incidentOperator.split': {...actionArgs(a, 1, 15), 'alertId': '1'},
        'incidentOperator.link': {
          ...actionArgs(a, 1, 16),
          'relatedIncidentId': '$b',
          'relatedExpectedVersion': '1',
        },
        'incidentOperator.addNote': {...actionArgs(a, 1, 17), 'body': 'n'},
      };
      final answers = <String>[];
      for (final MapEntry(key: method, value: args) in named.entries) {
        answers.add(
          '$method admin ${accessErrorCode(await call(method, args))}',
        );
        if (method.startsWith('incidentOperator.')) {
          answers.add(
            '$method machine '
            '${accessErrorCode(await call(method, args, machine: true))}',
          );
        }
      }
      expect(answers, hasLength(18));
      expect(
        answers.where((a) => !a.endsWith(' not_found')),
        isEmpty,
        reason: answers.join('\n'),
      );
      expect(await _world(pg), before);
      for (final MapEntry(:key, :value) in unscoped.entries) {
        expect(_answer(await call(key, value)), plain[key], reason: key);
      }
    }),
  );
}
