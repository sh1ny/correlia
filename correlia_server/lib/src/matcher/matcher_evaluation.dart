import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../event/canonical_event.dart';
import '../event/cloud_event.dart';
import '../event/validation.dart';
import '../event_generated/correlia/event/v1/event_bounds.dart';
import 'matcher_condition.dart';
import 'matcher_document.dart';
import 'matcher_regex_worker.dart';
import 'query_client.dart';

part 'matcher_staging.dart';

/// A capture operation implemented by the cancellable regex worker.
typedef MatcherCapture =
    Future<String?> Function(String pattern, String input, int group);

/// What one action of a matching rule staged.
enum MatcherActionEffect {
  /// The action staged a change.
  staged,

  /// An `extract` or `location` action found no value in its field.
  noInput,

  /// An `extract` pattern did not capture the requested group.
  noCapture,

  /// No `location` entry matched the field value.
  noEntry,

  /// A `map_severity` action had no mapping for the event's severity.
  noMapping,

  /// An instant query returned no sample.
  noQueryData,

  /// The action failed, which discards the whole rule's patch. The observed
  /// value is the failure code when there is one.
  failed,

  /// The action staged a change that a later action of the same rule
  /// overwrote, so its change is not in the patch. The observed value is the
  /// one it staged.
  superseded,
}

/// Receives each action's position, its effect and a value, if any: the
/// captured text of an `extract`, the staged labels of a `location` lookup,
/// the mapped severity of a `map_severity` or the failure code of a failed
/// action.
typedef MatcherActionObserver =
    void Function(int index, MatcherActionEffect effect, String? value);

void _checkQueryInputs(
  MatcherRule rule,
  CanonicalEvent original,
  void Function()? check, [
  MatcherActionObserver? observe,
]) {
  final queryActions = rule.queryInputActions;
  for (var i = 0; i < queryActions.length; i++) {
    final index = queryActions[i];
    check?.call();
    final query = rule.actions[index] as MatcherQuery;
    if (!query.template.inputsPresent(original)) {
      const error = QueryError('query_input_missing');
      observe?.call(index, MatcherActionEffect.failed, error.code);
      throw error;
    }
  }
}

/// Stages and validates one rule's changes against the current event.
///
/// A non-match yields `null`. Operands read [original] rather than changes
/// from earlier rules. A thrown error discards the entire patch.
/// A missing query input fails the rule before any action runs.
///
/// A caller that wants the condition trace passes [onExplained]: the
/// condition is then evaluated once by [MatcherCondition.explain] and its
/// explanation is reported before the rule's outcome is used, so a regex
/// failure still rethrows as [MatcherRegexUnavailable]. [onAction] reports
/// each staged action's effect; neither callback changes the result.
Future<({CanonicalEvent event, Set<String> routes})?> applyMatcherRule(
  MatcherRule rule, {
  required CanonicalEvent original,
  required CanonicalEvent current,
  MatcherRegexTest? regexTest,
  required MatcherCapture capture,
  void Function()? check,
  MatcherQueryPhase? queryPhase,
  void Function(ConditionExplanation explanation)? onExplained,
  MatcherActionObserver? onAction,
}) async {
  if (!await _matches(rule, original, regexTest, check, onExplained)) {
    return null;
  }
  _checkQueryInputs(rule, original, check, onAction);
  final actions = rule.actions;
  List<_Selection>? values;
  var index = 0;
  var awaitingAction = false;
  _Selection selected(int index, MatcherAction _) => values?[index] ?? _none;
  try {
    for (; index < actions.length; index++) {
      check?.call();
      final operation = _select(actions[index], original, capture, queryPhase);
      final _Selection value;
      if (operation is Future<_Selection>) {
        awaitingAction = true;
        value = await operation;
        check?.call();
        awaitingAction = false;
      } else {
        value = operation;
      }
      if (value != _none) {
        (values ??= List<_Selection>.filled(actions.length, _none))[index] =
            value;
      }
      check?.call();
    }
  } catch (error) {
    if (onAction != null) {
      _assemble(rule, current, selected, index, onAction, validate: false);
      if (awaitingAction) {
        onAction(index, MatcherActionEffect.failed, _failureCode(error));
      }
    }
    rethrow;
  }
  final patch = _assemble(rule, current, selected, actions.length, onAction);
  check?.call();
  return patch;
}

