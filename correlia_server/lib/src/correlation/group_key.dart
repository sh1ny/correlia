import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../event/canonical_event.dart';
import '../event/identity.dart';
import '../event_generated/correlia/event/v1/event_bounds.dart';

enum _SelectorMap { identityFields, labels, resource }

/// A field available to group keys and distinct-host counting.
final class GroupSelector {
  const GroupSelector._(this.path, this._map, this._key);

  /// Parses a path in the grouping catalog, or throws a field error.
  factory GroupSelector.parse(String path) {
    final separator = path.indexOf('.');
    final selected = separator < 0 ? '' : path.substring(0, separator);
    final (source, bound) = switch (selected) {
      'identity_fields' => (
        _SelectorMap.identityFields,
        CanonicalEventBounds.CanonicalEventIdentityFieldsKeyLength,
      ),
      'labels' => (
        _SelectorMap.labels,
        CanonicalEventBounds.CanonicalEventLabelsKeyLength,
      ),
      'resource' => (
        _SelectorMap.resource,
        CanonicalEventBounds.CanonicalEventResourceKeyLength,
      ),
      _ => throw const EventFieldError('selector', 'selector_field'),
    };
    final key = path.substring(separator + 1);
    validateText(key, 'selector', min: bound.min!, max: bound.max!);
    return GroupSelector._(path, source, key);
  }

  /// The canonical field path.
  final String path;
  final _SelectorMap _map;
  final String _key;

  /// Reads the field without substituting for a missing value.
  GroupValue? read(CanonicalEvent event) => switch (_map) {
    _SelectorMap.labels => _inline(event.labels[_key]),
    _SelectorMap.resource => _inline(event.resource[_key]),
    _SelectorMap.identityFields => switch (event.identityFields[_key]) {
      null => null,
      final component => GroupValue._(component.raw, component.digest),
    },
  };
}

GroupValue? _inline(String? value) =>
    value == null ? null : GroupValue._(value, null);

/// A present canonical field value, preserving its inline or digest form.
final class GroupValue {
  const GroupValue._(this._text, this._digest);

  final String? _text;
  final Uint8List? _digest;

  Uint8List _encode() {
    final bytes = _text == null ? _digest! : utf8.encode(_text);
    return Uint8List(bytes.length + 1)
      ..[0] = _text == null ? 1 : 0
      ..setRange(1, bytes.length + 1, bytes);
  }

  /// Returns a display representation separate from the key's input bytes.
  CorrelationGroupPart display(String selector) {
    if (_text case final text?) {
      const limit = 256;
      if (text.length <= limit) return CorrelationGroupPart(selector, text);
      final runes = text.runes.iterator;
      var end = 0;
      var prefixEnd = 0;
      for (var n = 0; n < limit && runes.moveNext(); n++) {
        prefixEnd = end;
        end += runes.current > 0xffff ? 2 : 1;
      }
      if (end == text.length) return CorrelationGroupPart(selector, text);
      return CorrelationGroupPart(
        selector,
        '${text.substring(0, prefixEnd)}…',
        truncated: true,
      );
    }
    return CorrelationGroupPart(
      selector,
      Digest(_digest!).toString(),
      isDigest: true,
    );
  }
}

/// One labeled part of a group key's bounded display.
final class CorrelationGroupPart {
  const CorrelationGroupPart(
    this.selector,
    this.value, {
    this.truncated = false,
    this.isDigest = false,
  });

  /// The selected field.
  final String selector;

  /// The display text, with a marker when cropped.
  final String value;

  /// Whether display text was cropped.
  final bool truncated;

  /// Whether [value] represents a digest rather than original text.
  final bool isDigest;
}

/// The v1 group digest and its independent display parts.
final class CorrelationGroupKey {
  CorrelationGroupKey(String? namespace, List<(String, GroupValue)> dimensions)
    : namespace = namespace,
      digest = _hashGroup('correlia.group.v1', namespace, dimensions),
      parts = List.unmodifiable([
        for (final (selector, value) in dimensions) value.display(selector),
      ]);

  /// The group's namespace, or null when the rule groups across namespaces.
  final String? namespace;

  /// The lowercase SHA-256 digest of the tuple, scoped separately by rule ID.
  final String digest;

  /// The ordered display parts supplied by the grouping selectors.
  final List<CorrelationGroupPart> parts;
}

/// Identifies a host contribution independently of the incident's grouping.
String distinctHostKey(String namespace, String selector, GroupValue value) =>
    _hashGroup('correlia.group-host.v1', namespace, [(selector, value)]);

String _hashGroup(
  String domain,
  String? namespace,
  List<(String, GroupValue)> parts,
) => sha256
    .convert(
      canonicalTuple([
        ('domain', utf8.encode(domain)),
        if (namespace != null) ('namespace', utf8.encode(namespace)),
        (
          'dimensions',
          canonicalTuple([
            for (final (index, (selector, value)) in parts.indexed)
              (
                '$index',
                canonicalTuple([
                  ('selector', utf8.encode(selector)),
                  ('value', value._encode()),
                ]),
              ),
          ]),
        ),
      ]),
    )
    .toString();
