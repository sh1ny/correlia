import '../event/canonical_event.dart';
import '../event/validation.dart';
import 'matcher_condition.dart';
import 'matcher_regex.dart';
import 'query_client.dart';
import 'query_template.dart';

/// One ordered, immutable matcher rule.
final class MatcherRule {
  const MatcherRule._(
    this.id,
    this.condition,
    this.actions,
    this.queryInputActions,
  );

  /// The unique opaque rule identifier used in failure records.
  final String id;

  /// The predicate evaluated on the original normalized event.
  final MatcherCondition condition;

  /// The validated ordered patch operations.
  final List<MatcherAction> actions;

  /// Positions of the query actions that read original event fields.
  final List<int> queryInputActions;
}

/// The matcher part of an immutable ingest configuration.
final class MatcherDocument {
  const MatcherDocument._(
    this.rules,
    this.snapshotJson,
    this.outputIds,
    this.queryTargets,
    this.hasQueries, [
    this.writesReservedKey,
  ]);

  /// A configuration without matcher rules.
  static const empty = MatcherDocument._([], {}, {}, {}, false);

  /// Rules evaluated in publication order.
  final List<MatcherRule> rules;

  /// The canonical public representation, with free-form text encoded.
  final Map<String, Object?> snapshotJson;

  /// All routes that this matcher document can add.
  final Set<String> outputIds;

  /// The approved destinations for query actions, including unused targets.
  final Map<String, QueryTarget> queryTargets;

  /// Whether any rule uses a target, independent of registry size.
  final bool hasQueries;

  /// Whether this document contributes any content to a snapshot.
  bool get isEmpty => rules.isEmpty && queryTargets.isEmpty;

  /// The field path of the first non-`classify` write to [reservedNoiseKey].
  ///
  /// `null` when no `set_label` or `extract` action targets the reserved key.
  /// Parsing accepts such content, because a restart, a rollback and a pinned
  /// snapshot may still carry it. A caller that treats the document as new
  /// content rejects it with [reservedKeyError]; publication does that only
  /// when no stored snapshot has the same matcher content, and the simulator
  /// does it for every draft.
  final String? writesReservedKey;

  /// Validates an operator document against [outputs].
  static MatcherDocument parse(
    Object? input,
    Set<String> outputs, {
    String runMode = 'production',
    String Function(String reference, String field)? bindQueryBearer,
  }) => _read(
    input,
    outputs,
    persisted: false,
    runMode: runMode,
    bindQueryBearer: bindQueryBearer,
  );

  /// Validates draft rules against only the active published destinations.
  static MatcherDocument parseDraft(
    Object? input,
    Set<String> outputs,
    Map<String, QueryTarget> activeTargets,
  ) => _read(
    input,
    outputs,
    persisted: false,
    runMode: 'production',
    activeTargets: activeTargets,
  );

  /// Reads an encoded document from a pinned public snapshot.
  static MatcherDocument fromSnapshot(
    Object? input,
    Set<String> outputs, {
    String runMode = 'production',
  }) => _read(input, outputs, persisted: true, runMode: runMode);

  /// Reads just the published target registry without parsing active rules.
  static Map<String, QueryTarget> queryTargetsFromSnapshot(
    Object? input, {
    required String runMode,
  }) => switch (input) {
    {'query_targets': final targets} => _readQueryTargets(
      targets,
      runMode: runMode,
      persisted: true,
      bindQueryBearer: null,
    ),
    _ => const {},
  };

  /// Collects valid candidate secret references before publication validation.
  static Iterable<String> queryBearerReferences(Object? input) sync* {
    if (input case {
      'query_targets': final Map<String, Object?> targets,
    } when targets.length <= _nodeLimit) {
      for (final value in targets.values) {
        if (value case {
          'bearer_ref': final String ref,
        } when _queryReference.firstMatch(ref)?.end == ref.length) {
          yield ref;
        }
      }
    }
  }

