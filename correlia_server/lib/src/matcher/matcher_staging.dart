part of 'matcher_evaluation.dart';

const _unstaged = 0;
const _noMatch = 1;
const _readyPatch = 2;
const _firstFailure = 3;

/// Holds the optional effects of one query-bearing raw evaluation attempt.
///
/// The row owns this buffer until it applies only the retained candidates in
/// its write transaction. No candidate payload or extracted string is copied
/// into staging. An action uses two 32-bit slots at most, and every candidate
/// is already bounded by the decoder and the matcher's validated node count.
final class MatcherStaging {
  MatcherStaging(this._document, this._regex, this._queries, this._remaining) {
    for (final rule in _document.rules) {
      _offsets.add(_stride);
      _stride += 1 + 2 * rule.actions.length;
    }
  }

  final MatcherDocument _document;
  final MatcherRegexRow _regex;
  final MatcherQueryPhase? _queries;
  final Duration Function() _remaining;
  final _offsets = <int>[];
  var _stride = 0;
  final _candidates = <int, Int32List>{};
  final _failures = <String>[];
  final _samples = <String>[];
  Future<void>? _regexTail;

  /// Evaluates each candidate once with up to four active candidates at a time.
  Future<void> evaluate(
    Iterable<({CanonicalEvent event, int position})> candidates,
  ) async {
    final next = candidates.iterator;
    Future<void> consume() async {
      while (_remaining() > Duration.zero && next.moveNext()) {
        final (:event, :position) = next.current;
        await _evaluateOne(event, position);
      }
    }

    await Future.wait([consume(), consume(), consume(), consume()]);
  }

  void _check() {
    if (_remaining() <= Duration.zero) throw const _OptionalCutoff();
  }

  Future<T> _serialRegex<T>(Future<T> Function() run) async {
    final prior = _regexTail;
    final done = Completer<void>();
    _regexTail = done.future;
    try {
      if (prior != null) await prior;
      _check();
      return await run();
    } finally {
      if (identical(_regexTail, done.future)) _regexTail = null;
      done.complete();
    }
  }

  Future<bool> _testRegex(String pattern, String input) =>
      _serialRegex(() => _regex.matches(pattern, input));

  Future<String?> _captureRegex(String pattern, String input, int group) =>
      _serialRegex(() => _regex.capture(pattern, input, group));

  Future<void> _evaluateOne(CanonicalEvent original, int position) async {
    final data = _candidates[position] = Int32List(_stride);
    final rules = _document.rules;
    for (var i = 0; i < rules.length; i++) {
      if (_remaining() <= Duration.zero) return;
      final rule = rules[i];
      final offset = _offsets[i];
      try {
        if (!await _matches(rule, original, _testRegex, _check)) {
          data[offset] = _noMatch;
          continue;
        }
        _checkQueryInputs(rule, original, _check);
        for (var index = 0; index < rule.actions.length; index++) {
          _check();
          final action = rule.actions[index];
          final pending = _select(action, original, _captureRegex, _queries);
          final selected = pending is Future<_Selection>
              ? await pending
              : pending;
          _check();
          final (:code, :value, :input) = selected;
          if (code <= 0) continue;
          final slot = offset + 1 + 2 * index;
          switch (action) {
            case MatcherExtract():
              final start = input!.indexOf(value!);
              if (start < 0) throw StateError('Capture is not a source span');
              data[slot] = start + 1;
              data[slot + 1] = value.length;
            case MatcherQuery():
              _samples.add(value!);
              data[slot] = _samples.length;
            case MatcherLabel() ||
                MatcherClassify() ||
                MatcherRoute() ||
                MatcherSeverity() ||
                MatcherLink() ||
                MatcherLocation():
              data[slot] = code;
          }
        }
        _check();
        data[offset] = _readyPatch;
      } catch (error) {
        final failure = error is _OptionalCutoff
            ? 'matcher_cutoff'
            : _failureCode(error);
        if (failure == null) rethrow;
        final cutoff = _remaining() <= Duration.zero;
        data[offset] = _encodeFailure(cutoff ? 'matcher_cutoff' : failure);
        if (cutoff) return;
      }
    }
  }

  int _encodeFailure(String code) {
    final index = _failures.indexOf(code);
    if (index >= 0) return index + _firstFailure;
    _failures.add(code);
    return _failures.length - 1 + _firstFailure;
  }

  int _status(int candidate, int rule) =>
      _candidates[candidate]?[_offsets[rule]] ?? _unstaged;

  String _error(int status) => _failures[status - _firstFailure];

  ({CanonicalEvent event, Set<String> routes}) _apply(
    int position,
    int ruleIndex,
    CanonicalEvent original,
    CanonicalEvent current,
  ) {
    final data = _candidates[position]!;
    final offset = _offsets[ruleIndex];
    final rule = _document.rules[ruleIndex];
    return _assemble(
      rule,
      current,
      (index, action) {
        final slot = offset + 1 + 2 * index;
        final code = data[slot];
        if (code == 0) return _none;
        return switch (action) {
          MatcherExtract(:final field) => (
            code: 1,
            value: field
                .read(original)!
                .substring(code - 1, code - 1 + data[slot + 1]),
            input: null,
          ),
          MatcherQuery() => (code: 1, value: _samples[code - 1], input: null),
          _ => (code: code, value: null, input: null),
        };
      },
      rule.actions.length,
      null,
    );
  }
}
