import '../generated/protocol.dart';

final _decimal = RegExp(r'^[1-9][0-9]{0,18}$');
final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

/// Parses a positive PostgreSQL bigint without accepting a lossy wire number.
int operatorId(String value) {
  if (_decimal.firstMatch(value)?.end == value.length) {
    final id = int.tryParse(value);
    if (id != null) return id;
  }
  throw IncidentOperatorException(code: 'invalid_input');
}

/// Validates the canonical UUID used to replay a successful operator action.
String operatorRequestId(String value) {
  if (value == '00000000-0000-0000-0000-000000000000' ||
      _uuid.firstMatch(value)?.end != value.length) {
    throw IncidentOperatorException(code: 'invalid_input');
  }
  return value;
}

/// Validates note text without replacing unpaired surrogates or altering it.
String operatorNoteBody(String value) {
  if (value.isEmpty || value.length > 4096) {
    throw IncidentOperatorException(code: 'invalid_input');
  }
  var bytes = 0;
  for (var i = 0; i < value.length; i++) {
    final code = value.codeUnitAt(i);
    if (code == 0 || code >= 0xdc00 && code <= 0xdfff) {
      throw IncidentOperatorException(code: 'invalid_input');
    }
    if (code >= 0xd800 && code <= 0xdbff) {
      if (++i >= value.length) {
        throw IncidentOperatorException(code: 'invalid_input');
      }
      final tail = value.codeUnitAt(i);
      if (tail < 0xdc00 || tail > 0xdfff) {
        throw IncidentOperatorException(code: 'invalid_input');
      }
      bytes += 4;
    } else {
      bytes += code < 0x80
          ? 1
          : code < 0x800
          ? 2
          : 3;
    }
  }
  if (bytes > 4096) throw IncidentOperatorException(code: 'invalid_input');
  return value;
}
