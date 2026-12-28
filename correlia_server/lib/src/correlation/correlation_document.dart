import 'dart:convert';

import '../event/identity.dart';
import '../matcher/matcher_condition.dart';
import '../matcher/matcher_regex.dart';
import 'correlation_policy.dart';
import 'group_key.dart';

/// A correlation validation error without any raw input values.
final class CorrelationDocumentError implements Exception {
  const CorrelationDocumentError(this.field, this.code);

  /// The configuration path of the invalid input.
  final String field;

  /// A stable validation error code.
  final String code;
}

/// A grouping expression resolved by one rule.
final class CorrelationGrouping {
  const CorrelationGrouping._(this.selectors, this.acrossNamespaces);

  /// The selectors in the tuple's canonical order.
  final List<GroupSelector> selectors;

  /// Whether the grouping discards the event namespace.
  final bool acrossNamespaces;
}

/// One immutable, independently evaluated correlation rule.
final class CorrelationRule {
  const CorrelationRule._(
    this.id,
    this.team,
    this.priority,
    this.condition,
    this.grouping,
    this.threshold,
    this._admission,
    this.reopenSeconds,
  );

  /// The ID that scopes this rule's groups across configuration revisions.
  final String id;

  /// The registered team key that new incidents of this rule belong to.
  final String? team;

  /// The rule's evaluation priority; higher numbers run first.
  final int priority;

  /// The predicate over the canonical event after enrichment.
  final MatcherCondition condition;

  /// The grouping applied when the condition matches.
  final CorrelationGrouping grouping;

  /// The threshold policy of this rule version.
  final CorrelationThreshold threshold;

  final CorrelationAdmission _admission;

  /// How long after an automatic resolve, in observed seconds, a matching
  /// firing alert can reopen the incident; 0 turns reopening off.
  final int reopenSeconds;

  /// The optional observed age cap for admitting a new member.
  int? get maxOpenSeconds => _admission.maxOpenSeconds;

  /// Decides whether a candidate can use the incident's current group.
  AdmissionDecision admission({
    required EventTimestamp openedAt,
    required EventTimestamp candidateObservedAt,
    required bool alreadyActive,
  }) => _admission.decide(
    openedAt: openedAt,
    candidateObservedAt: candidateObservedAt,
    alreadyActive: alreadyActive,
  );
}

/// A validated correlation section and its canonical persisted form.
final class CorrelationDocument {
  const CorrelationDocument._(this.rules, this.snapshotJson);

  /// The absence of configured correlation rules.
  static const empty = CorrelationDocument._([], {});

  /// The reopen window of a rule that does not set `reopen_seconds`.
  static const defaultReopenSeconds = 300;

  /// Rules in descending priority, with ties in original file order.
  final List<CorrelationRule> rules;

  /// The immutable, normalized section to put in public snapshot JSON.
  final Map<String, Object?> snapshotJson;

  /// Whether this section is omitted from a persisted snapshot.
  bool get isEmpty => rules.isEmpty;

