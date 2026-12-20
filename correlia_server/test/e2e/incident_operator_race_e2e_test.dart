@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_server/src/console/incident_console_reader.dart'
    show actorLabels;
import 'package:correlia_server/src/console/incident_read_budget.dart'
    show IncidentReadSql;
import 'package:correlia_server/src/db/sql_tx.dart' show SqlRow;
import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';
import 'package:serverpod/serverpod.dart'
    show MethodStreamMessage, OpenMethodStreamResponseType;
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';

Future<Map<String, Object?>> _console(
  ChildServer child,
  SeededPerson viewer,
  String method,
  Map<String, Object?> arguments,
) async {
  final response = await accessRpc(
    child,
    'alertConsole',
    method,
    arguments,
    origin: consoleOrigin(child),
    cookie: sessionCookie(viewer),
    handle: viewer.handle,
  );
  expect(response.status, 200, reason: response.body);
  return jsonDecode(response.body) as Map<String, Object?>;
}

Future<void> _seedLaterEntry(Connection pg) => pg.execute('''
  INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
  VALUES (correlia_now(),'alert',90001,1,'opened','pipeline')
''');

Future<void> _visibleRollback(
  ChildServer child,
  SeededPerson viewer,
  Connection pg,
  String cursor,
) async {
  final client = personClient(child, viewer);
  final open = await openAccessStream(
    child,
    'alertConsole',
    'wakeUps',
    {'expectedSession': viewer.handle},
    origin: consoleOrigin(child),
    cookie: sessionCookie(viewer),
  );
  expect(open.response, OpenMethodStreamResponseType.success);
  final wake = StreamIterator(
    open.messages.where((m) => m is MethodStreamMessage),
  );
  try {
    var next = wake.moveNext();
    final guard = Stopwatch()..start();
    while (true) {
      final feed = await client.alertConsole.feed(cursor, 100);
      expect(feed.entries.where((e) => e.entityKind == 'incident'), isEmpty);
      final later = feed.entries.where(
        (e) => e.entityKind == 'alert' && e.entityId == 90001,
      );
      if (later.isNotEmpty) {
        expect(later, hasLength(1));
        break;
      }
      expect(
        feed.heldBack,
        isTrue,
        reason: 'Committed alert disappeared from the feed',
      );
      expect(
        await next.timeout(const Duration(minutes: 2) - guard.elapsed),
        isTrue,
      );
      next = wake.moveNext();
    }
  } finally {
    await wake.cancel();
    await open.close();
    client.close();
  }
  for (final table in [
    'incident_notes',
    'incident_operator_requests',
    'outbox',
  ]) {
    expect((await pg.execute('SELECT count(*) FROM $table')).single[0], 0);
  }
  expect((await pg.execute('SELECT version FROM incidents')).single[0], 1);
}

/// The console's actor projection over a test connection.
final class _PgRead implements IncidentReadSql {
  _PgRead(this._pg);

  final Connection _pg;

  @override
  Future<List<SqlRow>> query(
    String query, [
    Map<String, Object?>? parameters,
  ]) async => [
    for (final row in await _pg.execute(
      Sql.named(query),
      parameters: parameters,
    ))
      SqlRow(row.toList(), [
        for (final column in row.schema.columns) column.columnName ?? '',
      ]),
  ];
}

/// Marks [id] crossed, so the console lists it.
Future<void> _crossed(Connection pg, int id) => pg.execute(
  Sql.named('''
    UPDATE incidents SET crossed_version=version,crossed_seconds=opened_seconds,
      crossed_nanos=0 WHERE id=@id
  '''),
  parameters: {'id': id},
);

/// An incident operator call as [person] from the console.
Future<Map<String, Object?>> _asPerson(
  ChildServer child,
  SeededPerson person,
  String method,
  Map<String, Object?> arguments,
) async {
  final reply = await accessRpc(
    child,
    'incidentOperator',
    method,
    arguments,
    cookie: sessionCookie(person),
    origin: consoleOrigin(child),
    handle: person.handle,
  );
  expect(reply.status, 200, reason: reply.body);
  return jsonDecode(reply.body) as Map<String, Object?>;
}

/// A call [admin] makes from the console, answered with success.
Future<String> _asAdmin(
  ChildServer child,
  SeededPerson admin,
  String endpoint,
  String method,
  Map<String, Object?> arguments,
) async {
  final reply = await accessRpc(
    child,
    endpoint,
    method,
    arguments,
    cookie: sessionCookie(admin),
    origin: consoleOrigin(child),
    handle: admin.handle,
  );
  expect(reply.status, 200, reason: reply.body);
  return reply.body;
}

