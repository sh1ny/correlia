import 'dart:io';

import 'package:serverpod/serverpod.dart';

import '../access/access_check.dart';
import '../generated/protocol.dart';
import '../incident/incident_operator_repository.dart';
import '../incident/incident_writer.dart';
import '../incident/operator_input.dart';
import '../ingest/ingest_test_gates.dart';
import '../output/incident_operator_delivery.dart';
import '../pipeline/operator_runtime.dart';

enum _Scalar { acknowledge, unacknowledge, close, note }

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
    _Scalar.acknowledge,
    incidentId,
    expectedVersion,
    requestId,
  );

  /// Clears ownership without changing status or membership.
  Future<IncidentActionResult> unacknowledge(
    Session session, {
    required String incidentId,
    required String expectedVersion,
    required String requestId,
  }) => _scalar(
    session,
    _Scalar.unacknowledge,
    incidentId,
    expectedVersion,
    requestId,
  );

  /// Closes the incident without detaching still-firing members.
  Future<IncidentActionResult> close(
    Session session, {
    required String incidentId,
    required String expectedVersion,
    required String requestId,
  }) => _scalar(session, _Scalar.close, incidentId, expectedVersion, requestId);

  /// Moves all firing members to a distinct open incident of the same rule.
  Future<IncidentActionResult> merge(
    Session session, {
    required String incidentId,
    required String expectedVersion,
    required String targetIncidentId,
    required String targetExpectedVersion,
    required String requestId,
  }) => _membership(
    session,
    incidentId,
    expectedVersion,
    requestId,
    (first) => MergeIncidents(first, (
      id: operatorId(targetIncidentId),
      version: operatorId(targetExpectedVersion),
    )),
  );

  /// Moves one firing member into a new non-admitting incident.
  Future<IncidentActionResult> split(
    Session session, {
    required String incidentId,
    required String expectedVersion,
    required String alertId,
    required String requestId,
  }) => _membership(
    session,
    incidentId,
    expectedVersion,
    requestId,
    (first) => SplitIncident(first, operatorId(alertId)),
  );

  /// Links two distinct incidents without changing membership or lifecycle.
  Future<IncidentActionResult> link(
    Session session, {
    required String incidentId,
    required String expectedVersion,
    required String relatedIncidentId,
    required String relatedExpectedVersion,
    required String requestId,
  }) => _membership(
    session,
    incidentId,
    expectedVersion,
    requestId,
    (first) => LinkIncidents(first, (
      id: operatorId(relatedIncidentId),
      version: operatorId(relatedExpectedVersion),
    )),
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
    _Scalar.note,
    incidentId,
    expectedVersion,
    requestId,
    body: body,
  );

  /// Lists private notes after an exclusive incident version cursor.
  Future<IncidentOperatorNotesPage> listNotes(
    Session session, {
    required String incidentId,
    String? afterVersion,
    int? limit,
  }) {
    final (_, _, scope) = OperatorRuntime.authorizeIncident(session);
    final take = limit ?? 25;
    if (take < 1 || take > 100) {
      throw IncidentOperatorException(code: 'invalid_input');
    }
    return IncidentOperatorRepository(session, scope: scope).listNotes(
      operatorId(incidentId),
      afterVersion == null ? 0 : operatorId(afterVersion),
      take,
    );
  }

  Future<IncidentActionResult> _scalar(
    Session session,
    _Scalar action,
    String incidentId,
    String expectedVersion,
    String requestId, {
    String? body,
  }) {
    final (actor, runtime, scope) = OperatorRuntime.authorizeIncident(session);
    final id = operatorId(incidentId), version = operatorId(expectedVersion);
    final key = operatorRequestId(requestId);
    if (body != null) {
      final request = session.request!;
      if (request.method != Method.post ||
          request.url.queryParameters.containsKey('body')) {
        throw IncidentOperatorException(code: 'invalid_input');
      }
      operatorNoteBody(body);
    }
    final who = OperatorActor(actor);
    final probe = _probe(session, runtime);
    // `add_note` is the receipt kind, independent of the Dart method name.
    final name = action == _Scalar.note ? 'add_note' : action.name;
    return _repository(session, runtime, scope).mutate(
      inputs: [id],
      actor,
      key,
      [name, id, version, ?body],
      (sql, now) async {
        final writer = IncidentWriter(
          session,
          beforeQuery: sql.beforeQuery,
          lockHangGuardForTest: session.serverpod.runMode == 'test'
              ? runtime.incidentBudgetForTest
              : null,
        );
        final tx = sql.tx;
        await writer.lockOperatorIncident(tx, id, probe: probe);
        switch (action) {
          case _Scalar.acknowledge:
            await writer.acknowledge(
              tx,
              id,
              expectedVersion: version,
              actor: who,
              now: now,
            );
          case _Scalar.unacknowledge:
            await writer.unacknowledge(
              tx,
              id,
              expectedVersion: version,
              actor: who,
              now: now,
            );
          case _Scalar.close:
            final effects = <OperatorIncidentEffect>[];
            final result = await writer.close(
              tx,
              id,
              expectedVersion: version,
              actor: who,
              now: now,
              onEffect: effects.add,
            );
            if (result == OperatorOutcome.alreadyClosed) {
              throw IncidentOperatorException(code: 'already_closed');
            }
            await publishOperatorIncidents(sql, now, effects, probe: probe);
          case _Scalar.note:
            await writer.addNote(
              tx,
              id,
              expectedVersion: version,
              actor: who,
              now: now,
              body: body!,
            );
        }
        final next = '${version + 1}';
        return IncidentActionResult(
          incidentId: '$id',
          version: next,
          noteId: action == _Scalar.note ? next : null,
        );
      },
    );
  }

  Future<IncidentActionResult> _membership(
    Session session,
    String incidentId,
    String expectedVersion,
    String requestId,
    MembershipAction Function(OperatorIncident) parse,
  ) {
    final (actor, runtime, scope) = OperatorRuntime.authorizeIncident(session);
    final source = (
      id: operatorId(incidentId),
      version: operatorId(expectedVersion),
    );
    final action = parse(source);
    final key = operatorRequestId(requestId);
    final target = action.target;
    if (target?.id == source.id) {
      throw IncidentOperatorException(code: 'invalid_input');
    }
    final normalized = switch (action) {
      MergeIncidents(:final target) => [
        'merge',
        source.id,
        source.version,
        target.id,
        target.version,
      ],
      SplitIncident(:final alertId) => [
        'split',
        source.id,
        source.version,
        alertId,
      ],
      LinkIncidents(:final target) =>
        source.id < target.id
            ? ['link', source.id, source.version, target.id, target.version]
            : ['link', target.id, target.version, source.id, source.version],
    };
    final probe = _probe(session, runtime);
    return _repository(session, runtime, scope).mutate(
      inputs: [source.id, ?target?.id],
      actor,
      key,
      normalized,
      (sql, now) async {
        final writer = IncidentWriter(
          session,
          beforeQuery: sql.beforeQuery,
          lockHangGuardForTest: session.serverpod.runMode == 'test'
              ? runtime.incidentBudgetForTest
              : null,
        );
        final result = await writer.changeMembership(
          sql.tx,
          action,
          actor: OperatorActor(actor),
          now: now,
          probe: probe,
        );
        await publishOperatorIncidents(sql, now, result.effects, probe: probe);
        return IncidentActionResult(
          incidentId: '${result.source.id}',
          version: '${result.source.version}',
          relatedIncidentId: '${result.target.id}',
          relatedVersion: '${result.target.version}',
        );
      },
    );
  }

  IncidentOperatorProbe? _probe(Session session, OperatorRuntime runtime) =>
      session.serverpod.runMode == 'test' ? runtime.incidentPhaseForTest : null;

  IncidentOperatorRepository _repository(
    Session session,
    OperatorRuntime runtime,
    ResourceScope scope,
  ) {
    final test = session.serverpod.runMode == 'test';
    final gate = test ? runtime.afterIncidentWriteGateForTest : null;
    final limitForTest = test ? runtime.incidentBudgetForTest : null;
    var expired = false;
    return IncidentOperatorRepository(
      session,
      scope: scope,
      receiptProbeForTest: test ? runtime.receiptProbeForTest : null,
      limitForTest: limitForTest,
      afterWriteForTest: gate == null
          ? null
          : (sql) async {
              if (runtime.afterIncidentWriteGateForTest == null) return;
              runtime.afterIncidentWriteGateForTest = null;
              await awaitIngestTestGate(gate, sql.finished);
              final file = File(gate);
              if (!await file.exists()) return;
              switch (await file.readAsString()) {
                case 'expire':
                  expired = true;
                case 'arm-idle':
                  await sql.tx.query(
                    "SELECT set_config("
                    "'idle_in_transaction_session_timeout', '1ms', true)",
                  );
                  await awaitIngestTestGate('$gate-done', sql.finished);
              }
            },
      elapsedForTest: !test
          ? null
          : gate == null
          ? runtime.incidentElapsedForTest
          : () {
              if (expired) return limitForTest ?? const Duration(seconds: 10);
              return Duration.zero;
            },
    );
  }
}