  static MatcherDocument _read(
    Object? input,
    Set<String> outputs, {
    required bool persisted,
    required String runMode,
    String Function(String reference, String field)? bindQueryBearer,
    Map<String, QueryTarget>? activeTargets,
  }) {
    final hasRegistry =
        input is Map<String, Object?> && input.containsKey('query_targets');
    if (hasRegistry && activeTargets != null) {
      _bad('matcher.query_targets', 'draft_target_registry');
    }
    final root = _object(input, {
      'language',
      'version',
      'rules',
      if (hasRegistry) 'query_targets',
    }, 'matcher');
    if (root['language'] != 'matcher') _bad('matcher.language', 'language');
    if (root['version'] is! int || root['version'] != 1) {
      _bad('matcher.version', 'version');
    }
    String? reserved;
    var nodes = 0;
    void measure(Object? node, int depth) {
      if (++nodes > _nodeLimit || depth > 16) _bad('matcher', 'shape_bound');
      if (node is Map<String, Object?>) {
        for (final value in node.values) {
          measure(value, depth + 1);
        }
      } else if (node is List<Object?>) {
        for (final value in node) {
          measure(value, depth + 1);
        }
      }
    }

    measure(root, 1);
    final targets =
        activeTargets ??
        (hasRegistry
            ? _readQueryTargets(
                root['query_targets'],
                runMode: runMode,
                persisted: persisted,
                bindQueryBearer: bindQueryBearer,
              )
            : const <String, QueryTarget>{});
    final rules = _list(root['rules'], 'matcher.rules');
    if (rules.isEmpty && targets.isEmpty) return empty;
    final buffer = <MatcherRule>[];
    final public = <Map<String, Object?>>[];
    final ids = <String>{};
    final routes = <String>{};
    var hasQueries = false;
    for (final (index, value) in rules.indexed) {
      final field = 'matcher.rules[$index]';
      final rule = _object(value, {'id', 'when', 'actions'}, field);
      final id = rule['id'];
      if (id is! String || !_identifier.hasMatch(id)) {
        _bad('$field.id', 'identifier');
      }
      if (!ids.add(id)) _bad('$field.id', 'duplicate');
      final conditionJson = _conditionText(
        rule['when'],
        persisted ? decodeMatcherText : (s) => s,
      );
      final condition = _checked(
        '$field.when',
        () => MatcherCondition.parse(conditionJson),
      );
      final actions = <MatcherAction>[];
      List<int>? queryInputActions;
      final encodedActions = <Map<String, Object?>>[];
      for (final (i, action) in _list(
        rule['actions'],
        '$field.actions',
      ).indexed) {
        final actionField = '$field.actions[$i]';
        final (decoded, encoded) = _parseAction(
          action,
          actionField,
          persisted,
          targets,
        );
        if (decoded case MatcherQuery(:final template)) {
          hasQueries = true;
          if (template.hasInputs) (queryInputActions ??= <int>[]).add(i);
        }
        if (decoded case MatcherRoute(:final outputId)) {
          if (!outputs.contains(outputId)) {
            throw MatcherDocumentError(
              '$actionField.output_id',
              'unknown_output',
              missingOutputId: outputId,
            );
          }
          routes.add(outputId);
        }
        if (decoded case MatcherLabel(:final key) || MatcherExtract(:final key)
            when key == reservedNoiseKey) {
          reserved ??= '$actionField.key';
        }
        actions.add(decoded);
        encodedActions.add(encoded);
      }
      if (actions.isEmpty) _bad('$field.actions', 'empty');
      buffer.add(
        MatcherRule._(
          id,
          condition,
          List.unmodifiable(actions),
          queryInputActions == null
              ? const []
              : List.unmodifiable(queryInputActions),
        ),
      );
      public.add(
        Map.unmodifiable({
          'id': id,
          'when': _conditionText(conditionJson, encodeMatcherText),
          'actions': List<Map<String, Object?>>.unmodifiable(encodedActions),
        }),
      );
    }
    final snapshot = Map<String, Object?>.unmodifiable({
      'language': 'matcher',
      'version': 1,
      'rules': List<Map<String, Object?>>.unmodifiable(public),
      if (hasRegistry && targets.isNotEmpty)
        'query_targets': Map<String, Map<String, Object?>>.unmodifiable({
          for (final MapEntry(:key, :value) in targets.entries)
            key: _queryTargetJson(value),
        }),
    });
    // Each bound target can add one derived commitment node. In that case
    // the public form must still fit the same limit as a loaded snapshot.
    if (!persisted && hasRegistry && nodes + targets.length > _nodeLimit) {
      nodes = 0;
      measure(snapshot, 1);
    }
    return MatcherDocument._(
      List.unmodifiable(buffer),
      snapshot,
      Set.unmodifiable(routes),
      targets,
      hasQueries,
      reserved,
    );
  }
}

