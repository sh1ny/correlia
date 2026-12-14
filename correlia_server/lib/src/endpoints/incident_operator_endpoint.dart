import 'dart:io';

import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import '../incident/incident_operator_repository.dart';
import '../incident/incident_writer.dart';
import '../incident/operator_input.dart';
import '../ingest/ingest_test_gates.dart';
import '../pipeline/operator_runtime.dart';

typedef _ScalarWrite =
    Future<OperatorOutcome> Function(
      IncidentWriter,
      Transaction,
      int,
      int,
      OperatorActor,
      DateTime,
    );

/// Opt-in incident actions and private notes for verified machine operators.
class IncidentOperatorEndpoint extends Endpoint {
  @override
  bool get logSessions => false;

  /// Takes ownership for the machine authenticated on this call.
  Future<IncidentActionResult> acknowledge(
    Session session, {
    required String incidentId,
    required String expectedVersion,
    required String requestId,
  }) => _scalar(
    session,
    incidentId,
    expectedVersion,
    requestId,
    'acknowledge',
    (writer, tx, id, version, actor, now) => writer.acknowledge(
      tx,
      id,
      expectedVersion: version,
      actor: actor,
      now: now,
    ),
  );

  /// Clears ownership without changing status or membership.
  Future<IncidentActionResult> unacknowledge(
    Session session, {
    required String incidentId,
    required String expectedVersion,
    required String requestId,
  }) => _scalar(
    session,
    incidentId,
    expectedVersion,
    requestId,
    'unacknowledge',
    (writer, tx, id, version, actor, now) => writer.unacknowledge(
      tx,
      id,
      expectedVersion: version,
      actor: actor,
      now: now,
    ),
  );

  /// Appends private text and returns its version, never its body.
  Future<IncidentActionResult> addNote(
    Session session, {
    required String incidentId,
    required String expectedVersion,
    required String requestId,
    required String body,
  }) => _scalar(
    session,
    incidentId,
    expectedVersion,
    requestId,
    'add_note',
    (writer, tx, id, version, actor, now) => writer.addNote(
      tx,
      id,
      expectedVersion: version,
      actor: actor,
      now: now,
      body: body,
    ),
    body: body,
  );

  /// Lists private notes after an exclusive incident version cursor.
  Future<IncidentOperatorNotesPage> listNotes(
    Session session, {
    required String incidentId,
    String? afterVersion,
    int? limit,
  }) {
    OperatorRuntime.authorizeIncident(session);
    final take = limit ?? 25;
    if (take < 1 || take > 100) {
      throw IncidentOperatorException(code: 'invalid_input');
    }
    return IncidentOperatorRepository(session).listNotes(
      operatorId(incidentId),
      afterVersion == null ? 0 : operatorId(afterVersion),
      take,
    );
  }

  Future<IncidentActionResult> _scalar(
    Session session,
    String incidentId,
    String expectedVersion,
    String requestId,
    String kind,
    _ScalarWrite write, {
    String? body,
  }) {
    final (actor, runtime) = OperatorRuntime.authorizeIncident(session);
    final id = operatorId(incidentId);
    final version = operatorId(expectedVersion);
    final key = operatorRequestId(requestId);
    if (body != null) {
      final request = session.request!;
      if (request.method != Method.post ||
          request.url.queryParameters.containsKey('body')) {
        throw IncidentOperatorException(code: 'invalid_input');
      }
      operatorNoteBody(body);
    }
    var expired = false;
    final gate = runtime.afterIncidentWriteGateForTest;
    final repository = IncidentOperatorRepository(
      session,
      afterWriteForTest: gate == null
          ? null
          : (finished) async {
              if (runtime.afterIncidentWriteGateForTest == null) return;
              runtime.afterIncidentWriteGateForTest = null;
              await awaitIngestTestGate(gate, finished);
              final file = File(gate);
              expired =
                  await file.exists() && await file.readAsString() == 'expire';
            },
      elapsedForTest: gate == null
          ? null
          : () => expired ? const Duration(seconds: 10) : null,
    );
    return repository.mutate(actor, key, [kind, id, version, ?body], (
      sql,
      now,
    ) async {
      final writer = IncidentWriter(session, beforeQuery: sql.beforeQuery);
      final tx = sql.transaction;
      await writer.lockGroups(tx, {await writer.groupOf(tx, id)});
      final outcome = await write(
        writer,
        tx,
        id,
        version,
        OperatorActor(actor),
        now,
      );
      if (outcome == OperatorOutcome.alreadyClosed) {
        throw IncidentOperatorException(code: 'already_closed');
      }
      final next = (version + 1).toString();
      return IncidentActionResult(
        incidentId: '$id',
        version: next,
        noteId: body == null ? null : next,
      );
    });
  }
}
