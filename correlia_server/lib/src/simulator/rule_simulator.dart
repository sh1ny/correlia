import 'dart:convert';

import 'package:serverpod/serverpod.dart';

import '../correlation/correlation_document.dart';
import '../event/canonical_event.dart';
import '../generated/protocol.dart' hide ConditionTrace;
import '../ingest/config_repository.dart';
import '../matcher/matcher_document.dart';
import '../matcher/matcher_regex_worker.dart';
import '../matcher/query_client.dart';
import '../people/team_access.dart';
import 'rule_simulation.dart';
import 'simulation_input.dart';
import 'stored_event_lookup.dart';

/// The most bytes of one draft section, as for the ingest configuration file.
const simulationDraftLimit = 64 * 1024;

/// The error code of a draft that is not JSON.
const simulationInvalidJson = 'invalid_json';

/// Runs one rule simulation: validates the request, reads what it needs in one
/// read-only transaction and evaluates the rules after that transaction ends.
///
/// The simulator writes nothing. Its regex worker and budget are injectable
/// so tests need no real waiting.
final class RuleSimulator {
  /// Creates a simulator; [regexWorker] is shared when given, otherwise each
  /// simulation starts and stops its own.
  RuleSimulator({
    this.regexWorker,
    this.elapsed,
    this.optionalBudget = simulationOptionalBudget,
    this.queryClient,
    this.queryClock,
  });

  /// The regex worker to use, or `null` for one per simulation.
  final MatcherRegexWorker? regexWorker;

  /// The elapsed-time source of the optional budget, a stopwatch by default.
  final Duration Function()? elapsed;

  /// The optional time budget of one simulation.
  final Duration optionalBudget;

  /// The process-scoped client for the active query targets.
  final MatcherQueryClient? queryClient;

  /// The phase's wall clock; defaults to the current process time.
  final DateTime Function()? queryClock;

  /// Simulates the one event the request names.
  ///
  /// The input is exactly one of [eventJson] or [eventId] with [observedAt] and
  /// an optional [disposition]; [draftMatcher] is an optional matcher section
  /// as JSON text. An input or lookup failure is a [SimulationError] in the
  /// result. A database failure, such as a failed transaction or query, is
  /// thrown, and the endpoint returns it as an RPC error.
  ///
  /// [reader] limits which stored events exist for this call. It is the person
  /// signed in to [session] by default. A pasted event needs nobody.
  ///
  /// [includeCorrelation] previews the published correlation section.
  /// [draftCorrelation] supplies a replacement section as JSON and opts in.
  Future<RuleSimulationResult> simulate(
    Session session, {
    TeamReader? reader,
    String? eventJson,
    String? eventId,
    String? observedAt,
    String? disposition,
    String? draftMatcher,
    bool? includeCorrelation,
    String? draftCorrelation,
  }) async {
    final source = draftMatcher == null
        ? SimulationRuleSource.active
        : SimulationRuleSource.draft;
    RuleSimulationResult failure(SimulationError error) =>
        simulationFailure(error, ruleSource: source);
    final input = validateSimulationInput(
      eventJson: eventJson,
      eventId: eventId,
      observedAt: observedAt,
      disposition: disposition,
    );
    final SimulationRequest request;
    switch (input) {
      case RejectedSimulationInput(:final error):
        return failure(error);
      case AcceptedSimulationInput(request: final accepted):
        request = accepted;
    }
    CorrelationDocument? correlationDraft;
    if (draftCorrelation != null) {
      if (utf8.encode(draftCorrelation).length > simulationDraftLimit) {
        return failure(
          SimulationError(code: simulationTooLarge, field: 'draftCorrelation'),
        );
      }
      try {
        correlationDraft = CorrelationDocument.parse(
          jsonDecode(draftCorrelation),
        );
      } on FormatException {
        return failure(
          SimulationError(
            code: simulationInvalidJson,
            field: 'draftCorrelation',
          ),
        );
      } on CorrelationDocumentError catch (error) {
        return failure(SimulationError(code: error.code, field: error.field));
      }
    }
    final Object? draftJson;
    if (draftMatcher == null) {
      draftJson = null;
    } else {
      if (utf8.encode(draftMatcher).length > simulationDraftLimit) {
        return failure(
          SimulationError(code: simulationTooLarge, field: 'draftMatcher'),
        );
      }
      try {
        draftJson = jsonDecode(draftMatcher);
      } on FormatException {
        return failure(
          SimulationError(code: simulationInvalidJson, field: 'draftMatcher'),
        );
      }
    }
    final loaded = await session.db.transaction(
      (tx) => _load(
        session,
        tx,
        request,
        reader ?? TeamReader.of(session, const TeamAccess()),
        draftMatcher != null,
        draftJson,
        includeCorrelation == true,
        correlationDraft,
      ),
      settings: const TransactionSettings(
        isolationLevel: IsolationLevel.repeatableRead,
      ),
    );
    return switch (loaded) {
      _Failed(:final error) => failure(error),
      _Loaded(
        :final event,
        :final document,
        :final context,
        :final correlation,
      ) =>
        simulateWithFreshBudgets(
          event: event,
          document: document,
          context: context,
          correlation: correlation,
          worker: regexWorker,
          elapsed: elapsed,
          optionalBudget: optionalBudget,
          queryClient: queryClient,
          queryClock: queryClock,
        ),
    };
  }

