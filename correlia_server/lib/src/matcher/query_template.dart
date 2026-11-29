import 'dart:convert';
import 'dart:typed_data';

import '../event/canonical_event.dart';
import 'matcher_condition.dart';

/// The maximum encoded form body, including the query and its options.
const queryFormByteLimit = 8 * 1024;

/// A template validation or rendering error that never includes input text.
final class QueryTemplateError implements Exception {
  const QueryTemplateError(this.code);

  /// The fixed reason the expression cannot be compiled or sent.
  final String code;
}

/// A PromQL expression with typed text substitutions in exact label operands.
final class MatcherQueryTemplate {
  const MatcherQueryTemplate._(this.source, this._literals);

  /// The operator expression before substitution.
  final String source;
  final List<_Literal> _literals;

  /// Whether [source] reads text from the event.
  bool get hasInputs => _literals.isNotEmpty;

  /// Checks for absent fields without rendering the query.
  bool inputsPresent(CanonicalEvent original) {
    for (var i = 0; i < _literals.length; i++) {
      final fields = _literals[i].fields;
      for (var j = 0; j < fields.length; j++) {
        if (fields[j].read(original) == null) return false;
      }
    }
    return true;
  }

  /// Compiles placeholders without parsing the rest of the PromQL expression.
  static MatcherQueryTemplate parse(String expression) {
    var hole = expression.indexOf('{{');
    if (hole < 0) return MatcherQueryTemplate._(expression, const []);
    final literals = <_Literal>[];
    var position = _Selector.outside;
    var i = 0;
    while (i < expression.length && hole >= 0) {
      if (i == hole) _unsafe();
      final code = expression.codeUnitAt(i);
      if (code == 0x20 || code >= 0x09 && code <= 0x0d) {
        i++;
        continue;
      }
      switch (code) {
        case 0x23: // # comment
          final newline = expression.indexOf('\n', i + 1);
          if (newline == -1 || hole < newline) _unsafe();
          i = newline;
        case 0x22 || 0x27 || 0x60: // Double, single, or raw string.
          final end = _quotedEnd(expression, i, code);
          if (hole < end) {
            if (code != 0x22 || position != _Selector.value) _unsafe();
            literals.add(_compileLiteral(expression, i, end, hole));
            hole = expression.indexOf('{{', end);
          }
          position = switch (position) {
            _Selector.label => _Selector.operator,
            _Selector.outside => _Selector.outside,
            _ => _Selector.delimiter,
          };
          i = end;
        case 0x7b: // {
          position = _Selector.label;
          i++;
        case 0x7d: // }
          position = _Selector.outside;
          i++;
        case 0x2c when position != _Selector.outside: // ,
          position = _Selector.label;
          i++;
        case _ when position == _Selector.label && _nameStart(code):
          do {
            i++;
          } while (i < expression.length &&
              _namePart(expression.codeUnitAt(i)));
          position = _Selector.operator;
        case 0x3d || 0x21 when position == _Selector.operator: // = or !
          final next = i + 1 < expression.length
              ? expression.codeUnitAt(i + 1)
              : null;
          final exact = code == 0x3d
              ? next != 0x3d && next != 0x7e
              : next == 0x3d;
          i += next == 0x3d || next == 0x7e ? 2 : 1;
          position = exact ? _Selector.value : _Selector.delimiter;
        default:
          if (position != _Selector.outside) position = _Selector.delimiter;
          i++;
      }
    }
    if (hole >= 0) _unsafe();
    return MatcherQueryTemplate._(expression, List.unmodifiable(literals));
  }

  /// Renders one expression from [original], before form encoding.
  String render(CanonicalEvent original) {
    if (_literals.isEmpty) {
      _checkSize(source.length);
      return source;
    }
    final rendered = StringBuffer();
    var cursor = 0;
    for (final literal in _literals) {
      _checkSize(rendered.length + literal.start - cursor);
      rendered.write(source.substring(cursor, literal.start));
      final text = StringBuffer(literal.spans.first);
      for (var i = 0; i < literal.fields.length; i++) {
        final value = literal.fields[i].read(original);
        if (value == null) {
          throw const QueryTemplateError('query_input_missing');
        }
        final suffix = literal.spans[i + 1];
        _checkSize(
          rendered.length + text.length + value.length + suffix.length,
        );
        text
          ..write(value)
          ..write(suffix);
      }
      final quoted = jsonEncode(text.toString());
      _checkSize(rendered.length + quoted.length);
      rendered.write(quoted);
      cursor = literal.end;
    }
    _checkSize(rendered.length + source.length - cursor);
    rendered.write(source.substring(cursor));
    return rendered.toString();
  }
}

