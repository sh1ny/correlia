import 'dart:math' as math;
import 'dart:ui' show SemanticsValidationResult;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'console_foundation.dart';
import 'incident_time.dart';

/// Turns a message into the words of the page.
typedef IncidentWords = String Function(AppLocalizations words);

/// Names opening times on a button and in the status line.
extension OpeningTimeWords on AppLocalizations {
  /// The range from [from] up to [until], or null when it has no limit.
  ///
  /// A date shows only when it is not the one of [now].
  String? openingRange(
    LocalTimes times,
    DateTime now,
    OpeningTime? from,
    OpeningTime? until,
  ) {
    final today = times.clock(now.toUtc()).wall;
    DateTime wall(OpeningTime time) => times.clock(time.second).wall;
    String say(OpeningTime time, {required bool withDay}) {
      final at = wall(time);
      return [
        if (withDay) at.year == today.year ? dayOfYear(at) : dayWithYear(at),
        clockTime(at),
        if (times.twice(time))
          '(${consoleZone(times.clock(time.second).offset)})',
      ].join(' ').replaceAll(' ', '\u00a0');
    }

    bool away(OpeningTime time) => !DateUtils.isSameDay(wall(time), today);
    return switch ((from, until)) {
      (final from?, final until?) => rangeBetween(
        say(from, withDay: away(from)),
        say(
          until,
          withDay:
              (away(from) || away(until)) &&
              !DateUtils.isSameDay(wall(from), wall(until)),
        ),
      ),
      (final from?, _) => rangeFrom(say(from, withDay: away(from))),
      (_, final until?) => rangeBefore(say(until, withDay: away(until))),
      _ => null,
    };
  }

  /// The hour and minute of [wall], with seconds that are not zero.
  String clockTime(DateTime wall) =>
      wall.toIso8601String().substring(11, wall.second == 0 ? 16 : 19);
}

/// One end of the range as the reader edits it.
final class TimeDraft {
  /// Starts empty. [example] is the time that its help and errors show.
  TimeDraft(this.example);
  final String example;
  final text = TextEditingController();
  final focus = FocusNode();

  /// What is wrong, from a failed Apply or a link until the next edit.
  IncidentWords? error;

  /// The moment in use, which [text] starts from.
  OpeningTime? _applied;
  var _start = '';

  /// The moment that the reader picked from two equal ones or pasted.
  OpeningTime? _picked;

  /// How [spellOut] wrote [_picked].
  String? _spelled;

  /// Whether [text] is still the wrong time of a link.
  var _broken = false;

  /// Drops the edit and shows [value], as a link or call spells it.
  void reset(String? value, LocalTimes times) {
    final applied = value == null ? null : OpeningTime.parse(value);
    _applied = applied;
    _broken = value != null && applied == null;
    _start = applied == null ? value ?? '' : times.write(applied);
    text.text = _start;
    _picked = error = null;
  }

  /// Forgets what the reader answered about the text before this edit.
  void edited() {
    _picked = error = null;
    _broken = false;
  }

  void pick(OpeningTime? time) {
    _picked = time;
    error = null;
  }

  /// What the text means. One that nobody edited keeps its exact moment.
  TimeEntry read(LocalTimes times, DateTime now) {
    if (_broken) return const WrongTime();
    final written = text.text.trim();
    final kept = switch (_picked) {
      final picked? when written == _spelled => picked,
      final picked when written == _start && (picked ?? _applied) == _applied =>
        _applied,
      _ => null,
    };
    final entry = times.read(written, now, chosen: kept ?? _picked);
    if (kept == null) return entry;
    return switch (entry) {
      RealTime(:final wall, :final moments) => RealTime(wall, moments, kept),
      _ => RealTime(times.clock(kept.second).wall, [kept], kept),
    };
  }

  /// Whether Apply would change this end of the range.
  bool changed(LocalTimes times, DateTime now) => switch (read(times, now)) {
    NoTime() => _applied != null,
    RealTime(:final at?) => at != _applied,
    _ => true,
  };

