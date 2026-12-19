/// The people list: one page of people in address or name order, with an
/// optional prefix search (people-accounts, "People are listed by page").
library;

import 'dart:convert';
import 'dart:typed_data';

import 'session_manager.dart' show sortKey;

/// The most people one page holds.
const peoplePageMax = 100;

/// The most characters a search text has.
const peopleSearchMax = 100;

/// Which order a page walks.
enum PeopleOrder {
  /// Lower-cased address, then person id.
  address,

  /// Lower-cased display name, then person id.
  name,
}

/// A valid people list request.
final class PeopleQuery {
  const PeopleQuery._({
    required this.limit,
    required this.order,
    required this.prefix,
    required this.after,
  });

  /// The page size.
  final int limit;

  /// The order, which the search field decides.
  final PeopleOrder order;

  /// The sort-key prefix every listed person has; empty for no search.
  final Uint8List prefix;

  /// The sort key and id of the last person of the previous page.
  final ({Uint8List key, int id})? after;

  /// Checks a request: [limit] from 1 to [peoplePageMax], a [cursor] this
  /// module wrote for the same order, and at most one of [addressPrefix]
  /// and [namePrefix], each at most [peopleSearchMax] characters. Returns
  /// null for a request that is not valid.
  static PeopleQuery? parse(
    int limit, {
    String? cursor,
    String? addressPrefix,
    String? namePrefix,
  }) {
    if (limit < 1 || limit > peoplePageMax) return null;
    if (addressPrefix != null && namePrefix != null) return null;
    final search = addressPrefix ?? namePrefix ?? '';
    if (search.runes.length > peopleSearchMax) return null;
    final order = namePrefix != null ? PeopleOrder.name : PeopleOrder.address;
    ({Uint8List key, int id})? after;
    if (cursor != null) {
      after = _parseCursor(cursor, order);
      if (after == null) return null;
    }
    return PeopleQuery._(
      limit: limit,
      order: order,
      prefix: sortKey(search),
      after: after,
    );
  }

  String get _column => switch (order) {
    PeopleOrder.address => '"emailSort"',
    PeopleOrder.name => '"nameSort"',
  };

  /// The page's SQL: one range of the order's index, from the prefix or
  /// the cursor, at most [limit] + 1 rows.
  String get sql {
    final column = _column;
    final upper = _successor(prefix);
    return '''
      SELECT id, email, "displayName", role, state, "invitedAt",
        "lastSignInAt", $column
      FROM person
      WHERE $column >= @prefix
        ${upper == null ? '' : 'AND $column < @upper'}
        ${after == null ? '' : 'AND ($column, id) > (@afterKey, @afterId)'}
      ORDER BY $column, id
      LIMIT @rows
    ''';
  }

  /// The parameters of [sql].
  Map<String, Object?> get parameters => {
    'prefix': prefix,
    'upper': ?_successor(prefix),
    if (after case (:final key, :final id)) ...{'afterKey': key, 'afterId': id},
    'rows': limit + 1,
  };

  /// The cursor that continues after the person with [key] and [id].
  String cursorAfter(Uint8List key, int id) =>
      '${order == PeopleOrder.address ? 'a' : 'n'}.'
      '${base64Url.encode(key).replaceAll('=', '')}.$id';

  static ({Uint8List key, int id})? _parseCursor(
    String cursor,
    PeopleOrder order,
  ) {
    final parts = cursor.split('.');
    if (parts.length != 3) return null;
    final tag = order == PeopleOrder.address ? 'a' : 'n';
    if (parts[0] != tag) return null;
    final id = int.tryParse(parts[2]);
    if (id == null || id < 0 || parts[2] != '$id') return null;
    final text = parts[1];
    if (!RegExp(r'^[A-Za-z0-9_-]*$').hasMatch(text) || text.length > 600) {
      return null;
    }
    try {
      final padded = text.padRight((text.length + 3) ~/ 4 * 4, '=');
      return (key: Uint8List.fromList(base64Url.decode(padded)), id: id);
    } on FormatException {
      return null;
    }
  }

  /// The least byte string greater than every string that starts with
  /// [prefix], or null when there is none (an empty or all-0xff prefix).
  static Uint8List? _successor(Uint8List prefix) {
    for (var i = prefix.length - 1; i >= 0; i--) {
      if (prefix[i] != 0xff) {
        return Uint8List.fromList([...prefix.sublist(0, i), prefix[i] + 1]);
      }
    }
    return null;
  }
}

/// One listed person, as read.
typedef ListedPerson = ({
  int personId,
  String email,
  String? displayName,
  String role,
  String state,
  DateTime invitedAt,
  DateTime? lastSignInAt,
});

/// One page: the people and the cursor of the next page, if any.
typedef PeoplePageRows = ({List<ListedPerson> people, String? next});

/// Reads one page of [query] through [read].
Future<PeoplePageRows> readPeoplePage(
  PeopleQuery query,
  Future<List<List<Object?>>> Function(String sql, Map<String, Object?> p) read,
) async {
  final rows = await read(query.sql, query.parameters);
  final page = rows.take(query.limit).toList();
  final people = [
    for (final row in page)
      (
        personId: row[0]! as int,
        email: row[1]! as String,
        displayName: row[2] as String?,
        role: row[3]! as String,
        state: row[4]! as String,
        invitedAt: row[5]! as DateTime,
        lastSignInAt: row[6] as DateTime?,
      ),
  ];
  String? next;
  if (rows.length > query.limit) {
    final last = page.last;
    next = query.cursorAfter(_bytes(last[7]), last[0]! as int);
  }
  return (people: people, next: next);
}

Uint8List _bytes(Object? value) => switch (value) {
  final Uint8List bytes => bytes,
  final List<int> bytes => Uint8List.fromList(bytes),
  final ByteData data => data.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  ),
  final other => throw StateError('expected bytes, got $other'),
};
