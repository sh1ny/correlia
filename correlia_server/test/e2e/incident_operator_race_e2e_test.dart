@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/incident_operator_process.dart';

Future<Map<String, Object?>> _console(
  ChildServer child,
  String method,
  Map<String, Object?> arguments,
) async {
  final response = await operatorRpc(
    child,
    method,
    arguments,
    endpoint: 'alertConsole',
  );
  expect(response.status, 200, reason: response.body);
  return jsonDecode(response.body) as Map<String, Object?>;
}

Future<void> _afterWrite(
  String path,
  Future<OperatorWireReply> request,
) async {
  final events = StreamIterator(File(path).parent.watch());
  final marker = File('$path.entered');
  try {
    var next = events.moveNext();
    final waited = Stopwatch()..start();
    while (!marker.existsSync()) {
      final advanced = await Future.any([
        next,
        request.then<bool>(
          (r) => fail(
            'Action exited before its write barrier: ${r.status} ${r.body}',
          ),
        ),
      ]).timeout(const Duration(minutes: 2) - waited.elapsed);
      if (!advanced) fail('Watch ended before the action write barrier');
      next = events.moveNext();
    }
  } finally {
    await events.cancel();
  }
}

Future<void> _seedLaterEntry(Connection pg) => pg.execute('''
  INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
  VALUES (correlia_now(),'alert',90001,1,'opened','pipeline')
''');

Future<void> _visibleRollback(
  ChildServer child,
  Connection pg,
  String cursor,
) async {
  final client = Client('http://127.0.0.1:${child.apiPort}/');
  final wake = StreamIterator(client.alertConsole.wakeUps());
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

void main() {
  test(
    'Several statements use up the same deadline',
    () => withOperatorProcess((p) async {
      final gate = '${p.environment['TEST_GATE_PATH']}-after-write';
      final api = await p.start(
        overrides: {'CORRELIA_TEST_INCIDENT_AFTER_WRITE_GATE': gate},
      );
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final args = {...actionArgs(id, 1, 1), 'body': 'rolled back'};
      final cursor = (await _console(api, 'snapshot', {}))['cursor'] as String;
      final request = operatorRpc(api, 'addNote', args, token: alphaToken);
      try {
        await _afterWrite(gate, request);
        await _seedLaterEntry(pg);
      } finally {
        await File(gate).writeAsString('expire');
      }
      expect(
        operatorError(await request),
        'operator_deadline',
      );
      await _visibleRollback(api, pg, cursor);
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
      final api = await p.start(
        overrides: {'CORRELIA_TEST_INCIDENT_AFTER_WRITE_GATE': gate},
      );
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final id = await operatorIncident(pg);
      final cursor = (await _console(api, 'snapshot', {}))['cursor'] as String;
      final request = operatorRpc(api, 'addNote', {
        ...actionArgs(id, 1, 1),
        'body': 'not committed',
      }, token: alphaToken);
      try {
        await _afterWrite(gate, request);
        await _seedLaterEntry(pg);
        // PostgreSQL cannot answer until the abandoned transaction releases its row.
        // No release file, no new feed write, and no short elapsed-time assertion.
        await pg.execute(
          Sql.named('SELECT id FROM incidents WHERE id=@id FOR NO KEY UPDATE'),
          parameters: {'id': id},
        );
        await _visibleRollback(api, pg, cursor);
      } finally {
        await File(gate).writeAsString('continue');
      }
      final reply = await request;
      expect(reply.status, isNot(200));
      expect(
        operatorError(reply),
        anyOf('operator_deadline', 'operations_unavailable'),
      );
    }),
  );
}