Future<bool> _matches(
  MatcherRule rule,
  CanonicalEvent original,
  MatcherRegexTest? regexTest,
  void Function()? check, [
  void Function(ConditionExplanation)? onExplained,
]) async {
  check?.call();
  final bool result;
  if (onExplained == null) {
    result = await rule.condition.matches(original, regexTest: regexTest);
  } else {
    final explanation = await rule.condition.explain(
      original,
      regexTest: regexTest,
    );
    onExplained(explanation);
    result =
        explanation.matched ??
        (throw MatcherRegexUnavailable(explanation.failureCode!));
  }
  check?.call();
  return result;
}

// Zero selects no value; -1 means a capture/lookup input was missing.
// A positive code either selects an entry or carries a computed text value.
typedef _Selection = ({int code, String? value, String? input});
const _none = (code: 0, value: null, input: null);
const _missing = (code: -1, value: null, input: null);

String? _failureCode(Object error) => switch (error) {
  MatcherRegexUnavailable(:final code) ||
  QueryError(:final code) ||
  EventValidationError(:final code) => code,
  _ => null,
};

FutureOr<_Selection> _select(
  MatcherAction action,
  CanonicalEvent original,
  MatcherCapture capture,
  MatcherQueryPhase? queryPhase,
) {
  switch (action) {
    case MatcherSeverity(:final values):
      final severity = values[original.severity];
      return severity == null
          ? _none
          : (code: severity.index + 1, value: null, input: null);
    case MatcherExtract(:final field, :final pattern, :final group):
      final input = field.read(original);
      if (input == null) return _missing;
      return _captureValue(capture, pattern.dartPattern, input, group);
    case MatcherLocation(:final field, :final entries):
      final input = field.read(original);
      if (input == null) return _missing;
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        if (entry.hostname == input || entry.network?.contains(input) == true) {
          return (code: i + 1, value: null, input: null);
        }
      }
      return _none;
    case MatcherQuery():
      return _queryValue(action, original, queryPhase);
    case MatcherLabel() || MatcherClassify() || MatcherRoute() || MatcherLink():
      return _none;
  }
}

Future<_Selection> _captureValue(
  MatcherCapture capture,
  String pattern,
  String input,
  int group,
) async {
  final value = await capture(pattern, input, group);
  return value == null ? _none : (code: 1, value: value, input: input);
}

Future<_Selection> _queryValue(
  MatcherQuery action,
  CanonicalEvent original,
  MatcherQueryPhase? phase,
) async {
  if (phase == null) throw const QueryError('query_unavailable');
  final value = await phase.evaluate(
    action.target,
    action.template,
    original,
    timeout: action.timeout,
  );
  return value == null ? _none : (code: 1, value: value, input: null);
}

