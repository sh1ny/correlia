@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart' show IncidentActionResult;
import 'package:correlia_server/src/access/access_grant.dart';
import 'package:correlia_server/src/incident/incident_operator_repository.dart'
    show OperatorReceiptPath;
import 'package:correlia_server/src/incident/incident_writer.dart'
    show IncidentOperatorPhase;
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_pipeline.dart';
import '../support/incident_operator_process.dart';
import '../support/operator_scope.dart';
import '../support/person_access.dart';
import '../support/queue_operator.dart';

Future<Map<String, Object?>> _success(Future<OperatorWireReply> call) async {
  final response = await call;
  expect(response.status, 200, reason: response.body);
  return jsonDecode(response.body) as Map<String, Object?>;
}

Future<void> _refused(Future<OperatorWireReply> call, String code) async {
  final response = await call;
  expect(response.status, isNot(200), reason: response.body);
  expect(operatorError(response), code);
}

Future<List<List<Object?>>> _effects(Connection pg) async =>
    (await pg.execute('''
  SELECT entity_version,change_kind,actor_ref,occurred_at,related_incident_id
  FROM activity WHERE entity_kind='incident' ORDER BY id
''')).map((row) => row.toList()).toList();

Future<int> _count(Connection pg, String table) async =>
    (await pg.execute('SELECT count(*) FROM $table')).single[0] as int;

/// What the operator tests compare before and after a refused call.
Future<List<Object?>> _state(Connection pg) async => [
  (await pg.execute(
    'SELECT id,version,status,owner_ref FROM incidents ORDER BY id',
  )).map((row) => row.toList()).toList(),
  (await pg.execute(
    'SELECT actor_ref,request_id::text,result::text '
    'FROM incident_operator_requests ORDER BY actor_ref,request_id',
  )).map((row) => row.toList()).toList(),
  await _effects(pg),
  await _count(pg, 'incident_notes'),
  (await pg.execute(
    'SELECT id,"endedAt" FROM person_session ORDER BY id',
  )).map((row) => row.toList()).toList(),
];

/// An incident operator call as [person], with the console's cookie, origin
/// and session handle; [authorization] adds raw `Authorization` values.
Future<AccessReply> _asPerson(
  ChildServer child,
  SeededPerson person,
  String method,
  Map<String, Object?> arguments, {
  String? origin,
  List<String>? authorization,
}) => accessRpc(
  child,
  'incidentOperator',
  method,
  arguments,
  cookie: sessionCookie(person),
  origin: origin ?? consoleOrigin(child),
  handle: person.handle,
  authorization: authorization,
);

Map<String, Object?> _json(AccessReply reply) {
  expect(reply.status, 200, reason: reply.body);
  return jsonDecode(reply.body) as Map<String, Object?>;
}

/// Marks [id] crossed, so the console reader lists it.
Future<void> _crossed(Connection pg, int id) => pg.execute(
  Sql.named('''
    UPDATE incidents SET crossed_version=version,crossed_seconds=opened_seconds,
      crossed_nanos=0 WHERE id=@id
  '''),
  parameters: {'id': id},
);

