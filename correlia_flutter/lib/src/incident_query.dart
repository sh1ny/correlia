import 'package:correlia_client/correlia_client.dart';

import 'incident_time.dart';

/// Every incident the person may read, the most severe open ones first.
final defaultIncidentQuery = ConsoleIncidentQuery(
  status: .all,
  severity: .any,
  sort: .severity,
);

/// The views that the console always offers, in the order of their menu.
final builtInQueries = [
  defaultIncidentQuery,
  defaultIncidentQuery.copyWith(status: .open, team: 'mine', owner: 'free'),
  defaultIncidentQuery.copyWith(status: .open, owner: 'me'),
];

/// Why a text cannot be searched.
enum SearchFault {
  /// It has more characters than the server takes.
  long,

  /// It has a character that nobody can see.
  control,
}

/// What is wrong with [text] of up to [max] characters, or null if the server
/// takes it.
SearchFault? searchFault(String text, {int max = 128}) =>
    text.runes.any(
      (rune) =>
          rune < 0x20 ||
          rune >= 0x7f && rune < 0xa0 ||
          rune >= 0xd800 && rune < 0xe000,
    )
    ? .control
    : text.runes.length > max
    ? .long
    : null;

const _keyed = 'key:';
final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
final _ruleId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');

/// What [query] asks for by name: a shortcut such as `mine`, a team as `key:`
/// and its key, or an ID. Null if it asks for no name of [kind].
String? chosenName(ConsoleIncidentQuery query, ConsoleChoiceKind kind) =>
    switch (kind) {
      .team => query.team,
      .owner => query.owner,
      .rule => query.rule,
      .source => query.source,
    };

/// The value in a query that stands for the one name [id] of [kind].
String nameValue(ConsoleChoiceKind kind, String id) =>
    kind == .team ? '$_keyed$id' : id;

/// [query] with [value] for [kind], or without any when null.
ConsoleIncidentQuery withName(
  ConsoleIncidentQuery query,
  ConsoleChoiceKind kind,
  String? value,
) => switch (kind) {
  .team => query.copyWith(team: value),
  .owner => query.copyWith(owner: value),
  .rule => query.copyWith(rule: value),
  .source => query.copyWith(source: value),
};

/// Whether the server takes [value] for [kind].
bool _isName(ConsoleChoiceKind kind, String value) => switch (kind) {
  .team =>
    value == 'mine' ||
        value == 'none' ||
        value.startsWith(_keyed) &&
            value.substring(_keyed.length).trim().isNotEmpty &&
            searchFault(value.substring(_keyed.length)) == null,
  .owner => value == 'free' || value == 'me' || _uuid.hasMatch(value),
  .rule => _ruleId.hasMatch(value),
  .source => _uuid.hasMatch(value),
};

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
  final names = <String, String>{};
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
      case ('team' || 'owner' || 'rule' || 'source', [final value])
          when _isName(.values.byName(key), value):
        names[key] = value;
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
      team: names['team'],
      owner: names['owner'],
      rule: names['rule'],
      source: names['source'],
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
    'team': ?query.team,
    'owner': ?query.owner,
    'rule': ?query.rule,
    'source': ?query.source,
  };
  return Uri(path: '/incidents', queryParameters: terms.isEmpty ? null : terms);
}

/// What the saved address [description] asks for, or null if this console
/// cannot read all of it.
///
/// Only [readIncidentLink] reads it, so a saved view never shows more than a
/// link would. To open the view, go to the [incidentAddress] of the answer and
/// never to the stored text.
ConsoleIncidentQuery? readSavedView(String description) {
  final address = Uri.tryParse(description);
  // Nothing may stand around the path and the choices.
  if (address == null || address.replace(query: '') != _emptyQuery) return null;
  return switch (readIncidentLink(address)) {
    (:final query, valid: true) => query,
    _ => null,
  };
}

final _emptyQuery = Uri.parse('/incidents?');