({CanonicalEvent event, Set<String> routes}) _assemble(
  MatcherRule rule,
  CanonicalEvent current,
  _Selection Function(int index, MatcherAction action) selected,
  int actionCount,
  MatcherActionObserver? onAction, {
  bool validate = true,
}) {
  final labels = <String, String>{};
  // The `extract` action that wrote each label still holding its capture, so
  // a capture the patch validation rejects is reported against its action.
  // Kept only for an observer: the pipeline passes none.
  final extracted = onAction == null ? null : <String, int>{};
  // The labels each staged write set, the last writer of each label and of
  // the severity, and the value each write reported, so a write a later
  // action of the rule overwrote is reported as superseded.
  final wrote = onAction == null ? null : <int, List<String>>{};
  final lastWriter = onAction == null ? null : <String, int>{};
  final severityWrites = onAction == null ? null : <int>[];
  final reported = onAction == null ? null : <int, String?>{};
  // Each label a `location` action staged, as its key and `key=value` text,
  // so a partly overwritten lookup can mark the labels that did not survive.
  final staged = onAction == null ? null : <int, List<(String, String)>>{};
  // Each label key the event did not have, in the order the keys were added,
  // and the action behind each added link, so a count over the event's limit
  // is reported against the action that went past it: for a key, its last
  // writer, since an earlier write of the key was overwritten.
  final newKeys = onAction == null ? null : <String>[];
  final linkWriters = onAction == null ? null : <int>[];
  void put(int index, String key, String value) {
    // The pipeline passes no observer and skips the lookups.
    if (newKeys != null &&
        !labels.containsKey(key) &&
        !current.labels.containsKey(key)) {
      newKeys.add(key);
    }
    labels[key] = value;
  }

  void recordWrite(int index, List<String> keys, [String? value]) {
    wrote?[index] = keys;
    for (final key in keys) {
      lastWriter?[key] = index;
    }
    reported?[index] = value;
  }

  // Reports each staged write a later action of the rule overwrote. It runs
  // after the last action and also when an action fails, so the trace of a
  // failed rule still shows which of its earlier writes were overwritten.
  void reportOverwrites() {
    if (onAction == null) return;
    for (final MapEntry(key: index, value: keys) in wrote!.entries) {
      if (keys.every((key) => lastWriter![key] != index)) {
        onAction(index, MatcherActionEffect.superseded, reported![index]);
      } else if (staged![index] case final labels?
          when keys.any((key) => lastWriter![key] != index)) {
        // A lookup some of whose labels survive stays staged; its value
        // marks the labels a later action of the rule overwrote.
        onAction(
          index,
          MatcherActionEffect.staged,
          [
            for (final (key, text) in labels)
              lastWriter![key] == index
                  ? text
                  : '$text (overwritten later in its rule)',
          ].join(', '),
        );
      }
    }
    // Every mapped severity but the last is overwritten.
    for (final (position, index) in severityWrites!.indexed) {
      if (position < severityWrites.length - 1) {
        onAction(index, MatcherActionEffect.superseded, reported![index]);
      }
    }
  }

  final links = <EventLink>[];
  final routes = <String>{};
  EventSeverity? severity;
  for (var index = 0; index < actionCount; index++) {
    final action = rule.actions[index];
    final selectedValue = selected(index, action);
    switch (action) {
      case MatcherLabel(:final key, :final value):
        put(index, key, value);
        extracted?.remove(key);
        if (onAction != null) recordWrite(index, [key]);
        onAction?.call(index, MatcherActionEffect.staged, null);
      case MatcherClassify(:final value):
        put(index, reservedNoiseKey, value.name);
        extracted?.remove(reservedNoiseKey);
        if (onAction != null) recordWrite(index, [reservedNoiseKey]);
        onAction?.call(index, MatcherActionEffect.staged, null);
      case MatcherRoute(:final outputId):
        routes.add(outputId);
        onAction?.call(index, MatcherActionEffect.staged, null);
      case MatcherSeverity():
        final mapped = selectedValue.code == 0
            ? null
            : EventSeverity.values[selectedValue.code - 1];
        severity = mapped ?? severity;
        if (mapped != null) {
          severityWrites?.add(index);
          reported?[index] = mapped.name;
        }
        onAction?.call(
          index,
          mapped == null
              ? MatcherActionEffect.noMapping
              : MatcherActionEffect.staged,
          mapped?.name,
        );
      case MatcherLink(:final link):
        links.add(link);
        linkWriters?.add(index);
        onAction?.call(index, MatcherActionEffect.staged, null);
      case MatcherExtract(:final key) || MatcherQuery(:final key):
        final value = selectedValue.value;
        if (value != null) {
          put(index, key, value);
          extracted?[key] = index;
          if (onAction != null) recordWrite(index, [key], value);
        }
        onAction?.call(
          index,
          switch ((action, selectedValue.code)) {
            (_, > 0) => MatcherActionEffect.staged,
            (MatcherQuery(), _) => MatcherActionEffect.noQueryData,
            (_, -1) => MatcherActionEffect.noInput,
            _ => MatcherActionEffect.noCapture,
          },
          value,
        );
      case MatcherLocation(:final entries):
        if (selectedValue.code <= 0) {
          onAction?.call(
            index,
            selectedValue.code < 0
                ? MatcherActionEffect.noInput
                : MatcherActionEffect.noEntry,
            null,
          );
          continue;
        }
        final entry = entries[selectedValue.code - 1];
        final written = onAction == null ? null : <(String, String)>[];
        if (entry.site case final site?) {
          put(index, 'site', site);
          extracted?.remove('site');
          written?.add(('site', 'site=${_traceValue(site)}'));
        }
        if (entry.environment case final environment?) {
          put(index, 'environment', environment);
          extracted?.remove('environment');
          written?.add((
            'environment',
            'environment=${_traceValue(environment)}',
          ));
        }
        final text = written?.map((label) => label.$2).join(', ');
        if (written != null) {
          recordWrite(index, [for (final (key, _) in written) key], text);
          staged?[index] = written;
        }
        onAction?.call(index, MatcherActionEffect.staged, text);
    }
  }
  reportOverwrites();
  if (!validate ||
      (labels.isEmpty &&
          links.isEmpty &&
          (severity == null || severity == current.severity))) {
    return (event: current, routes: routes);
  }
  final projection = current.toJson();
  if (labels.isNotEmpty) {
    projection['labels'] = {...current.labels, ...labels};
    projection['labels_origin'] = {
      ...current.labelsOrigin,
      for (final key in labels.keys) key: 'matcher',
    };
  }
  if (links.isNotEmpty) {
    projection['links'] = [
      for (final link in [...current.links, ...links])
        <String, Object?>{
          'href': link.href,
          'relation': link.relation,
          'text': ?link.text,
        },
    ];
  }
  if (severity != null) {
    projection['severity'] = 'EVENT_SEVERITY_${severity.name.toUpperCase()}';
  }
  final CanonicalEvent event;
  try {
    event = CanonicalEvent.fromJson(projection);
  } on EventValidationError catch (error) {
    final key = error.path.startsWith('labels.')
        ? error.path.substring('labels.'.length)
        : null;
    // A count over a limit is the action whose label or link went past it.
    // Any other rejection with no single field to blame, such as the event's
    // size, is the failure of the one action the patch holds, if only one.
    final failed =
        switch (error.path) {
          'labels' => switch (newKeys?.elementAtOrNull(
            CanonicalEventBounds.CanonicalEventLabelsLength.max! -
                current.labels.length,
          )) {
            final key? => lastWriter?[key],
            null => null,
          },
          'links' => linkWriters?.elementAtOrNull(
            CanonicalEventBounds.CanonicalEventLinksLength.max! -
                current.links.length,
          ),
          _ => extracted?[key],
        } ??
        _soleWriter(
          lastWriter,
          linkWriters,
          // A severity left at the event's own changes nothing in the patch.
          severity == current.severity ? null : severityWrites,
        );
    if (failed != null) {
      onAction?.call(failed, MatcherActionEffect.failed, error.code);
    }
    rethrow;
  }
  return (event: event, routes: routes);
}

