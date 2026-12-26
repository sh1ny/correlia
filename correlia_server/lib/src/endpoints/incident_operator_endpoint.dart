import 'dart:io';

import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import '../incident/incident_operator_repository.dart';
import '../incident/incident_writer.dart';
import '../incident/operator_input.dart';
import '../ingest/ingest_test_gates.dart';
import '../output/incident_operator_delivery.dart';
import '../people/team_access.dart';
import '../pipeline/operator_runtime.dart';

enum _Scalar { acknowledge, unacknowledge, close, note }

/// Incident actions and private notes, for operators of every incident named.
class IncidentOperatorEndpoint extends Endpoint {
  @override
  bool get requireLogin => true;

  @override
  bool get logSessions => false;

  /// Takes ownership for the person who makes this call.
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
  }) async {
    final repository = _repository(session, _runtime(session));
    final (id, after, take) = await _parsed(repository, () {
      final take = limit ?? 25;
      if (take < 1 || take > 100) {
        throw IncidentOperatorException(code: 'invalid_input');
      }
      return (
        operatorId(incidentId),
        afterVersion == null ? 0 : operatorId(afterVersion),
        take,
      );
    });
    return repository.listNotes(id, after, take);
  }

  OperatorRuntime _runtime(Session session) => OperatorRuntime.forIncidents(
    session,
    denied: IncidentOperatorException(code: 'operator_access_denied'),
  );

  /// Reads the input with [parse]. The caller's rights come before a complaint
  /// about it.
  Future<T> _parsed<T>(
    IncidentOperatorRepository repository,
    T Function() parse,
  ) async {
    try {
      return parse();
    } on IncidentOperatorException {
      await repository.refuseInput();
    }
  }

  Future<IncidentActionResult> _scalar(
    Session session,
    _Scalar action,
    String incidentId,
    String expectedVersion,
    String requestId, {
    String? body,
  }) async {
    final runtime = _runtime(session);
    final repository = _repository(session, runtime);
    final (id, version, key) = await _parsed(repository, () {
      if (body != null) {
        final request = session.request!;
        if (request.method != Method.post ||
            request.url.queryParameters.containsKey('body')) {
          throw IncidentOperatorException(code: 'invalid_input');
        }
        operatorNoteBody(body);
      }
      return (
        operatorId(incidentId),
        operatorId(expectedVersion),
        operatorRequestId(requestId),
      );
    });
    final probe = _probe(session, runtime);
    // `add_note` is the receipt kind, independent of the Dart method name.
    final name = action == _Scalar.note ? 'add_note' : action.name;
    return repository.mutate(
      [id],
      key,
      [name, id, version, ?body],
      (sql, actor, now) async {
        final who = OperatorActor(actor);
        final writer = IncidentWriter(
          session,
          beforeQuery: sql.beforeQuery,
          lockHangGuardForTest: session.serverpod.runMode == 'test'
              ? runtime.incidentBudgetForTest
              : null,
        );
        final tx = sql.transaction;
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
  ) async {
    final runtime = _runtime(session);
    final repository = _repository(session, runtime);
    final (source, action, key) = await _parsed(repository, () {
      final source = (
        id: operatorId(incidentId),
        version: operatorId(expectedVersion),
      );
      final action = parse(source);
      if (action.target?.id == source.id) {
        throw IncidentOperatorException(code: 'invalid_input');
      }
      return (source, action, operatorRequestId(requestId));
    });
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
    return repository.mutate([source.id, ?action.target?.id], key, normalized, (
      sql,
      actor,
      now,
    ) async {
      final writer = IncidentWriter(
        session,
        beforeQuery: sql.beforeQuery,
        lockHangGuardForTest: session.serverpod.runMode == 'test'
            ? runtime.incidentBudgetForTest
            : null,
      );
      final result = await writer.changeMembership(
        sql.transaction,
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
    });
  }

  IncidentOperatorProbe? _probe(Session session, OperatorRuntime runtime) =>
      session.serverpod.runMode == 'test' ? runtime.incidentPhaseForTest : null;

  IncidentOperatorRepository _repository(
    Session session,
    OperatorRuntime runtime,
  ) {
    final test = session.serverpod.runMode == 'test';
    final gate = test ? runtime.afterIncidentWriteGateForTest : null;
    final limitForTest = test ? runtime.incidentBudgetForTest : null;
    var expired = false;
    return IncidentOperatorRepository(
      session,
      access: (test ? runtime.teamAccessForTest : null) ?? const TeamAccess(),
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
                  await session.db.unsafeSimpleExecute(
                    "SET LOCAL idle_in_transaction_session_timeout='1ms'",
                    transaction: sql.transaction,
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
