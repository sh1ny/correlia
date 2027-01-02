import '../event/event_timestamp.dart';
import '../event/validation.dart';
import '../generated/protocol.dart';
import '../people/teams.dart';

/// The checked text, opening bounds and names of an incident query.
final class IncidentSearch {
  const IncidentSearch._(
    this.text,
    this.from,
    this.until, {
    this.team,
    this.owner,
    this.rule,
    this.source,
  });

  /// Checks [query] without a list read and never repeats a wrong value.
  ///
  /// Throws an [IncidentConsoleException] for the first wrong field.
  factory IncidentSearch.of(ConsoleIncidentQuery? query) {
    final search = IncidentSearch._(
      _checked('invalid_q', query?.q, _text),
      _checked('invalid_from', query?.from, EventTimestamp.parse),
      _checked('invalid_until', query?.until, EventTimestamp.parse),
    );
    if ((search.from, search.until) case (final from?, final until?)
        when from.seconds > until.seconds ||
            (from.seconds == until.seconds && from.nanos >= until.nanos)) {
      throw IncidentConsoleException(code: 'until_not_after_from');
    }
    return IncidentSearch._(
      search.text,
      search.from,
      search.until,
      team: _checked('invalid_team', query?.team, _team),
      owner: _checked(
        'invalid_owner',
        query?.owner,
        (raw) => _isOwnerWord(raw) ? raw : _matching(_uuid, raw),
      ),
      rule: _checked('invalid_rule', query?.rule, (r) => _matching(_rule, r)),
      source: _checked(
        'invalid_source',
        query?.source,
        (raw) => _matching(_uuid, raw),
      ),
    );
  }

  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
  static final _rule = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');
  static const _key = 'key:';

  /// The trimmed text that a match contains, or null without one.
  final String? text;

  /// The first instant that matches, or null without one.
  final EventTimestamp? from;

  /// The instant that ends the range, itself outside it, or null without one.
  final EventTimestamp? until;

  /// The team as `mine`, `none` or `key:` and a key, or null without one.
  final String? team;

  /// The owner as `free`, `me` or a person ID, or null without one.
  final String? owner;

  /// The ID of the opening rule, or null without one.
  final String? rule;

  /// The ID of the source, or null without one.
  final String? source;

  /// Whether any name restricts the matches.
  bool get hasNames =>
      team != null || owner != null || rule != null || source != null;

  /// The exact values of the names that are not a shortcut.
  Map<ConsoleChoiceKind, String> get names => {
    if (team case final team? when team.startsWith(_key))
      .team: team.substring(_key.length),
    if (owner case final owner? when !_isOwnerWord(owner)) .owner: owner,
    .rule: ?rule,
    .source: ?source,
  };

  /// Checks the [prefix] of a name lookup and never repeats a wrong one.
  static void checkPrefix(String prefix) =>
      _checked('invalid_choices', prefix, (raw) => plain(raw, max: 254));

  static T? _checked<T>(String code, String? raw, T Function(String) read) {
    try {
      return raw == null ? null : read(raw);
    } on EventValidationError {
      throw IncidentConsoleException(code: code);
    }
  }

  static bool _isOwnerWord(String raw) => raw == 'free' || raw == 'me';

  static String _team(String raw) {
    if (raw == 'mine' || raw == 'none') return raw;
    if (raw.startsWith(_key)) {
      try {
        Teams.checkedKey(raw.substring(_key.length));
        return raw;
      } on TeamException {
        // Refused below without the reason.
      }
    }
    throw const EventFieldError('team', 'invalid_format');
  }

  static String _matching(RegExp pattern, String raw) => pattern.hasMatch(raw)
      ? raw
      : throw const EventFieldError('name', 'invalid_format');

  static String _text(String raw) {
    return plain(raw.trim(), min: 1, max: 128);
  }

  /// Returns [text] unchanged, or throws an [EventValidationError] for its
  /// length or a control.
  static String plain(String text, {int min = 0, required int max}) {
    validateText(text, 'text', min: min, max: max);
    if (text.runes.any((r) => r < 0x20 || (r >= 0x7f && r < 0xa0))) {
      throw const EventFieldError('text', 'invalid_format');
    }
    return text;
  }
}