/// The one action whose writes the rejected patch holds, or null when the
/// patch holds the writes of several actions or the trace is off.
///
/// A patch rejected as a whole, such as for its size, is that action's
/// failure when no other action contributed to it.
int? _soleWriter(
  Map<String, int>? lastWriter,
  List<int>? linkWriters,
  List<int>? severityWrites,
) {
  if (lastWriter == null) return null;
  final writers = {
    ...lastWriter.values,
    ...?linkWriters,
    ?severityWrites?.lastOrNull,
  };
  return writers.length == 1 ? writers.single : null;
}

/// The routes in [patch] that no earlier source, baseline or rule supplied.
List<String> routesAddedByPatch(
  Set<String> patch,
  Set<String> baseRoutes,
  Set<String> alreadyAdded,
) => [
  for (final id in patch)
    if (!baseRoutes.contains(id) && !alreadyAdded.contains(id)) id,
];

/// The extra bytes a patch costs when its event is [bytes] long.
///
/// The event is sent as [copies] plus [added] copies, and [cost] bytes are
/// already charged. The pipeline and the simulator share this arithmetic.
int fanoutDelta({
  required int copies,
  required int added,
  required int bytes,
  required int cost,
}) => (copies + added) * bytes - cost;

/// Adds bounded failure diagnostics without changing event identity.
CanonicalEvent withMatcherDiagnostics(
  CanonicalEvent event,
  List<EventEnrichmentError> errors,
) {
  final projection = event.toJson();
  final pipeline = projection['pipeline']! as Map<String, Object?>;
  final previous = pipeline['enrichment_errors'] as List<Object?>?;
  projection['pipeline'] = <String, Object?>{
    ...pipeline,
    'enrichment_errors': [
      ...?previous,
      for (final error in errors)
        {'stage': error.stage, 'code': error.code, 'message': error.message},
    ],
  };
  return CanonicalEvent.fromJson(projection);
}

/// Applies optional matcher patches within one row's remaining fanout budget.
final class MatcherBatch {
  MatcherBatch(
    this._document,
    MatcherRegexRow regex,
    this._optionalRemaining, {
    required int availableBytes,
  }) : _regex = regex,
       _staging = null,
       _beforePatchForTest = null,
       _available = availableBytes;

  /// Applies previously evaluated effects with the commit's optional budget.
  MatcherBatch.staged(
    MatcherStaging staging,
    this._optionalRemaining, {
    required int availableBytes,
    this._beforePatchForTest,
  }) : _document = staging._document,
       _regex = null,
       _staging = staging,
       _available = availableBytes;

  final MatcherDocument _document;
  final MatcherRegexRow? _regex;
  final MatcherStaging? _staging;
  final Duration Function() _optionalRemaining;
  final void Function(String ruleId)? _beforePatchForTest;
  int _available;
  bool _stopped = false;

  /// Room for mandatory incident copies after the accepted alert patches.
  int get remainingBytes => _available;

  /// Failure counts for committed retained events, keyed by rule ID.
  final failures = <String, int>{};

  /// Rules left unattempted during evaluation or unapplied at commit cutoff.
  int unattempted = 0;

  void _check() {
    if (_optionalRemaining() <= Duration.zero) throw const _OptionalCutoff();
  }

