import 'package:correlia_client/correlia_client.dart';

import 'incident_time.dart';

/// Every incident the person may read, the most severe open ones first.
final defaultIncidentQuery = ConsoleIncidentQuery(
  status: .all,
  severity: .any,
  sort: .severity,
);

/// Why a text cannot be searched.
enum SearchFault {
  /// It has more than 128 characters.
  long,

  /// It has a character that nobody can see.
  control,
}

/// What is wrong with the trimmed [text], or null if the server takes it.
SearchFault? searchFault(String text) =>
    text.runes.any(
      (rune) =>
          rune < 0x20 ||
          rune >= 0x7f && rune < 0xa0 ||
          rune >= 0xd800 && rune < 0xe000,
    )
    ? .control
    : text.runes.length > 128
    ? .long
    : null;

/// The choices in an address. A wrong opening time keeps its spelling and
/// makes them not [valid], so that the reader can correct it.
typedef IncidentLink = ({ConsoleIncidentQuery query, bool valid});

/// Reads the choices in [address], or null if any part of it is not a choice.
///
/// A dropped part would show more than the link promised, so there is no
/// partial answer.
IncidentLink? readIncidentLink(Uri address) {
  final Map<String, List<String>> terms;
  try {
    terms = address.queryParametersAll;
  } on FormatException {
    return null;
  }
  var ConsoleIncidentQuery(:status, :severity, :sort) = defaultIncidentQuery;
  ConsoleIncidentGroup? group;
  String? text, from, until;
  for (final MapEntry(:key, :value) in terms.entries) {
    switch ((key, value)) {
      case ('st', ['all']):
        status = .all;
      case ('st', ['open']):
        status = .open;
      case ('st', ['ended']):
        status = .ended;
      case ('severity', ['critical']):
        severity = .critical;
      case ('severity', ['error']):
        severity = .error;
      case ('severity', ['warning']):
        severity = .warning;
      case ('sort', ['sev']):
        sort = .severity;
      case ('sort', ['new']):
        sort = .newest;
      case ('sort', ['chg']):
        sort = .changed;
      case ('group', ['none']):
        group = null;
      case ('group', ['team']):
        group = .team;
      case ('group', ['rule']):
        group = .rule;
      case ('group', ['owner']):
        group = .owner;
      case ('q', [final value])
          when value.trim().isNotEmpty && searchFault(value.trim()) == null:
        text = value.trim();
      case ('from', [final value]):
        from = value;
      case ('until', [final value]):
        until = value;
      case _:
        return null;
    }
  }
  final start = from == null ? null : OpeningTime.parse(from);
  final end = until == null ? null : OpeningTime.parse(until);
  return (
    query: ConsoleIncidentQuery(
      status: status,
      severity: severity,
      sort: sort,
      q: text,
      from: start?.utc ?? from,
      until: end?.utc ?? until,
      group: group,
    ),
    valid:
        (start == null) == (from == null) &&
        (end == null) == (until == null) &&
        (start == null || end == null || start.compareTo(end) < 0),
  );
}

/// The one address that the console writes for [query], without defaults.
Uri incidentAddress(ConsoleIncidentQuery query) {
  final terms = {
    'st': ?switch (query.status) {
      .all => null,
      .open => 'open',
      .ended => 'ended',
    },
    'severity': ?switch (query.severity) {
      .any => null,
      .critical => 'critical',
      .error => 'error',
      .warning => 'warning',
    },
    'sort': ?switch (query.sort) {
      .severity => null,
      .newest => 'new',
      .changed => 'chg',
    },
    'q': ?query.q,
    'from': ?query.from,
    'until': ?query.until,
    'group': ?query.group?.name,
  };
  return Uri(path: '/incidents', queryParameters: terms.isEmpty ? null : terms);
}