enum _Selector { outside, label, operator, value, delimiter }

final class _Literal {
  const _Literal(this.start, this.end, this.fields, this.spans);

  final int start;
  final int end;
  final List<MatcherTextField> fields;
  final List<String> spans;
}

_Literal _compileLiteral(String expression, int start, int end, int hole) {
  final fields = <MatcherTextField>[];
  final spans = <String>[];
  var cursor = start + 1;
  final contentEnd = end - 1;
  while (hole >= 0 && hole < contentEnd) {
    final close = expression.indexOf('}}', hole + 2);
    if (close < 0 || close + 2 > contentEnd) _unsafe();
    spans.add(_decodeSpan(expression.substring(cursor, hole)));
    final path = expression.substring(hole + 2, close);
    if (path.contains('{') || path.contains('}') || path.contains('\\')) {
      _unsafe();
    }
    try {
      fields.add(MatcherTextField.parse(path));
    } on FormatException {
      throw const QueryTemplateError('query_template_field');
    }
    cursor = close + 2;
    hole = expression.indexOf('{{', cursor);
  }
  spans.add(_decodeSpan(expression.substring(cursor, contentEnd)));
  return _Literal(start, end, fields, spans);
}

int _quotedEnd(String text, int start, int quote) {
  for (var i = start + 1; i < text.length; i++) {
    final code = text.codeUnitAt(i);
    if (code == quote) return i + 1;
    if (code == 0x5c && quote != 0x60) i++;
  }
  return _unsafe();
}

bool _nameStart(int code) =>
    code >= 0x41 && code <= 0x5a ||
    code >= 0x61 && code <= 0x7a ||
    code == 0x5f;

bool _namePart(int code) => _nameStart(code) || code >= 0x30 && code <= 0x39;

int _number(String text, int start, int width, int radix) {
  if (start + width > text.length) _unsafe();
  var number = 0;
  for (var i = start; i < start + width; i++) {
    final code = text.codeUnitAt(i);
    final digit = switch (code) {
      >= 0x30 && <= 0x39 => code - 0x30,
      >= 0x41 && <= 0x46 => code - 0x41 + 10,
      >= 0x61 && <= 0x66 => code - 0x61 + 10,
      _ => radix,
    };
    if (digit >= radix) _unsafe();
    number = number * radix + digit;
  }
  return number;
}

// Go string escapes include byte escapes that may form a single UTF-8 rune.
// Decode them together before encoding the final PromQL literal.
String _decodeSpan(String text) {
  const slash = '\\';
  var marker = text.indexOf(slash);
  if (marker == -1) return text;
  final bytes = BytesBuilder(copy: false);
  var cursor = 0;
  while (marker != -1) {
    bytes.add(utf8.encode(text.substring(cursor, marker)));
    cursor = marker + 1;
    if (cursor == text.length) _unsafe();
    final escape = text.codeUnitAt(cursor++);
    switch (escape) {
      case 0x61: // a
        bytes.addByte(7);
      case 0x62: // b
        bytes.addByte(8);
      case 0x66: // f
        bytes.addByte(12);
      case 0x6e: // n
        bytes.addByte(10);
      case 0x72: // r
        bytes.addByte(13);
      case 0x74: // t
        bytes.addByte(9);
      case 0x76: // v
        bytes.addByte(11);
      case 0x22 || 0x5c:
        bytes.addByte(escape);
      case 0x78: // x
        bytes.addByte(_number(text, cursor, 2, 16));
        cursor += 2;
      case 0x75 || 0x55: // u or U
        final width = escape == 0x75 ? 4 : 8;
        final scalar = _number(text, cursor, width, 16);
        if (scalar > 0x10ffff || scalar >= 0xd800 && scalar <= 0xdfff) {
          _unsafe();
        }
        bytes.add(utf8.encode(String.fromCharCode(scalar)));
        cursor += width;
      case >= 0x30 && <= 0x37:
        final octet = _number(text, cursor - 1, 3, 8);
        if (octet > 0xff) _unsafe();
        bytes.addByte(octet);
        cursor += 2;
      default:
        _unsafe();
    }
    marker = text.indexOf(slash, cursor);
  }
  bytes.add(utf8.encode(text.substring(cursor)));
  try {
    return utf8.decode(bytes.takeBytes());
  } on FormatException {
    return _unsafe();
  }
}

void _checkSize(int minimumEncodedBytes) {
  if (minimumEncodedBytes > queryFormByteLimit) {
    throw const QueryTemplateError('query_request_too_large');
  }
}

Never _unsafe() => throw const QueryTemplateError('query_template_context');