/// A validation error safe to surface without echoing the rule's data.
final class MatcherDocumentError implements Exception {
  const MatcherDocumentError(this.field, this.code, {this.missingOutputId});

  /// The fixed field path or numeric rule/action position.
  final String field;

  /// The validation failure class.
  final String code;

  /// The validated UUID of the missing route, when applicable.
  final String? missingOutputId;
}

/// The label key that only the `classify` action may write in new content.
const reservedNoiseKey = 'correlia.noise_class';

/// The closed vocabulary of the `classify` action.
enum NoiseClass {
  /// A liveness signal such as a watchdog alert.
  heartbeat,

  /// A notice that needs no action.
  informational,

  /// A synthetic or test event.
  test,

  /// An object that keeps changing state.
  flapping,

  /// An event from planned maintenance.
  maintenance,
}

/// The failure code of a `classify` value outside [NoiseClass], listing the set.
final noiseClassCode =
    'value_not_in:${NoiseClass.values.map((c) => c.name).join(',')}';

/// The failure code of a new write to [reservedNoiseKey] by another action.
const reservedKeyCode =
    'reserved_key:correlia.noise_class;use_classify_or_rename_the_label';

/// The error for a non-`classify` write to [reservedNoiseKey] at [field].
MatcherDocumentError reservedKeyError(String field) =>
    MatcherDocumentError(field, reservedKeyCode);

final _identifier = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');
final _labelKey = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.:/-]{0,127}$');

Never _bad(String field, String code) =>
    throw MatcherDocumentError(field, code);

T _checked<T>(String field, T Function() parse) {
  try {
    return parse();
  } on FormatException catch (error) {
    _bad(field, error.message);
  } on EventValidationError catch (error) {
    _bad(field, error.code);
  }
}

Map<String, Object?> _object(Object? input, Set<String> keys, String field) {
  if (input is! Map<String, Object?> ||
      input.length != keys.length ||
      !input.keys.every(keys.contains)) {
    _bad(field, 'shape');
  }
  return input;
}

List<Object?> _list(Object? input, String field) {
  if (input is! List<Object?>) _bad(field, 'list');
  return input;
}

const _nodeLimit = 1024;