  /// Writes the local date and time out, so that midnight cannot change them.
  void spellOut(LocalTimes times, DateTime now) {
    if (_broken) return;
    final at = switch (read(times, now)) {
      RealTime(:final at) => at,
      _ => null,
    };
    final spelled = at == null ? times.dated(text.text, now) : times.write(at);
    if (at != null) {
      _picked = at;
      _spelled = spelled;
    }
    if (spelled != text.text) text.text = spelled;
  }

  void dispose() {
    text.dispose();
    focus.dispose();
  }
}

/// A line of text to edit, in the outline of a console control.
final class ConsoleInput extends StatelessWidget {
  const ConsoleInput({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.name,
    required this.help,
    required this.height,
    required this.padding,
    required this.onChanged,
    required this.onSubmitted,
    this.placeholder,
    this.action = TextInputAction.done,
    this.enabled = true,
    this.invalid = false,
  });
  final TextEditingController controller;
  final FocusNode focusNode;

  /// What speech calls the field, and what it says after that.
  final String name, help;
  final double height;
  final EdgeInsets padding;
  final VoidCallback onChanged, onSubmitted;
  final String? placeholder;
  final TextInputAction action;
  final bool enabled, invalid;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    // Digits keep their own widths here, so that an exact time fits.
    final text = Theme.of(
      context,
    ).textTheme.bodyMedium!.copyWith(fontFeatures: const []);
    final line = MediaQuery.textScalerOf(context).scale(20);
    return ListenableBuilder(
      listenable: focusNode,
      builder: (context, field) => Container(
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: enabled ? colors.surface : colors.panel,
          borderRadius: BorderRadius.circular(6),
        ),
        foregroundDecoration: BoxDecoration(
          border: focusNode.hasFocus
              ? Border.all(
                  color: colors.link,
                  width: 2,
                  strokeAlign: BorderSide.strokeAlignCenter,
                )
              : Border.all(
                  color: invalid
                      ? colors.severity('critical')
                      : enabled
                      ? colors.lineStrong
                      : colors.line,
                ),
          borderRadius: BorderRadius.circular(6),
        ),
        child: field,
      ),
      child: Semantics(
        label: name,
        hint: help,
        validationResult: invalid
            ? SemanticsValidationResult.invalid
            : SemanticsValidationResult.none,
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          selectAllOnFocus: false,
          style: enabled ? text : text.copyWith(color: colors.muted),
          textInputAction: action,
          autocorrect: false,
          enableSuggestions: false,
          spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
          onChanged: (_) => onChanged(),
          onEditingComplete: onSubmitted,
          decoration: InputDecoration(
            isDense: true,
            visualDensity: VisualDensity.standard,
            border: InputBorder.none,
            contentPadding:
                padding +
                EdgeInsets.symmetric(vertical: math.max(0, height - line) / 2),
            hint: placeholder == null
                ? null
                : ExcludeSemantics(
                    child: Text(
                      placeholder!,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: text.copyWith(color: colors.muted),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The two ends of the range with their help and buttons.
final class OpeningTimeForm extends StatelessWidget {
  const OpeningTimeForm({
    super.key,
    required this.times,
    required this.now,
    required this.from,
    required this.until,
    required this.boxed,
    required this.stacked,
    required this.height,
    required this.onChanged,
    required this.onSubmitted,
    required this.apply,
    this.remove,
  });
  final LocalTimes times;
  final DateTime now;
  final TimeDraft from, until;

  /// Whether the form lies in a box of its own, where text has a margin.
  final bool boxed;

  /// Whether the zone stands below its field.
  final bool stacked;
  final double height;
  final VoidCallback onChanged, onSubmitted;
  final Widget apply;
  final Widget? remove;

  @override
  Widget build(BuildContext context) {
    final words = AppLocalizations.of(context);
    final colors = ConsoleColors.of(context);
    final small = Theme.of(context).textTheme.bodySmall!;
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final help = words.timeHelp('${times.day(now)}\u00a0${until.example}');
    final margin = boxed
        ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6) * scale
        : EdgeInsets.zero;

    Widget end(TimeDraft draft, String name) {
      final entry = draft.read(times, now);
      final zone = switch (entry) {
        RealTime(at: null) => '',
        RealTime(:final at?) => consoleZone(times.clock(at.second).offset),
        _ => consoleZone(times.clock(now.toUtc()).offset),
      };
      final error = draft.error?.call(words);
      void picked(OpeningTime? time) {
        draft.pick(time);
        onChanged();
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: margin + const EdgeInsets.only(bottom: 4),
            child: ExcludeSemantics(
              child: Text(
                name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          Flex(
            direction: stacked ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: stacked
                ? CrossAxisAlignment.stretch
                : CrossAxisAlignment.center,
            spacing: stacked ? 0 : 10 * scale,
            children: [
              Flexible(
                flex: stacked ? 0 : 1,
                child: ConsoleInput(
                  controller: draft.text,
                  focusNode: draft.focus,
                  name: [name, if (zone.isNotEmpty) zone].join(', '),
                  help: error ?? help,
                  height: height,
                  padding: EdgeInsets.symmetric(
                    horizontal: (stacked ? 6 : 11) * scale,
                  ),
                  invalid: error != null,
                  onChanged: () {
                    draft.edited();
                    onChanged();
                  },
                  onSubmitted: onSubmitted,
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(minWidth: 48 * scale),
                child: ExcludeSemantics(
                  child: Text(zone, style: TextStyle(color: colors.muted)),
                ),
              ),
            ],
          ),
          if (error != null)
            Padding(
              padding: margin + const EdgeInsets.only(top: 4),
              child: ExcludeSemantics(
                child: Text(
                  error,
                  style: small.copyWith(color: colors.severity('critical')),
                ),
              ),
            ),
          if (entry case RealTime(
            :final wall,
            :final at,
            :final moments,
          ) when moments.length > 1)
            Padding(
              padding: EdgeInsets.only(top: 6 * scale),
              child: RadioGroup<OpeningTime>(
                groupValue: at,
                onChanged: picked,
                child: Semantics(
                  label: words.timeTwice(
                    words.clockTime(wall),
                    words.fullDay(wall),
                  ),
                  explicitChildNodes: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ExcludeSemantics(
                        child: Text(
                          words.timeTwice(
                            words.clockTime(wall),
                            words.fullDay(wall),
                          ),
                          style: small.copyWith(color: colors.ink),
                        ),
                      ),
                      for (final (index, moment) in moments.indexed)
                        _Moment(
                          moment,
                          label:
                              (index == 0 ? words.timeFirst : words.timeSecond)(
                                consoleZone(times.clock(moment.second).offset),
                              ),
                          height: math.max(22 * scale, height),
                          onTap: () => picked(moment),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: words.openedName,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          end(from, words.timeFrom),
          end(until, words.timeBefore),
          Padding(
            padding: margin,
            child: ExcludeSemantics(child: Text(help, style: small)),
          ),
          Wrap(spacing: 8 * scale, runSpacing: 8, children: [apply, ?remove]),
        ],
      ),
    );
  }
}

/// One of the two moments that share a wall time.
final class _Moment extends StatelessWidget {
  const _Moment(
    this.moment, {
    required this.label,
    required this.height,
    required this.onTap,
  });
  final OpeningTime moment;
  final String label;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return MergeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: Row(
            spacing: 8,
            children: [
              SizedBox.square(
                dimension: 16,
                child: Radio<OpeningTime>(
                  value: moment,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.standard,
                  splashRadius: 12,
                  innerRadius: const WidgetStatePropertyAll(5),
                  fillColor: WidgetStatePropertyAll(colors.action),
                  side: WidgetStateBorderSide.resolveWith(
                    (states) => BorderSide(
                      color: states.contains(WidgetState.selected)
                          ? colors.action
                          : colors.lineStrong,
                    ),
                  ),
                ),
              ),
              Expanded(child: Text(label)),
            ],
          ),
        ),
      ),
    );
  }
}