  /// Evaluates one retained event and returns its final bytes and extra routes.
  Future<({CanonicalEvent event, Uint8List payload, Set<String> routes})>
  enrich(
    CanonicalEvent original,
    Uint8List baseline,
    Set<String> baseRoutes,
    bool deliverable, {
    int? stagedPosition,
  }) async {
    final rules = _document.rules;
    final staging = _staging;
    if (staging != null && stagedPosition == null) {
      throw StateError('Staged matcher candidate position is required');
    }
    if (_stopped) {
      unattempted += rules.length;
      return (event: original, payload: baseline, routes: const <String>{});
    }
    final routes = <String>{};
    final errors = <EventEnrichmentError>[];
    var event = original;
    var payload = baseline;
    var copies = 1 + (deliverable ? baseRoutes.length : 0);
    var cost = payload.length * copies;
    void fail(String id, String code) {
      failures.update(id, (value) => value + 1, ifAbsent: () => 1);
      errors.add(
        EventEnrichmentError(stage: 'matcher', code: code, message: id),
      );
    }

    for (var i = 0; i < rules.length; i++) {
      if (_optionalRemaining() <= Duration.zero) {
        _stopped = true;
        unattempted += rules.length - i;
        break;
      }
      final rule = rules[i];
      try {
        final ({CanonicalEvent event, Set<String> routes})? patch;
        if (staging == null) {
          final regex = _regex!;
          patch = await applyMatcherRule(
            rule,
            original: original,
            current: event,
            regexTest: regex.matches,
            capture: regex.capture,
            check: _check,
          );
        } else {
          final status = staging._status(stagedPosition!, i);
          if (status == _unstaged) {
            unattempted += rules.length - i;
            break;
          }
          if (status == _noMatch) continue;
          if (status >= _firstFailure) {
            fail(rule.id, staging._error(status));
            continue;
          }
          _beforePatchForTest?.call(rule.id);
          patch = staging._apply(stagedPosition, i, original, event);
        }
        if (patch == null) continue;
        final bytes = identical(patch.event, event)
            ? payload
            : CloudEvent(event: patch.event).toJsonBytes();
        final added = deliverable
            ? routesAddedByPatch(patch.routes, baseRoutes, routes)
            : const <String>[];
        final delta = fanoutDelta(
          copies: copies,
          added: added.length,
          bytes: bytes.length,
          cost: cost,
        );
        _check();
        if (delta > _available) {
          fail(rule.id, 'batch_bound');
          continue;
        }
        _available -= delta;
        cost += delta;
        copies += added.length;
        event = patch.event;
        payload = bytes;
        routes.addAll(added);
      } on _OptionalCutoff {
        fail(rule.id, 'matcher_cutoff');
        _stopped = true;
      } on MatcherRegexUnavailable catch (error) {
        _stopped = _optionalRemaining() <= Duration.zero;
        fail(rule.id, _stopped ? 'matcher_cutoff' : error.code);
      } on EventValidationError catch (error) {
        _stopped = _optionalRemaining() <= Duration.zero;
        fail(rule.id, _stopped ? 'matcher_cutoff' : error.code);
      }
      if (_stopped) {
        unattempted += rules.length - i - 1;
        break;
      }
    }
    if (errors.isNotEmpty && !_stopped) {
      final accepted = <EventEnrichmentError>[];
      final patched = event;
      for (final error in errors) {
        try {
          _check();
          accepted.add(error);
          final withErrors = withMatcherDiagnostics(patched, accepted);
          final bytes = CloudEvent(event: withErrors).toJsonBytes();
          final delta = fanoutDelta(
            copies: copies,
            added: 0,
            bytes: bytes.length,
            cost: cost,
          );
          _check();
          if (delta <= _available) {
            _available -= delta;
            cost += delta;
            event = withErrors;
            payload = bytes;
          } else {
            accepted.removeLast();
          }
        } on EventValidationError {
          accepted.removeLast();
        } on _OptionalCutoff {
          _stopped = true;
          break;
        }
      }
    }
    return (event: event, payload: payload, routes: routes);
  }
}

final class _OptionalCutoff implements Exception {
  const _OptionalCutoff();
}

/// Characters that delimit a location trace detail.
final _traceDelimiters = RegExp(r'[,()"\\]|^\s|\s$');

/// [value] as a location trace detail shows it.
///
/// A value that is empty, holds a comma, a parenthesis, a quote or a
/// backslash, or starts or ends with white space is shown as a JSON string, so
/// it cannot read as a list separator or as the overwrite marker.
String _traceValue(String value) =>
    value.isEmpty || _traceDelimiters.hasMatch(value)
    ? jsonEncode(value)
    : value;