/// Each listed incident's owner as `kind label removed`, from [window]
/// (a snapshot or a feed's window).
Map<String, String?> _owners(Map<String, Object?> window) => {
  for (final row
      in (window['rows']! as List<Object?>).cast<Map<String, Object?>>())
    row['id']! as String: switch (row['owner']) {
      {'kind': final kind, 'label': final label, 'removed': final removed} =>
        '$kind $label ${removed == true ? 'removed' : 'current'}',
      _ => null,
    },
};

void main() {
  test(
    'Several statements use up the same deadline',
    () => withOperatorProcess((p) async {
      final gate = '${p.environment['TEST_GATE_PATH']}-after-write';
      final api = await p.startAccess(
        overrides: {
          'CORRELIA_TEST_INCIDENT_AFTER_WRITE_GATE': gate,
          'CORRELIA_TEST_INCIDENT_RACE': 'true',
        },
      );
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final args = {...actionArgs(id, 1, 1), 'body': 'rolled back'};
      final cursor =
          (await _console(api, viewer, 'snapshot', {}))['cursor'] as String;
      final request = operatorRpc(api, 'addNote', args, token: alphaToken);
      try {
        await waitForOperatorWrite(gate, request);
        await _seedLaterEntry(pg);
      } finally {
        await signalOperatorGate(gate, 'expire');
      }
      expect(
        operatorError(await request),
        'operator_deadline',
      );
      await _visibleRollback(api, viewer, pg, cursor);
      final retry = await operatorRpc(api, 'addNote', args, token: alphaToken);
      expect(retry.status, 200, reason: retry.body);
      final repeat = await operatorRpc(api, 'addNote', args, token: alphaToken);
      expect(jsonDecode(repeat.body), jsonDecode(retry.body));
      expect(
        (await pg.execute('SELECT body FROM incident_notes')).single[0],
        'rolled back',
      );
      expect(
        (await pg.execute(
          "SELECT count(*) FROM activity WHERE change_kind='note_added'",
        )).single[0],
        1,
      );
    }),
  );

  test(
    'A stalled call releases the feed watermark',
    () => withOperatorProcess((p) async {
      final gate = '${p.environment['TEST_GATE_PATH']}-idle';
      final api = await p.startAccess(
        overrides: {
          'CORRELIA_TEST_INCIDENT_AFTER_WRITE_GATE': gate,
          'CORRELIA_TEST_INCIDENT_RACE': 'true',
        },
      );
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final cursor =
          (await _console(api, viewer, 'snapshot', {}))['cursor'] as String;
      final request = operatorRpc(api, 'addNote', {
        ...actionArgs(id, 1, 1),
        'body': 'not committed',
      }, token: alphaToken);
      try {
        await waitForOperatorWrite(gate, request);
        await _seedLaterEntry(pg);
        await signalOperatorGate(gate, 'arm-idle');
        // Only PostgreSQL can release this row while the request waits at the second barrier.
        await pg.execute(
          Sql.named('SELECT id FROM incidents WHERE id=@id FOR NO KEY UPDATE'),
          parameters: {'id': id},
        );
        await _visibleRollback(api, viewer, pg, cursor);
      } finally {
        if (!await File(gate).exists()) {
          await signalOperatorGate(gate, 'continue');
        }
        await signalOperatorGate('$gate-done', 'continue');
      }
      final reply = await request;
      expect(reply.status, isNot(200));
      expect(
        operatorError(reply),
        anyOf('operator_deadline', 'operations_unavailable'),
      );
    }),
  );

  test(
    'CF29 a person and a machine with the same name',
    () => withOperatorProcess((p) async {
      // The alpha token's machine is named `ops` in this run.
      await p.credentials(
        jsonEncode({
          'ops': sha256.convert(base64Url.decode('$alphaToken=')).toString(),
        }),
      );
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final byPerson = await operatorIncident(pg, group: 'person');
      final byMachine = await operatorIncident(pg, group: 'machine');
      await _crossed(pg, byPerson);
      await _crossed(pg, byMachine);
      final ops = await seedPerson(pg, 'operator');
      await pg.execute(
        Sql.named('UPDATE person SET "displayName"=\'ops\' WHERE id=@id'),
        parameters: {'id': ops.personId},
      );
      final admin = await seedPerson(pg, 'admin');
      await _asPerson(api, ops, 'acknowledge', actionArgs(byPerson, 1, 1));
      final machine = await operatorRpc(
        api,
        'acknowledge',
        actionArgs(byMachine, 1, 2),
        token: alphaToken,
      );
      expect(machine.status, 200, reason: machine.body);

      expect(
        (await pg.execute('''
          SELECT actor_ref FROM activity
          WHERE change_kind='acknowledged' ORDER BY id
        ''')).map((row) => row[0]),
        ['person:${ops.personId}', 'ops'],
      );
      Future<Map<String, String?>> owners() async => _owners(
        jsonDecode(
              await _asAdmin(api, admin, 'incidentConsole', 'snapshot', {}),
            )
            as Map<String, Object?>,
      );
      expect(await owners(), {
        '$byPerson': 'person ops current',
        '$byMachine': 'machine ops current',
      });
      await _asAdmin(api, admin, 'people', 'remove', {
        'personId': ops.personId,
      });
      expect(await owners(), {
        '$byPerson': 'person ops removed',
        '$byMachine': 'machine ops current',
      });
    }),
  );

  test(
    'CF29b labels after removal, reinvitation and handover',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final x = await operatorIncident(pg, group: 'x');
      final y = await operatorIncident(pg, group: 'y');
      final z = await operatorIncident(pg, group: 'z');
      for (final id in [x, y, z]) {
        await _crossed(pg, id);
      }
      final a = await seedPerson(pg, 'operator');
      await pg.execute(
        Sql.named('UPDATE person SET "displayName"=\'Ana\' WHERE id=@id'),
        parameters: {'id': a.personId},
      );
      final admin = await seedPerson(pg, 'admin');
      await _asPerson(api, a, 'acknowledge', actionArgs(x, 1, 1));
      await _asPerson(api, a, 'acknowledge', actionArgs(y, 1, 2));
      final takeover = await operatorRpc(
        api,
        'acknowledge',
        actionArgs(x, 2, 3),
        token: alphaToken,
      );
      expect(takeover.status, 200, reason: takeover.body);

      // The open page.
      final page =
          jsonDecode(
                await _asAdmin(api, admin, 'incidentConsole', 'snapshot', {}),
              )
              as Map<String, Object?>;
      expect(_owners(page), {
        '$x': 'machine alpha current',
        '$y': 'person Ana current',
        '$z': null,
      });
      final yVersion = await _versionOf(pg, y);

      await _asAdmin(api, admin, 'people', 'remove', {'personId': a.personId});
      final invited =
          jsonDecode(
                await _asAdmin(api, admin, 'people', 'invite', {
                  'address': a.email,
                  'role': 'operator',
                  'displayName': 'Ben',
                }),
              )
              as Map<String, Object?>;
      final bId = invited['personId']! as int;
      expect(bId, isNot(a.personId));
      // B signs in.
      await pg.execute(
        Sql.named('UPDATE person SET state=\'active\' WHERE id=@id'),
        parameters: {'id': bId},
      );
      final bSession = await seedSession(pg, bId);
      final b = (
        personId: bId,
        sessionId: bSession.sessionId,
        email: a.email,
        role: 'operator',
        secret: bSession.secret,
        handle: bSession.handle,
      );

      // The page's next safety pull reads the feed from its cursor.
      final pulled =
          jsonDecode(
                await _asAdmin(api, admin, 'incidentConsole', 'feed', {
                  'cursor': page['cursor'],
                  'limit': 200,
                }),
              )
              as Map<String, Object?>;
      expect(await _versionOf(pg, y), yVersion);
      expect(
        _owners(pulled['window']! as Map<String, Object?>),
        {
          '$x': 'machine alpha current',
          '$y': 'person Ana removed',
          '$z': null,
        },
      );
      // A's earlier action on X still names A, labelled removed.
      final refs = [
        for (final row in await pg.execute(
          Sql.named('''
            SELECT actor_ref FROM activity
            WHERE entity_kind='incident' AND entity_id=@id
              AND change_kind='acknowledged' ORDER BY id
          '''),
          parameters: {'id': x},
        ))
          row[0]! as String,
      ];
      expect(refs, ['person:${a.personId}', 'alpha']);
      final labels = await actorLabels(_PgRead(pg), refs);
      expect(
        [
          for (final ref in refs)
            '${labels[ref]!.kind} ${labels[ref]!.label} ${labels[ref]!.removed}',
        ],
        ['person Ana true', 'machine alpha false'],
      );

      // B shows only on B's own later action.
      await _asPerson(api, b, 'acknowledge', actionArgs(z, 1, 4));
      final after =
          jsonDecode(
                await _asAdmin(api, admin, 'incidentConsole', 'snapshot', {}),
              )
              as Map<String, Object?>;
      expect(_owners(after), {
        '$x': 'machine alpha current',
        '$y': 'person Ana removed',
        '$z': 'person Ben current',
      });
    }),
  );
}

Future<int> _versionOf(Connection pg, int id) async =>
    (await pg.execute(
          Sql.named('SELECT version FROM incidents WHERE id=@id'),
          parameters: {'id': id},
        )).single[0]!
        as int;
