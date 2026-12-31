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

  static T? _checked<T>(String code, String? raw, T Function(String) read) {
    try {
      return raw == null ? null : read(raw);
    } on EventValidationError {
      throw IncidentConsoleException(code: code);
    }
  }

  static String _text(String raw) {
    final text = raw.trim();
    validateText(text, 'q', min: 1, max: 128);
    if (text.runes.any((r) => r < 0x20 || (r >= 0x7f && r < 0xa0))) {
      throw const EventFieldError('q', 'invalid_format');
    }
    return text;
  }
}
