import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart';

import 'alert_feed_controller.dart' show TimerFactory;
import 'incident_query.dart';

/// What an open name menu says about its names.
enum NameStatus {
  /// The first names are on their way.
  loading,

  /// The names shown match, and more may follow.
  narrowing,

  /// The names are the answer for the text.
  ready,

  /// Both reads of the server were taken.
  busy,

  /// The names did not load.
  failed,

  /// There is no connection to ask over.
  offline,

  /// The server would refuse the text.
  invalid,
}

/// The names in one open menu, from its opening until it closes.
///
/// It asks for all names once and for a typed start of a name after a pause. It
/// never has two requests open and keeps nothing for the next menu.
final class IncidentNameLookup extends ChangeNotifier {
  /// Asks at once, or when the connection of [list] is back.
  ///
  /// An answer counts only while [answers] holds for the [read] it began in.
  IncidentNameLookup({
    required this.kind,
    required this._ask,
    required this._timer,
    required this._list,
    required this._offline,
    required this._read,
    required this._answers,
    required this._accepts,
    required this._stops,
  }) {
    _list.addListener(_listChanged);
    _offline() ? _status = .offline : _send('');
  }

  /// How long the reader has to stop typing.
  static const pause = Duration(milliseconds: 300);

  /// The longest start of a name that the server takes.
  static const maxLength = 254;

  /// What the menu chooses.
  final ConsoleChoiceKind kind;

  final Future<ConsoleNameResult> Function(String prefix) _ask;
  final TimerFactory _timer;
  final Listenable _list;
  final bool Function() _offline;
  final (int, int) Function() _read;
  final bool Function((int, int) read) _answers;
  final bool Function(String stamp) _accepts;
  final bool Function(Object error) _stops;

  Timer? _wait;
  String _text = '';
  ConsoleNameResult? _all;
  List<ConsoleNameChoice> _names = const [];
  bool _more = false;
  NameStatus _status = .loading;

  /// Goes up with each request that a later one or the connection replaces.
  int _request = 0;

  /// Goes up with each edit, so that an answer to an earlier text is dropped.
  int _edit = 0;
  bool _running = false;

  /// Whether the pause ended while a request was still running.
  bool _due = false;

  /// What the reader typed, unchanged.
  String get text => _text;

  /// The names to show, in the order of the server.
  List<ConsoleNameChoice> get names => _names;

  /// Whether more names match than [names] holds.
  bool get more => _more;

  /// What to say about [names].
  NameStatus get status => _status;

  /// Looks for names that start with [text] after a pause.
  void type(String text) {
    if (text == _text) return;
    _text = text;
    _edit++;
    _wait?.cancel();
    _due = false;
    if (_offline()) return;
    if (searchFault(text, max: maxLength) != null) {
      _show(const [], .invalid);
    } else if ((text, _all) case ('', final all?)) {
      _show(all.items, .ready, more: all.more);
    } else {
      _wait = _timer(pause, _paused);
      _show(
        _names.where(_surelyMatches).toList(),
        _all == null && _running ? .loading : .narrowing,
      );
    }
  }

  /// Asks again for the current text.
  void retry() {
    if (_running || _status != .busy && _status != .failed) return;
    _show(_names, _all == null ? .loading : .narrowing);
    _send(_text);
  }

  void _show(
    List<ConsoleNameChoice> names,
    NameStatus status, {
    bool more = false,
  }) {
    _names = names;
    _status = status;
    _more = more;
    notifyListeners();
  }

  void _paused() {
    if (_all case final all? when !all.more) {
      final found = [for (final name in all.items) (name, _matches(name))];
      // Only for plain letters does the browser compare as the server does.
      if (found.every((row) => row.$2 != null)) {
        return _show(
          _exactFirst([
            for (final (name, matches) in found)
              if (matches!) name,
          ]),
          .ready,
        );
      }
    }
    _running ? _due = true : _send(_text);
  }

  Future<void> _send(String prefix) async {
    final request = ++_request;
    final edit = _edit;
    final read = _read();
    _running = true;
    _due = false;
    ConsoleNameResult? result;
    Object? failure;
    try {
      result = await _ask(prefix);
    } catch (error) {
      failure = error;
    }
    if (request != _request || !_answers(read)) return;
    _running = false;
    // The answer for all names belongs to the menu, whatever was typed since.
    final opening = prefix == '';
    final current = edit == _edit || opening && _text == '';
    if (opening || current) {
      if (result != null ? !_accepts(result.accessStamp) : _stops(failure!)) {
        return;
      }
      if (opening) _all = result ?? _all;
      if (current) {
        _wait?.cancel();
        return result != null
            ? _show(result.items, .ready, more: result.more)
            : _show(
                _names,
                failure is IncidentConsoleException &&
                        failure.code == 'console_read_busy'
                    ? .busy
                    : .failed,
              );
      }
      if (result != null && _status == .loading) {
        _show(result.items.where(_surelyMatches).toList(), .narrowing);
      }
    }
    if (_due) _paused();
  }

  /// Whether [name] starts with the text, or null if only the server can say.
  bool? _matches(ConsoleNameChoice name) {
    final term = _term(name);
    if (!_isPlain(_text) || !_isPlain(name.label) || !_isPlain(term)) {
      return null;
    }
    final text = _text.toLowerCase();
    return name.label.toLowerCase().startsWith(text) ||
        term.toLowerCase().startsWith(text);
  }

  bool _surelyMatches(ConsoleNameChoice name) => _matches(name) ?? false;

  /// What the reader can type in full besides the displayed name.
  String _term(ConsoleNameChoice name) => kind == .owner ? name.label : name.id;

  List<ConsoleNameChoice> _exactFirst(List<ConsoleNameChoice> names) {
    final text = _text.toLowerCase();
    bool exact(ConsoleNameChoice name) => _term(name) == _text;
    bool alike(ConsoleNameChoice name) => _term(name).toLowerCase() == text;
    return [
      ...names.where(exact),
      ...names.where((name) => alike(name) && !exact(name)),
      ...names.where((name) => !alike(name)),
    ];
  }

  static bool _isPlain(String text) =>
      text.codeUnits.every((unit) => unit < 0x80);

  void _listChanged() {
    if (_offline() == (_status == .offline)) return;
    _request++;
    _running = false;
    _wait?.cancel();
    _all = null;
    if (_offline()) return _show(const [], .offline);
    final wrong = searchFault(_text, max: maxLength) != null;
    _show(const [], wrong ? .invalid : .loading);
    _send('');
    if (_text == '') return;
    // What was typed without a connection has waited long enough.
    _edit++;
    _due = !wrong;
  }

  @override
  void dispose() {
    _request++;
    _wait?.cancel();
    _list.removeListener(_listChanged);
    super.dispose();
  }
}