  /// Parses authored correlation JSON or the canonical stored equivalent.
  ///
  /// `reopen_seconds` defaults to [defaultReopenSeconds] and the canonical
  /// content omits it at that value, so a snapshot published before the field
  /// existed keeps its bytes and ID and reads as the default.
  static CorrelationDocument parse(Object? input, {bool fromSnapshot = false}) {
    var nodes = 0;
    void measure(Object? node, int depth) {
      if (++nodes > 4096 || depth > 20) _bad('correlation', 'shape_bound');
      switch (node) {
        case Map<String, Object?>():
          for (final value in node.values) {
            measure(value, depth + 1);
          }
        case List<Object?>():
          for (final value in node) {
            measure(value, depth + 1);
          }
      }
    }

    final root = _object(input, const {
      'language',
      'version',
      'rules',
    }, 'correlation');
    if (root['language'] != 'matcher') _bad('correlation.language', 'language');
    if (root['version'] is! int || root['version'] != 1) {
      _bad('correlation.version', 'version');
    }
    final rawRules = _list(root['rules'], 'correlation.rules', min: 0, max: 32);
    if (rawRules.isEmpty) return empty;
    measure(root, 1);
    final ids = <String>{};
    final parsed = <(int, CorrelationRule)>[];
    final groupings = <String, CorrelationGrouping>{};
    final encoded = <Map<String, Object?>>[];
    for (final (index, value) in rawRules.indexed) {
      final field = 'correlation.rules[$index]';
      final rule = _object(value, const {
        'id',
        'team',
        'priority',
        'when',
        'group_by',
        'threshold',
        'max_open_seconds',
        'reopen_seconds',
      }, field);
      final id = rule['id'];
      if (id is! String || !_identifier.hasMatch(id)) {
        _bad('$field.id', 'identifier');
      }
      if (!ids.add(id)) _bad('$field.id', 'duplicate');
      final team = rule.containsKey('team')
          ? _team(rule['team'], '$field.team')
          : null;
      final priority = rule.containsKey('priority')
          ? _number(rule['priority'], '$field.priority', min: -2147483648)
          : 0;
      final conditionField = '$field.when';
      final MatcherCondition condition;
      final Object? conditionJson;
      try {
        conditionJson = fromSnapshot
            ? transformMatcherConditionText(rule['when'], decodeMatcherText)
            : rule['when'];
        condition = MatcherCondition.parse(conditionJson);
      } on EventValidationError catch (error) {
        _bad(conditionField, error.code);
      } on FormatException {
        _bad(conditionField, 'matcher_encoding');
      }
      final (grouping, groupJson) = _group(
        rule['group_by'],
        '$field.group_by',
        fromSnapshot: fromSnapshot,
      );
      final (threshold, thresholdJson) = _threshold(
        rule['threshold'],
        '$field.threshold',
        fromSnapshot: fromSnapshot,
      );
      final cap = rule.containsKey('max_open_seconds')
          ? _number(rule['max_open_seconds'], '$field.max_open_seconds')
          : null;
      final reopen = rule.containsKey('reopen_seconds')
          ? _number(rule['reopen_seconds'], '$field.reopen_seconds', min: 0)
          : defaultReopenSeconds;
      parsed.add((
        index,
        CorrelationRule._(
          id,
          team,
          priority,
          condition,
          groupings.putIfAbsent(jsonEncode(groupJson), () => grouping),
          threshold,
          CorrelationAdmission(cap),
          reopen,
        ),
      ));
      encoded.add(
        Map.unmodifiable({
          'id': id,
          'team': ?team,
          'priority': priority,
          'when': transformMatcherConditionText(
            conditionJson,
            encodeMatcherText,
          ),
          'group_by': groupJson,
          'threshold': thresholdJson,
          'max_open_seconds': ?cap,
          if (reopen != defaultReopenSeconds) 'reopen_seconds': reopen,
        }),
      );
    }
    parsed.sort((a, b) {
      final byPriority = b.$2.priority.compareTo(a.$2.priority);
      return byPriority == 0 ? a.$1.compareTo(b.$1) : byPriority;
    });
    final snapshot = Map<String, Object?>.unmodifiable({
      'language': 'matcher',
      'version': 1,
      'rules': List<Map<String, Object?>>.unmodifiable(encoded),
    });
    // Materialized defaults also count. Publication must not create a
    // snapshot that exceeds the reader's bound.
    if (!fromSnapshot) {
      nodes = 0;
      measure(snapshot, 1);
    }
    return CorrelationDocument._(
      List.unmodifiable(parsed.map((entry) => entry.$2)),
      snapshot,
    );
  }
}

final _identifier = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');
const _host = 'identity_fields.host';
const _service = 'identity_fields.service';

(CorrelationGrouping, Map<String, Object?>) _group(
  Object? input,
  String field, {
  required bool fromSnapshot,
}) {
  final raw = _object(input, const {
    'kind',
    'fields',
    'field',
    'keys',
    'across_namespaces',
  }, field);
  final kind = raw['kind'];
  final (selectors, across, normalized) = switch (kind) {
    'fields' => _explicitGroup(raw, field, fromSnapshot: fromSnapshot),
    'same_host' => _oneGroup(
      raw,
      field,
      kind as String,
      _host,
      allowShared: false,
      fromSnapshot: fromSnapshot,
    ),
    'same_service' => _oneGroup(
      raw,
      field,
      kind as String,
      _service,
      allowShared: true,
      fromSnapshot: fromSnapshot,
    ),
    'same_labels' => _labelGroup(raw, field, fromSnapshot: fromSnapshot),
    _ => _bad('$field.kind', 'group_kind'),
  };
  return (
    CorrelationGrouping._(List.unmodifiable(selectors), across),
    Map.unmodifiable(normalized),
  );
}

typedef _GroupConfiguration = (List<GroupSelector>, bool, Map<String, Object?>);

_GroupConfiguration _explicitGroup(
  Map<String, Object?> raw,
  String field, {
  required bool fromSnapshot,
}) {
  _keys(raw, const {'kind', 'fields'}, field);
  final paths = _list(raw['fields'], '$field.fields', min: 1, max: 8);
  final selectors = <GroupSelector>[];
  final names = <String>{};
  for (final (index, value) in paths.indexed) {
    final at = '$field.fields[$index]';
    final selector = _selector(_selectorText(value, at, fromSnapshot), at);
    if (!names.add(selector.path)) _bad(at, 'duplicate');
    selectors.add(selector);
  }
  return (
    selectors,
    false,
    {
      'kind': 'fields',
      'fields': List<String>.unmodifiable(
        selectors.map((s) => encodeMatcherText(s.path)),
      ),
    },
  );
}

_GroupConfiguration _oneGroup(
  Map<String, Object?> raw,
  String field,
  String kind,
  String fallback, {
  required bool allowShared,
  required bool fromSnapshot,
}) {
  _keys(raw, {'kind', 'field', if (allowShared) 'across_namespaces'}, field);
  final selector = _selector(
    _selectorText(
      raw.containsKey('field') ? raw['field'] : fallback,
      '$field.field',
      fromSnapshot,
    ),
    '$field.field',
  );
  final across = allowShared && _scope(raw, field);
  return (
    [selector],
    across,
    {
      'kind': kind,
      'field': encodeMatcherText(selector.path),
      if (allowShared) 'across_namespaces': across,
    },
  );
}

