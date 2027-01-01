import '../event/event_timestamp.dart';
import '../event/validation.dart';
import '../generated/protocol.dart';

/// The checked text and opening bounds of an incident query.
final class IncidentSearch {
  const IncidentSearch._(this.text, this.from, this.until);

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
    return search;
  }

  /// The trimmed text that a match contains, or null without one.
  final String? text;

  /// The first instant that matches, or null without one.
  final EventTimestamp? from;

  /// The instant that ends the range, itself outside it, or null without one.
  final EventTimestamp? until;

  /// Checks the [prefix] of a name lookup and never repeats a wrong one.
  static void checkPrefix(String prefix) =>
      _checked('invalid_choices', prefix, (raw) => _plain(raw, max: 254));

  static T? _checked<T>(String code, String? raw, T Function(String) read) {
    try {
      return raw == null ? null : read(raw);
    } on EventValidationError {
      throw IncidentConsoleException(code: code);
    }
  }

  static String _text(String raw) {
    return _plain(raw.trim(), min: 1, max: 128);
  }

  /// Returns [text] unchanged, or throws for its length or a control.
  static String _plain(String text, {int min = 0, required int max}) {
    validateText(text, 'text', min: min, max: max);
    if (text.runes.any((r) => r < 0x20 || (r >= 0x7f && r < 0xa0))) {
      throw const EventFieldError('text', 'invalid_format');
    }
    return text;
  }
}