void main() {
  test(
    'Access is denied before incident lookup',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final operator = await seedPerson(pg, 'operator');
      final worker = await p.start(role: 'worker');
      final disabled = await p.start(
        enabled: false,
        webServer: false,
        overrides: accessEnvironment,
      );
      final path = '${p.environment['TEST_GATE_PATH']}-unready';
      final gate = File(path).openSync(mode: FileMode.write);
      await gate.lock();
      try {
        final unready = await p.start(
          wait: false,
          webServer: false,
          overrides: {
            ...accessEnvironment,
            'CORRELIA_TEST_SUBSYSTEM_START_GATE': path,
          },
        );
        await unready.waitForOutput(
          RegExp('test subsystem start gate: waiting'),
          timeout: null,
        );
        // Without a credential or a session the call takes the person path:
        // HTTP 401 with no body, as any signed-out person call (D19).
        for (final incident in ['$id', '99999']) {
          final missing = await operatorRpc(api, 'acknowledge', {
            ...actionArgs(id, 1, 1),
            'incidentId': incident,
          });
          expect(missing.status, 401, reason: incident);
          expect(missing.body, isEmpty, reason: incident);
        }
        final origin = consoleOrigin(api);
        for (final (server, token, second) in [
          (api, operatorToken, null),
          (api, 'bad', null),
          (api, alphaToken, bravoToken),
          (worker, alphaToken, null),
          (disabled, alphaToken, null),
          (unready, alphaToken, null),
        ]) {
          for (final incident in ['$id', '99999']) {
            final args = {...actionArgs(id, 1, 1), 'incidentId': incident};
            final reason = '${server.apiPort} $token $incident';
            await _refused(
              operatorRpc(
                server,
                'acknowledge',
                args,
                token: token,
                secondToken: second,
              ),
              'operator_access_denied',
            );
            // A valid operator's session beside the header changes nothing:
            // a request with `Authorization` is judged only as a machine.
            final withSession = await _asPerson(
              server,
              operator,
              'acknowledge',
              args,
              origin: origin,
              authorization: [
                'Bearer $token',
                if (second != null) 'Bearer $second',
              ],
            );
            expect(withSession.status, isNot(200), reason: reason);
            expect(
              accessErrorCode(withSession),
              'operator_access_denied',
              reason: reason,
            );
          }
        }
        await _refused(
          operatorRpc(
            api,
            'status',
            {},
            endpoint: 'deadLetter',
            token: alphaToken,
          ),
          'operator_access_denied',
        );
      } finally {
        await gate.close();
      }
      expect(await _effects(pg), isEmpty);
      expect(await _count(pg, 'incident_operator_requests'), 0);
      expect(await _count(pg, 'outbox'), 0);
      expect(await sessionStateOf(pg, operator.sessionId), 'live');
    }),
  );

  test(
    'Bad credential configuration fails closed',
    () => withOperatorProcess((p) async {
      const canary = 'sensitive-not-a-digest';
      final digest = '2' * 64;
      for (final (bad, mode) in [
        ('{"alpha":"$canary"}', '600'),
        ('{"alpha":"$digest"}', '644'),
        ('{"alpha":"$digest"}${' ' * 4097}', '600'),
        ('{"alpha":"$digest","alpha":"${'8' * 64}"}', '600'),
        (
          await File(
            p.environment['CORRELIA_DEAD_LETTER_CREDENTIALS_FILE']!,
          ).readAsString(),
          '600',
        ),
      ]) {
        await p.credentials(bad, mode: mode);
        final child = await p.start(wait: false);
        expect(await child.exitCode, isNot(0));
        expect(child.output, contains('incident operator'));
        expect(child.output, isNot(contains('Ready to serve')));
        expect(child.output, isNot(contains(canary)));
        expect(child.output, isNot(contains(digest)));
      }
    }),
  );

  test(
    'IO1 a signed-in operator acts as themselves',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final mine = await operatorIncident(pg, group: 'mine');
      final theirs = await operatorIncident(pg, group: 'theirs');
      await _crossed(pg, mine);
      await _crossed(pg, theirs);
      final ana = await seedPerson(pg, 'operator');
      final reference = 'person:${ana.personId}';

      expect(
        _json(
          await _asPerson(api, ana, 'acknowledge', {
            ...actionArgs(mine, 1, 1),
            'actor': 'forged',
          }),
        ),
        containsPair('version', '2'),
      );
      final note = _json(
        await _asPerson(api, ana, 'addNote', {
          ...actionArgs(mine, 2, 2),
          'body': 'seen by ana',
        }),
      );
      expect(note['noteId'], '3');
      final notes = _json(
        await _asPerson(api, ana, 'listNotes', {'incidentId': '$mine'}),
      )['notes'];
      expect(
        [
          for (final n
              in (notes! as List<Object?>).cast<Map<String, Object?>>())
            (n['body'], n['actor']),
        ],
        [('seen by ana', reference)],
      );
      await _success(_action(api, 'acknowledge', theirs, 1, 3));

      expect(
        (await pg.execute(
          'SELECT id,owner_ref FROM incidents ORDER BY id',
        )).map((row) => row.toList()),
        [
          [mine, reference],
          [theirs, 'alpha'],
        ],
      );
      expect(
        (await _effects(pg)).map((row) => (row[1], row[2])),
        [
          ('acknowledged', reference),
          ('note_added', reference),
          ('acknowledged', 'alpha'),
        ],
      );

      // The console labels each owner with its kind (D13).
      final snapshot = _json(
        await accessRpc(
          api,
          'incidentConsole',
          'snapshot',
          const {},
          cookie: sessionCookie(ana),
          origin: consoleOrigin(api),
          handle: ana.handle,
        ),
      );
      final owners = {
        for (final row
            in (snapshot['rows']! as List<Object?>)
                .cast<Map<String, Object?>>())
          row['id']: {
            for (final field in ['kind', 'label', 'removed'])
              field: (row['owner']! as Map<String, Object?>)[field],
          },
      };
      expect(owners, {
        '$mine': {'kind': 'person', 'label': ana.email, 'removed': false},
        '$theirs': {'kind': 'machine', 'label': 'alpha', 'removed': false},
      });
      expect(snapshot.toString(), isNot(contains('person:')));
    }),
  );

  test(
    'IO2 a signed-in viewer is refused',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final viewer = await seedPerson(pg, 'viewer');
      final before = await _state(pg);
      final answers = <(int, String)>{};
      for (final incident in ['$id', '99999']) {
        for (final (method, args) in [
          ('acknowledge', actionArgs(id, 1, 1)),
          ('addNote', {...actionArgs(id, 1, 2), 'body': 'viewer text'}),
          ('listNotes', <String, Object?>{}),
        ]) {
          final reply = await _asPerson(api, viewer, method, {
            ...args,
            'incidentId': incident,
          });
          answers.add((reply.status, reply.body));
        }
      }
      // Every call answers forbidden in the same way, existing or not.
      expect(answers, {(403, '')});
      final after = await _state(pg);
      expect(after.sublist(0, 4), before.sublist(0, 4));
      expect(await sessionStateOf(pg, viewer.sessionId), 'live');
    }),
  );

  test(
    'Note paging and denied reads',
    () => withOperatorProcess((p) async {
      final child = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg, state: 'resolved');
      final ana = await seedPerson(pg, 'operator');
      for (var n = 1; n <= 3; n++) {
        final args = {...actionArgs(id, n, n), 'body': 'private-$n'};
        if (n == 2) {
          _json(await _asPerson(child, ana, 'addNote', args));
        } else {
          await _success(
            operatorRpc(
              child,
              'addNote',
              args,
              token: n == 3 ? bravoToken : alphaToken,
            ),
          );
        }
      }
      final notes = <Map<String, Object?>>[];
      String? cursor;
      do {
        final page = _json(
          await _asPerson(child, ana, 'listNotes', {
            'incidentId': '$id',
            'limit': 1,
            'afterVersion': ?cursor,
          }),
        );
        notes.addAll(
          (page['notes'] as List<Object?>).cast<Map<String, Object?>>(),
        );
        cursor = page['nextVersion'] as String?;
        expect(notes.length, lessThanOrEqualTo(3));
      } while (cursor != null);
      expect(notes.map((n) => (n['version'], n['body'], n['actor'])), [
        ('2', 'private-1', 'alpha'),
        ('3', 'private-2', 'person:${ana.personId}'),
        ('4', 'private-3', 'bravo'),
      ]);
      final viewer = await seedPerson(pg, 'viewer');
      final forbidden = await _asPerson(child, viewer, 'listNotes', {
        'incidentId': '$id',
      });
      expect((forbidden.status, forbidden.body), (403, ''));
      final signedOut = await operatorRpc(child, 'listNotes', {
        'incidentId': '$id',
      });
      expect((signedOut.status, signedOut.body), (401, ''));
      final denied = await operatorRpc(child, 'listNotes', {
        'incidentId': '$id',
      }, token: operatorToken);
      expect(denied.body, isNot(contains('private-')));
      expect(operatorError(denied), 'operator_access_denied');
      final logs = (await pg.execute('''
      SELECT row_to_json(s)::text FROM serverpod_session_log s
      UNION ALL SELECT row_to_json(l)::text FROM serverpod_log l
      UNION ALL SELECT row_to_json(q)::text FROM serverpod_query_log q
    ''')).map((row) => row[0]).join('\n');
      expect('$logs\n${child.output}', isNot(contains('private-')));
      expect(await _count(pg, 'outbox'), 0);
    }),
  );

  test(
    "IO3 a person's request keys are their own",
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final ana = await seedPerson(pg, 'operator');
      // The same request UUID for different actions by a person and a machine.
      final acknowledged = _json(
        await _asPerson(api, ana, 'acknowledge', actionArgs(id, 1, 7)),
      );
      final noted = await _success(
        _action(api, 'addNote', id, 2, 7, body: 'machine note'),
      );
      expect(acknowledged, containsPair('version', '2'));
      expect(acknowledged['noteId'], isNull);
      expect(noted, containsPair('noteId', '3'));
      // Each resend replays its own result, never the other's.
      expect(
        _json(await _asPerson(api, ana, 'acknowledge', actionArgs(id, 1, 7))),
        acknowledged,
      );
      expect(
        await _success(_action(api, 'addNote', id, 2, 7, body: 'machine note')),
        noted,
      );
      expect(
        (await pg.execute(
          'SELECT actor_ref FROM incident_operator_requests ORDER BY actor_ref',
        )).map((row) => row[0]),
        ['alpha', 'person:${ana.personId}'],
      );
      expect((await _effects(pg)).map((row) => row[1]), [
        'acknowledged',
        'note_added',
      ]);
    }),
  );

  test(
    "IO4 a stored result outside the caller's scope",
    () => withOperatorProcess((p) async {
      final narrow = File('${p.environment['TEST_GATE_PATH']}-scope-none');
      if (narrow.existsSync()) narrow.deleteSync();
      addTearDown(() {
        if (narrow.existsSync()) narrow.deleteSync();
      });
      final api = await p.startAccess(
        overrides: {'CORRELIA_TEST_CHECK': narrow.path},
      );
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final ana = await seedPerson(pg, 'operator');
      final stored = _json(
        await _asPerson(api, ana, 'acknowledge', actionArgs(id, 1, 1)),
      );
      expect(stored, containsPair('version', '2'));

      narrow.writeAsStringSync('none');
      final before = await _state(pg);
      for (final args in [actionArgs(id, 1, 1), actionArgs(id, 2, 1)]) {
        final reply = await _asPerson(api, ana, 'acknowledge', args);
        expect(accessErrorCode(reply), 'not_found', reason: '$args');
        expect(reply.body, isNot(contains('"version"')));
        expect(reply.body, isNot(contains('$id')));
      }
      final notes = await _asPerson(api, ana, 'listNotes', {
        'incidentId': '$id',
      });
      expect(accessErrorCode(notes), 'not_found');
      final after = await _state(pg);
      expect(after.sublist(0, 4), before.sublist(0, 4));
      expect(await sessionStateOf(pg, ana.sessionId), 'live');

      // With the scope all again, the same key replays its result.
      narrow.deleteSync();
      expect(
        _json(await _asPerson(api, ana, 'acknowledge', actionArgs(id, 1, 1))),
        stored,
      );
    }),
  );

  test('IO4b each side of a merge or link', () async {
    final f = await scopeIncidents();
    final [a, b, c, d] = await f.ids();
    final merge = {
      ...await f.request(a, 1),
      'targetIncidentId': '$b',
      'targetExpectedVersion': '${await f.version(b)}',
    };
    final link = {
      ...await f.request(c, 2),
      'relatedIncidentId': '$d',
      'relatedExpectedVersion': '${await f.version(d)}',
    };
    final merged = await f.action('merge', merge);
    final linked = await f.action('link', link);
    final ledger = await f.ledger();
    final receipts = await receiptRows(f);
    for (final held in [a, b, c, d]) {
      AccessGrant.fallbackForTest = Covering((id) => id == held);
      for (final (name, args) in [('merge', merge), ('link', link)]) {
        await expectLater(
          f.action(name, args),
          operatorRefuses('not_found'),
          reason: '$name with only $held',
        );
      }
    }
    expect(await f.ledger(), ledger);
    expect(await receiptRows(f), receipts);
    // Control: a scope that holds both sides replays each result.
    AccessGrant.fallbackForTest = Covering((_) => true);
    expect((await f.action('merge', merge)).toJson(), merged.toJson());
    expect((await f.action('link', link)).toJson(), linked.toJson());
  });

  test('IO4c each direction of a split', () async {
    final f = await scopeIncidents();
    final [s, ..._] = await f.ids();
    final split = {
      ...await f.request(s, 1),
      'alertId': '${(await alertsOf(f, s)).first}',
    };
    final result = await f.action('split', split);
    final n = int.parse(result.relatedIncidentId!);
    final ledger = await f.ledger();
    final paths = tracePaths(f);
    for (final (held, reached) in [
      // S covered: its stored result names N, found at the receipt lookup.
      (s, [OperatorReceiptPath.lookup]),
      // N only: the input S is refused before any receipt lookup.
      (n, <OperatorReceiptPath>[]),
    ]) {
      paths.clear();
      AccessGrant.fallbackForTest = Covering((id) => id == held);
      await expectLater(
        f.action('split', split),
        operatorRefuses('not_found'),
        reason: 'only $held',
      );
      expect(paths, reached, reason: 'only $held');
    }
    expect(await f.ledger(), ledger);
    AccessGrant.fallbackForTest = Covering((id) => id == s || id == n);
    expect((await f.action('split', split)).toJson(), result.toJson());
  });

  test('IO4d a resend at the storage limit', () async {
    final f = await scopeIncidents(members: 5);
    final [s, ..._] = await f.ids();
    var instant = 3;
    var serial = 0;
    for (final (onlyS, same) in [
      (true, true),
      (true, false),
      (false, true),
      (false, false),
    ]) {
      final reason = onlyS ? 'S only' : 'S and N';
      final key = ++serial;
      final [first, second, ...] = await alertsOf(f, s);
      final writer = {...await f.request(s, key), 'alertId': '$first'};
      final operator = {...writer, if (!same) 'alertId': '$second'};
      IncidentActionResult? committed;
      var writerRan = false;
      final paths = tracePaths(f, (path) async {
        // The independent writer commits once the operator's first lookup
        // missed, before its sample and second lookup.
        if (path != OperatorReceiptPath.sample || writerRan) return;
        writerRan = true;
        final scope = AccessGrant.fallbackForTest;
        AccessGrant.fallbackForTest = null;
        await storageOff(f);
        committed = await f.action('split', writer);
        await storageFull(f, ++instant);
        AccessGrant.fallbackForTest = scope;
      });
      await storageFull(f, ++instant);
      // N is not known before the writer commits: S only, or every id.
      AccessGrant.fallbackForTest = Covering(
        (id) => onlyS ? id == s : true,
      );
      final call = f.action('split', operator);
      if (onlyS) {
        await expectLater(call, operatorRefuses('not_found'), reason: reason);
      } else if (same) {
        expect(
          (await call).toJson(),
          committed!.toJson(),
          reason: reason,
        );
      } else {
        await expectLater(
          call,
          operatorRefuses('idempotency_conflict'),
          reason: reason,
        );
      }
      expect(writerRan, isTrue, reason: reason);
      // The operator's own path: lookup, sample, then the second lookup
      // that found the writer's receipt; the writer's calls sit between.
      expect(paths.first, OperatorReceiptPath.lookup, reason: reason);
      expect(paths.last, OperatorReceiptPath.relookup, reason: reason);
      expect(
        paths.where((p) => p == OperatorReceiptPath.relookup),
        hasLength(1),
        reason: reason,
      );
      f.runtime.receiptProbeForTest = null;
      await storageOff(f);
    }
  });

  test('IO4f an uncovered input under storage pressure', () async {
    final f = await scopeIncidents();
    final [a, b, c, d] = await f.ids();
    Future<Map<String, Object?>> merge(int key) async => {
      ...await f.request(a, key),
      'targetIncidentId': '$b',
      'targetExpectedVersion': '${await f.version(b)}',
    };
    Future<Map<String, Object?>> link(int key) async => {
      ...await f.request(c, key),
      'relatedIncidentId': '$d',
      'relatedExpectedVersion': '${await f.version(d)}',
    };
    Future<Map<String, Object?>> note(int key) async => {
      ...await f.request(d, key),
      'body': 'private',
    };
    // Committed receipts for keys 1 to 3, before the budget fills.
    final committed = <(String, Map<String, Object?>, int)>[];
    for (final (name, build, left) in [
      ('merge', merge, b),
      ('link', link, d),
      ('addNote', note, d),
    ]) {
      final args = await build(committed.length + 1);
      await f.action(name, args);
      committed.add((name, args, left));
    }
    final fresh = [
      ('merge', await merge(4), b),
      ('link', await link(5), d),
      ('addNote', await note(6), d),
    ];
    await storageFull(f, 3);
    final ledger = await f.ledger();
    final receipts = await receiptRows(f);
    final paths = tracePaths(f);
    for (final (name, args, left) in [...committed, ...fresh]) {
      AccessGrant.fallbackForTest = Covering((id) => id != left);
      await expectLater(
        f.action(name, args),
        operatorRefuses('not_found'),
        reason: '$name ${args['requestId']}',
      );
    }
    // Neither a receipt lookup nor a storage sample ran.
    expect(paths, isEmpty);
    expect(await f.ledger(), ledger);
    expect(await receiptRows(f), receipts);
  });

  test('IO4e a conflict on two connections', () async {
    final f = await scopeIncidents(members: 5);
    final [s, ..._] = await f.ids();
    var serial = 0;
    for (final (onlyS, same) in [
      (true, true),
      (true, false),
      (false, true),
      (false, false),
    ]) {
      final reason = onlyS ? 'S only' : 'S and N';
      final key = ++serial;
      final [first, second, ...] = await alertsOf(f, s);
      final original = {...await f.request(s, key), 'alertId': '$first'};
      final duplicate = {...original, if (!same) 'alertId': '$second'};
      final reserved = Completer<void>();
      final release = Completer<void>();
      AccessGrant.fallbackForTest = null;
      f.runtime.incidentPhaseForTest = (phase, _) async {
        if (phase != IncidentOperatorPhase.discovered) return;
        f.runtime.incidentPhaseForTest = null;
        reserved.complete();
        await release.future;
      };
      final firstCall = f.action('split', original);
      await reserved.future;
      final paths = tracePaths(f);
      // N is not known before the first commits: S only, or every id.
      AccessGrant.fallbackForTest = Covering(
        (id) => onlyS ? id == s : true,
      );
      final dup = f.action('split', duplicate);
      dup.ignore();
      await insertWait(f);
      release.complete();
      final result = await firstCall;
      if (onlyS) {
        await expectLater(dup, operatorRefuses('not_found'));
      } else if (same) {
        expect((await dup).toJson(), result.toJson(), reason: reason);
      } else {
        await expectLater(dup, operatorRefuses('idempotency_conflict'));
      }
      expect(paths, contains(OperatorReceiptPath.insertConflict));
      expect(result.incidentId, '$s', reason: reason);
      f.runtime.receiptProbeForTest = null;
    }
  });
}

Future<OperatorWireReply> _action(
  ChildServer child,
  String method,
  int id,
  int version,
  int key, {
  String? body,
}) => operatorRpc(child, method, {
  ...actionArgs(id, version, key),
  'body': ?body,
}, token: alphaToken);