_GroupConfiguration _labelGroup(
  Map<String, Object?> raw,
  String field, {
  required bool fromSnapshot,
}) {
  _keys(raw, const {'kind', 'keys', 'across_namespaces'}, field);
  final paths = _list(raw['keys'], '$field.keys', min: 1, max: 8);
  final selectors = <(List<int>, GroupSelector)>[];
  final keys = <String>{};
  for (final (index, value) in paths.indexed) {
    final at = '$field.keys[$index]';
    final key = _selectorText(value, at, fromSnapshot);
    if (!keys.add(key)) _bad(at, 'duplicate');
    final selector = _selector('labels.$key', at);
    selectors.add((utf8.encode(key), selector));
  }
  selectors.sort((a, b) => _compareBytes(a.$1, b.$1));
  final ordered = [for (final (_, selector) in selectors) selector];
  final across = _scope(raw, field);
  return (
    ordered,
    across,
    {
      'kind': 'same_labels',
      'keys': List<String>.unmodifiable(
        ordered.map(
          (s) => encodeMatcherText(s.path.substring('labels.'.length)),
        ),
      ),
      'across_namespaces': across,
    },
  );
}

int _compareBytes(List<int> a, List<int> b) {
  final commonLength = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < commonLength; i++) {
    final comparison = a[i] - b[i];
    if (comparison != 0) return comparison;
  }
  return a.length - b.length;
}

bool _scope(Map<String, Object?> raw, String field) {
  if (!raw.containsKey('across_namespaces')) return false;
  final value = raw['across_namespaces'];
  if (value is! bool) _bad('$field.across_namespaces', 'bool');
  return value;
}

(CorrelationThreshold, Map<String, Object?>) _threshold(
  Object? input,
  String field, {
  required bool fromSnapshot,
}) {
  final raw = _object(input, const {'count', 'unit', 'host_field'}, field);
  final count = _number(raw['count'], '$field.count');
  final unit = raw.containsKey('unit')
      ? switch (raw['unit']) {
          'distinct_active_alerts' => ThresholdUnit.distinctActiveAlerts,
          'distinct_hosts' => ThresholdUnit.distinctHosts,
          'observations' => ThresholdUnit.observations,
          _ => _bad('$field.unit', 'threshold_unit'),
        }
      : ThresholdUnit.distinctActiveAlerts;
  if (unit != ThresholdUnit.distinctHosts && raw.containsKey('host_field')) {
    _bad('$field.host_field', 'unexpected_field');
  }
  final host = unit == ThresholdUnit.distinctHosts
      ? _selector(
          _selectorText(
            raw.containsKey('host_field') ? raw['host_field'] : _host,
            '$field.host_field',
            fromSnapshot,
          ),
          '$field.host_field',
        )
      : null;
  return (
    CorrelationThreshold(count, unit, hostField: host),
    Map.unmodifiable({
      'count': count,
      'unit': unit.wire,
      if (host != null) 'host_field': encodeMatcherText(host.path),
    }),
  );
}

// JSONB readers cast the whole public snapshot, including the selectors.
// Use the reversible encoding already used for matcher condition strings.
String _selectorText(Object? raw, String field, bool fromSnapshot) {
  if (raw is! String) _bad(field, 'selector_field');
  if (!fromSnapshot) return raw;
  try {
    return decodeMatcherText(raw);
  } on FormatException {
    _bad(field, 'matcher_encoding');
  }
}

GroupSelector _selector(String raw, String field) {
  try {
    return GroupSelector.parse(raw);
  } on EventValidationError catch (error) {
    _bad(field, error.code);
  }
}

/// Checks the form of a team key. Publication checks that the team exists.
String _team(Object? raw, String field) {
  if (raw is! String ||
      raw.isEmpty ||
      // A surrogate here has no partner. PostgreSQL text cannot hold NUL.
      raw.runes.any((r) => r == 0 || r >= 0xd800 && r <= 0xdfff)) {
    _bad(field, 'invalid_team');
  }
  return raw;
}

int _number(Object? raw, String field, {int min = 1}) {
  if (raw is! int || raw < min || raw > 2147483647) {
    _bad(field, 'integer_range');
  }
  return raw;
}

List<Object?> _list(
  Object? raw,
  String field, {
  required int min,
  required int max,
}) {
  if (raw is! List<Object?> || raw.length < min || raw.length > max) {
    _bad(field, 'list_bound');
  }
  return raw;
}

Map<String, Object?> _object(Object? raw, Set<String> allowed, String field) {
  if (raw is! Map<String, Object?>) _bad(field, 'object');
  _keys(raw, allowed, field);
  return raw;
}

void _keys(Map<String, Object?> raw, Set<String> allowed, String field) {
  if (raw.keys.any((key) => !allowed.contains(key))) {
    _bad(field, 'unexpected_field');
  }
}

Never _bad(String field, String code) =>
    throw CorrelationDocumentError(field, code);