Map<String, QueryTarget> _readQueryTargets(
  Object? input, {
  required String runMode,
  required bool persisted,
  required String Function(String, String)? bindQueryBearer,
}) {
  const registry = 'matcher.query_targets';
  if (input is! Map<String, Object?>) _bad(registry, 'shape');
  if (input.length > _nodeLimit) _bad(registry, 'shape_bound');
  final targets = <String, QueryTarget>{};
  for (final MapEntry(:key, :value) in input.entries) {
    if (_identifier.firstMatch(key)?.end != key.length) {
      _bad(registry, 'identifier');
    }
    final path = '$registry.$key';
    if (value is! Map<String, Object?>) _bad(path, 'shape');
    final withBearer = value.containsKey('bearer_ref');
    final withHeader = value.containsKey('tenant_header');
    _object(value, {
      'url',
      if (withBearer) ...{'bearer_ref', if (persisted) 'bearer_commitment'},
      if (withHeader) 'tenant_header',
    }, path);
    final url = value['url'];
    if (url is! String) _bad('$path.url', 'query_target_url');
    QueryTenantHeader? header;
    if (withHeader) {
      final raw = value['tenant_header'];
      if (raw is! Map<String, Object?> || raw.length != 1) {
        _bad('$path.tenant_header', 'query_tenant_header');
      }
      final entry = raw.entries.single;
      final text = entry.value;
      if (text is! String) _bad('$path.tenant_header', 'query_tenant_header');
      header = (name: entry.key.toLowerCase(), value: text);
    }
    QueryBearer? bearer;
    if (withBearer) {
      final ref = value['bearer_ref'];
      final field = '$path.bearer_ref';
      if (ref is! String ||
          _queryReference.firstMatch(ref)?.end != ref.length) {
        _bad(field, 'reference');
      }
      final commitment = persisted
          ? value['bearer_commitment']
          : bindQueryBearer?.call(ref, field);
      if (commitment is! String ||
          _keyedCommitment.firstMatch(commitment)?.end != commitment.length) {
        _bad(field, 'query_bearer_commitment');
      }
      bearer = (reference: ref, commitment: commitment);
    }
    try {
      targets[key] = QueryTarget(
        url,
        runMode: runMode,
        bearer: bearer,
        tenantHeader: header,
      );
    } on QueryError catch (error) {
      final field = switch (error.code) {
        'query_tenant_header' => 'tenant_header',
        'query_bearer_https' => 'bearer_ref',
        _ => 'url',
      };
      _bad('$path.$field', error.code);
    }
  }
  return Map.unmodifiable(targets);
}

final _queryReference = RegExp(r'^[A-Za-z0-9_.-]{1,128}$');
final _keyedCommitment = RegExp(r'^hmac-sha256:[0-9a-f]{64}$');

Map<String, Object?> _queryTargetJson(QueryTarget target) => Map.unmodifiable({
  'url': target.uri.toString(),
  if (target.bearer case (:final reference, :final commitment)) ...{
    'bearer_ref': reference,
    'bearer_commitment': commitment,
  },
  if (target.tenantHeader case (:final name, :final value))
    'tenant_header': Map<String, String>.unmodifiable({name: value}),
});

Object? _conditionText(
  Object? value,
  String Function(String) transform,
) => switch (value) {
  <String, Object?>{'field': final field} => Map<String, Object?>.unmodifiable({
    for (final entry in value.entries)
      entry.key: switch ((entry.key, entry.value)) {
        ('value', final String text) => transform(text),
        ('value', final List<Object?> items) => List<Object?>.unmodifiable([
          for (final item in items) item is String ? transform(item) : item,
        ]),
        ('field', _) when field is String => transform(field),
        _ => entry.value,
      },
  }),
  final Map<String, Object?> map => Map<String, Object?>.unmodifiable({
    for (final entry in map.entries)
      entry.key: _conditionText(entry.value, transform),
  }),
  final List<Object?> list => List<Object?>.unmodifiable([
    for (final item in list) _conditionText(item, transform),
  ]),
  _ => value,
};

/// One staged mutation or route request in a matcher rule.
sealed class MatcherAction {
  const MatcherAction();
}

/// Writes an operator-defined label.
final class MatcherLabel extends MatcherAction {
  const MatcherLabel(this.key, this.value);
  final String key;
  final String value;
}

/// Sets the reserved noise class hint from the closed vocabulary.
final class MatcherClassify extends MatcherAction {
  const MatcherClassify(this.value);
  final NoiseClass value;
}

/// Adds one validated output UUID to the allowed source routes.
final class MatcherRoute extends MatcherAction {
  const MatcherRoute(this.outputId);
  final String outputId;
}

/// Maps original severity values to a replacement severity.
final class MatcherSeverity extends MatcherAction {
  const MatcherSeverity(this.values);
  final Map<EventSeverity, EventSeverity> values;
}

/// Adds a validated runbook or dashboard link.
final class MatcherLink extends MatcherAction {
  const MatcherLink(this.link);
  final EventLink link;
}

/// Extracts one capture from a validated text field into a label.
final class MatcherExtract extends MatcherAction {
  const MatcherExtract(this.field, this.pattern, this.group, this.key);
  final MatcherTextField field;
  final MatcherRegex pattern;
  final int group;
  final String key;
}