  Future<_Load> _load(
    Session session,
    Transaction tx,
    SimulationRequest request,
    TeamReader reader,
    bool hasDraft,
    Object? draftJson,
    bool includeCorrelation,
    CorrelationDocument? correlationDraft,
  ) async {
    await session.db.unsafeSimpleExecute(
      'SET TRANSACTION READ ONLY',
      transaction: tx,
    );
    // The stored event is resolved first: its lookup turns unreadable
    // pinned settings into `raw_unavailable`, even when the pin is the
    // active snapshot read below.
    final CanonicalEvent event;
    StoredEventInfo? stored;
    switch (request) {
      case PastedEventRequest(event: final pasted):
        event = pasted;
      case StoredEventRequest():
        final found = await lookupStoredEvent(session, tx, request, reader);
        switch (found) {
          case StoredEventLookupFailure(:final error):
            return _Failed(error);
          case FoundStoredEvent(
            :final member,
            stored: final storedEvent,
            :final snapshotId,
          ):
            event = member;
            stored = StoredEventInfo.fromEvent(
              storedEvent,
              snapshotId: snapshotId,
            );
        }
    }
    final active = await IngestConfigRepository(
      session,
    ).activeSnapshot(transaction: tx);
    final snapshot = active == null
        ? null
        : jsonDecode(active['publicJson']! as String) as Map<String, Object?>;
    final outputIds = {
      for (final output
          in (snapshot?['outputs'] as List<Object?>? ?? const <Object?>[])
              .cast<Map<String, Object?>>())
        output['id']! as String,
    };
    final MatcherDocument document;
    try {
      if (hasDraft) {
        document = MatcherDocument.parseDraft(
          draftJson,
          outputIds,
          MatcherDocument.queryTargetsFromSnapshot(
            snapshot?['matcher'],
            runMode: session.serverpod.runMode,
          ),
        );
        if (checkSimulationDraft(document) case final error?) {
          return _Failed(error);
        }
      } else if (snapshot != null && snapshot.containsKey('matcher')) {
        document = MatcherDocument.fromSnapshot(
          snapshot['matcher'],
          outputIds,
          runMode: session.serverpod.runMode,
        );
      } else {
        document = MatcherDocument.empty;
      }
    } on MatcherDocumentError catch (error) {
      return _Failed(simulationErrorFromDocument(error));
    }
    SimulationCorrelation? correlation;
    if (correlationDraft != null) {
      correlation = (
        source: SimulationRuleSource.draft,
        document: correlationDraft,
      );
    } else if (includeCorrelation) {
      try {
        correlation = (
          source: SimulationRuleSource.active,
          document: snapshot?.containsKey('correlation') ?? false
              ? CorrelationDocument.parse(
                  snapshot!['correlation'],
                  fromSnapshot: true,
                )
              : CorrelationDocument.empty,
        );
      } on CorrelationDocumentError catch (error) {
        return _Failed(SimulationError(code: error.code, field: error.field));
      }
    }
    final sources =
        (snapshot?['sources'] as List<Object?>? ?? const <Object?>[])
            .cast<Map<String, Object?>>();
    final source = sources
        .where((entry) => entry['id'] == event.source.sourceInstance)
        .firstOrNull;
    return _Loaded(
      event,
      document,
      SimulationContext(
        ruleSource: hasDraft
            ? SimulationRuleSource.draft
            : SimulationRuleSource.active,
        snapshotId: active?['snapshotId'] as String?,
        snapshotRevision: active?['revision'] as int?,
        baselineRoutes: [
          for (final id
              in (source?['output_ids'] as List<Object?>? ?? const []))
            id! as String,
        ],
        sourceAbsent: source == null,
        stored: stored,
      ),
      correlation,
    );
  }
}

sealed class _Load {
  const _Load();
}

final class _Failed extends _Load {
  const _Failed(this.error);
  final SimulationError error;
}

final class _Loaded extends _Load {
  const _Loaded(this.event, this.document, this.context, this.correlation);
  final CanonicalEvent event;
  final MatcherDocument document;
  final SimulationContext context;
  final SimulationCorrelation? correlation;
}
