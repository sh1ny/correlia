import 'dart:convert';

/// Maximum number of state records passed to one database statement.
const statePageSize = 512;

Iterable<List<T>> statePages<T>(Iterable<T> values) sync* {
  var page = <T>[];
  for (final value in values) {
    page.add(value);
    if (page.length == statePageSize) {
      yield page;
      page = <T>[];
    }
  }
  if (page.isNotEmpty) yield page;
}

/// Bounds JSON arguments by bytes as well as row count. A single legal
/// record larger than the page limit travels alone.
Iterable<({String data, int count})> writePages(
  Iterable<Map<String, Object?>> rows,
) sync* {
  const limit = 1024 * 1024;
  final buffer = StringBuffer('[');
  var count = 0;
  var bytes = 2;
  for (final row in rows) {
    final record = jsonEncode(row);
    final length = _nonAscii.hasMatch(record)
        ? utf8.encode(record).length
        : record.length;
    if (count == statePageSize || (count > 0 && bytes + 1 + length > limit)) {
      buffer.write(']');
      yield (data: buffer.toString(), count: count);
      buffer
        ..clear()
        ..write('[');
      count = 0;
      bytes = 2;
    }
    if (count > 0) {
      buffer.write(',');
      bytes++;
    }
    buffer.write(record);
    bytes += length;
    count++;
  }
  if (count > 0) {
    buffer.write(']');
    yield (data: buffer.toString(), count: count);
  }
}

final _nonAscii = RegExp(r'[^\x00-\x7f]');