/// Writes one finite instant-query sample to a label.
final class MatcherQuery extends MatcherAction {
  const MatcherQuery(this.target, this.template, this.key, this.timeout);

  /// The immutable destination and optional credential binding.
  final QueryTarget target;

  /// The compiled expression, rendered from the original normalized event.
  final MatcherQueryTemplate template;

  /// The destination label key.
  final String key;

  /// The action's individual deadline, within the phase budget.
  final Duration timeout;
}

/// Writes site and environment labels for matching host names or addresses.
final class MatcherLocation extends MatcherAction {
  const MatcherLocation(this.field, this.entries);
  final MatcherTextField field;
  final List<MatcherLocationEntry> entries;
}

/// One ordered location mapping, using a host name or a CIDR.
final class MatcherLocationEntry {
  const MatcherLocationEntry(
    this.hostname,
    this.network,
    this.site,
    this.environment,
  );
  final String? hostname;
  final MatcherNetwork? network;
  final String? site;
  final String? environment;
}

(MatcherAction, Map<String, Object?>) _parseAction(
  Object? input,
  String field,
  bool persisted,
  Map<String, QueryTarget> targets,
) {
  if (input is! Map<String, Object?> || input['type'] is! String) {
    _bad(field, 'shape');
  }
  final encoded = Map<String, Object?>.of(input);
  String text(String key, {int max = 1024}) {
    final raw = input[key];
    if (raw is! String) _bad('$field.$key', 'text');
    final decoded = _checked(
      '$field.$key',
      () => persisted ? decodeMatcherText(raw) : raw,
    );
    _checked(
      '$field.$key',
      () => validateText(decoded, '$field.$key', max: max),
    );
    encoded[key] = encodeMatcherText(decoded);
    return decoded;
  }

  String labelKey() {
    final key = text('key', max: 128);
    if (!_labelKey.hasMatch(key)) _bad('$field.key', 'label_key');
    return key;
  }

  EventSeverity severity(Object? raw) {
    for (final value in EventSeverity.values) {
      if (raw == value.name) return value;
    }
    return _bad('$field.values', 'severity');
  }

  MatcherAction result;
  switch (input['type']) {
    case 'set_label':
      _object(input, {'type', 'key', 'value'}, field);
      result = MatcherLabel(labelKey(), text('value', max: 1024));
    case 'classify':
      if (!input.containsKey('value')) _bad('$field.value', noiseClassCode);
      _object(input, {'type', 'value'}, field);
      final raw = input['value'];
      final noise = NoiseClass.values.where((c) => c.name == raw).firstOrNull;
      if (noise == null) _bad('$field.value', noiseClassCode);
      result = MatcherClassify(noise);
    case 'tag':
      _object(input, {'type', 'key'}, field);
      final key = 'tags.${labelKey()}';
      if (key.length > 128) _bad('$field.key', 'label_key');
      result = MatcherLabel(key, 'true');
    case 'owner' || 'team':
      _object(input, {'type', 'value'}, field);
      result = MatcherLabel(input['type']! as String, text('value'));
    case 'route':
      _object(input, {'type', 'output_id'}, field);
      final id = input['output_id'];
      if (id is! String) _bad('$field.output_id', 'uuid');
      _checked('$field.output_id', () => validateUuid(id, '$field.output_id'));
      result = MatcherRoute(id);
    case 'map_severity':
      _object(input, {'type', 'values'}, field);
      final map = input['values'];
      if (map is! Map<String, Object?> || map.isEmpty) {
        _bad('$field.values', 'shape');
      }
      encoded['values'] = Map<String, Object?>.unmodifiable(map);
      result = MatcherSeverity(
        Map.unmodifiable({
          for (final entry in map.entries)
            severity(entry.key): severity(entry.value),
        }),
      );
    case 'link':
      final keys = {
        'type',
        'href',
        'relation',
        if (input.containsKey('text')) 'text',
      };
      _object(input, keys, field);
      final rel = input['relation'];
      if (rel != 'runbook' && rel != 'dashboard') {
        _bad('$field.relation', 'link_relation');
      }
      result = MatcherLink(
        _checked(
          field,
          () => EventLink(
            href: text('href', max: 2048),
            relation: rel! as String,
            text: input.containsKey('text') ? text('text') : null,
          ),
        ),
      );
    case 'extract':
      _object(input, {'type', 'field', 'pattern', 'group', 'key'}, field);
      final source = _checked(
        '$field.field',
        () => MatcherTextField.parse(text('field', max: 256)),
      );
      final pattern = _checked(
        '$field.pattern',
        () => MatcherRegex.parse(text('pattern', max: 256)),
      );
      final group = input['group'];
      if (group is! int || group < 0 || group > pattern.groupCount) {
        _bad('$field.group', 'group');
      }
      result = MatcherExtract(source, pattern, group, labelKey());
    case 'query':
      final hasTimeout = input.containsKey('timeout_ms');
      _object(input, {
        'type',
        'target',
        'expr',
        'key',
        if (hasTimeout) 'timeout_ms',
      }, field);
      final target = targets[input['target']];
      if (target == null) _bad('$field.target', 'unknown_query_target');
      final key = labelKey();
      if (key == reservedNoiseKey) _bad('$field.key', reservedKeyCode);
      final ms = hasTimeout
          ? input['timeout_ms']
          : defaultQueryDeadline.inMilliseconds;
      if (ms is! int || ms < 1 || ms > maxQueryDeadline.inMilliseconds) {
        _bad('$field.timeout_ms', 'query_timeout_config');
      }
      if (ms == defaultQueryDeadline.inMilliseconds) {
        encoded.remove('timeout_ms');
      }
      final expression = text('expr', max: queryFormByteLimit);
      if (expression.isEmpty) _bad('$field.expr', 'query_template_empty');
      try {
        result = MatcherQuery(
          target,
          MatcherQueryTemplate.parse(expression),
          key,
          Duration(milliseconds: ms),
        );
      } on QueryTemplateError catch (error) {
        _bad('$field.expr', error.code);
      }
    case 'location':
      _object(input, {'type', 'field', 'entries'}, field);
      final source = _checked(
        '$field.field',
        () => MatcherTextField.parse(text('field', max: 256)),
      );
      final entries = <MatcherLocationEntry>[];
      final publicEntries = <Map<String, Object?>>[];
      for (final (index, raw) in _list(
        input['entries'],
        '$field.entries',
      ).indexed) {
        final path = '$field.entries[$index]';
        if (raw is! Map<String, Object?>) _bad(path, 'shape');
        final host = raw.containsKey('hostname');
        final cidr = raw.containsKey('cidr');
        final site = raw.containsKey('site');
        final environment = raw.containsKey('environment');
        if (host == cidr || (!site && !environment)) _bad(path, 'shape');
        _object(raw, {
          if (host) 'hostname' else 'cidr',
          if (site) 'site',
          if (environment) 'environment',
        }, path);
        final readable = <String, String>{};
        for (final entry in raw.entries) {
          final rawValue = entry.value;
          if (rawValue is! String) _bad(path, 'text');
          final value = _checked(
            path,
            () => persisted ? decodeMatcherText(rawValue) : rawValue,
          );
          _checked(path, () => validateText(value, path, min: 1, max: 1024));
          readable[entry.key] = value;
        }
        publicEntries.add(
          Map.unmodifiable(
            readable.map((k, v) => MapEntry(k, encodeMatcherText(v))),
          ),
        );
        entries.add(
          MatcherLocationEntry(
            readable['hostname'],
            ifNetwork(readable['cidr'], path),
            readable['site'],
            readable['environment'],
          ),
        );
      }
      if (entries.isEmpty) _bad('$field.entries', 'empty');
      encoded['entries'] = List<Map<String, Object?>>.unmodifiable(
        publicEntries,
      );
      result = MatcherLocation(source, List.unmodifiable(entries));
    default:
      _bad('$field.type', 'action_type');
  }
  return (result, Map.unmodifiable(encoded));
}

MatcherNetwork? ifNetwork(String? value, String path) =>
    value == null ? null : _checked(path, () => MatcherNetwork.parse(value));
