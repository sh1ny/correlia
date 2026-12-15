import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey, SemanticsRole;
import 'package:url_launcher/link.dart';

import 'console_foundation.dart';
import 'console_reading_position.dart';
import 'console_source_ids.dart';
import 'incident_feed_controller.dart';
import 'incident_words.dart';

const _singleLineIncidentWidth = 1440.0;
const _twoColumnFactsWidth = 1240.0;

/// The minimum row extent in the selected responsive layout.
double incidentRowHeight(BuildContext context, double width) =>
    (width >= _singleLineIncidentWidth
        ? 40
        : width >= 700
        ? 56
        : 128) *
    (MediaQuery.textScalerOf(context).scale(15) / 15);

/// A noninteractive section title, placeholder or hidden-group count.
final class IncidentLine extends StatelessWidget {
  const IncidentLine({
    super.key,
    required this.width,
    required this.text,
    this.heading = false,
  });
  final double width;
  final String text;
  final bool heading;
  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return Container(
      constraints: BoxConstraints(minHeight: heading ? 42 : 40),
      padding: EdgeInsets.symmetric(
        horizontal: consoleMargin(width),
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: heading ? colors.panel : null,
        border: Border(bottom: BorderSide(color: colors.line)),
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          headingLevel: heading ? 2 : null,
          child: Text(
            text,
            style: TextStyle(
              color: heading ? colors.ink : colors.muted,
              fontWeight: heading ? FontWeight.w700 : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// The short explanation shown in an empty or unavailable incident list.
final class IncidentEmpty extends StatelessWidget {
  const IncidentEmpty({
    super.key,
    required this.title,
    required this.subtitle,
    this.onRetry,
  });
  final String title, subtitle;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
    child: Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              headingLevel: 1,
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 22,
                  height: 28 / 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 16, height: 24 / 16),
            ),
            if (onRetry != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextButton(
                  onPressed: onRetry,
                  child: const Text('Try now'),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// A loading line without a semantics node or focus target.
final class ConsoleSkeleton extends StatelessWidget {
  const ConsoleSkeleton({super.key, required this.height});
  final double height;
  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return ExcludeSemantics(
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.line)),
        ),
        child: Row(
          children: [
            for (final flex in [1, 3, 2, 1])
              Expanded(
                flex: flex,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    height: 10,
                    width: 32.0 * flex,
                    decoration: BoxDecoration(
                      color: Color(colors.dark ? 0xff22373c : 0xffdce6e7),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The incident columns stay visible above the shared scroll surface.
final class IncidentHeaders extends StatelessWidget {
  const IncidentHeaders({super.key, required this.width});
  final double width;
  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: consoleMargin(width)),
      constraints: const BoxConstraints(minHeight: 32),
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(bottom: BorderSide(color: colors.lineStrong)),
      ),
      child: DefaultTextStyle(
        style: Theme.of(context).textTheme.bodySmall!,
        child: _IncidentCells(
          width: width,
          headings: true,
          cells: [
            const SizedBox.shrink(),
            const Text('Severity now'),
            const Text('Peak'),
            const Text('Status'),
            const Text('No.'),
            const Text('Rule and what the alerts share'),
            const Text('Acknowledged by'),
            const Text('Alerts'),
            const Text('Opened'),
            const Text('Last change'),
          ],
        ),
      ),
    );
  }
}

final class _IncidentCells extends StatelessWidget {
  const _IncidentCells({
    required this.width,
    required this.cells,
    this.headings = false,
  });
  final double width;
  final List<Widget> cells;
  final bool headings;
  @override
  Widget build(BuildContext context) {
    Widget stack(int first, int second, {bool trailing = false}) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: trailing
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [cells[first], cells[second]],
    );
    Widget right(Widget child) =>
        Align(alignment: Alignment.centerRight, child: child);
    Widget inline(int first, int second) => Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [cells[first], cells[second]],
    );
    if (width < 700) {
      Widget sides(Widget first, Widget second) => Row(
        children: [
          Expanded(flex: 6, child: first),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: Align(alignment: Alignment.centerRight, child: second),
          ),
        ],
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          sides(
            inline(1, 2),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [cells[3], cells[0]],
            ),
          ),
          cells[5],
          sides(cells[6], cells[7]),
          sides(inline(4, 8), cells[9]),
        ],
      );
    }
    final narrow = width <= 1000;
    final compact = width <= 1100;
    final singleLine = width >= _singleLineIncidentWidth;
    return Row(
      children: [
        SizedBox(width: 27, child: cells[0]),
        SizedBox(
          width: singleLine ? 110 : (compact ? 123 : 129),
          child: !singleLine && !headings ? stack(1, 2) : cells[1],
        ),
        if (singleLine) SizedBox(width: 96, child: cells[2]),
        SizedBox(
          width: !singleLine && !compact ? 160 : 152,
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: width <= 1000 && !headings ? stack(3, 4) : cells[3],
          ),
        ),
        if (width > 1000) SizedBox(width: 64, child: cells[4]),
        Expanded(child: cells[5]),
        if (!headings || !narrow) const SizedBox(width: 8),
        if (!narrow)
          SizedBox(
            width: singleLine
                ? 152
                : compact
                ? 116
                : 142,
            child: cells[6],
          ),
        SizedBox(
          width: narrow ? (headings ? 38 : 142) : (compact ? 110 : 126),
          child: width <= 1000 && !headings
              ? right(stack(7, 6, trailing: true))
              : right(cells[7]),
        ),
        SizedBox(
          width: 113,
          child: !singleLine
              ? (headings
                    ? const Text(
                        'Opened, changed',
                        textAlign: TextAlign.right,
                      )
                    : right(stack(8, 9, trailing: true)))
              : right(cells[8]),
        ),
        if (singleLine) SizedBox(width: 105, child: right(cells[9])),
      ],
    );
  }
}

/// An incident's accessible toggle and folded summary columns.
final class IncidentRow extends StatelessWidget {
  const IncidentRow({
    super.key,
    required this.width,
    required this.row,
    required this.values,
    required this.distinguishNamespace,
    required this.sources,
    required this.now,
    required this.open,
    required this.focus,
    required this.focusChanged,
    required this.onKey,
    required this.onToggle,
    this.tinted = false,
    this.fresh = false,
  });
  final double width;
  final ConsoleIncidentView row;
  final String values;
  final bool distinguishNamespace;
  final ConsoleSourceIds sources;
  final DateTime now;
  final bool open, tinted, fresh;
  final FocusNode focus;
  final ValueChanged<bool> focusChanged;
  final KeyEventResult Function(KeyEvent) onKey;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final lifecycle = incidentStatus(row);
    final owner = row.owner;
    final acknowledged = owner ?? 'Not acknowledged';
    final namespace = row.namespace;
    final id = namespace != null && isSourceNamespace(namespace)
        ? namespace
        : null;
    final short = id == null ? null : sources.shortened(id, ignoreMode: true);
    final scope = switch ((distinguishNamespace, id, short, namespace)) {
      (false, _, _, _) => null,
      (true, _, final suffix?, _) => 'source ending $suffix',
      (true, final source?, null, _) => 'source $source',
      (true, null, null, final name?) => 'namespace $name',
      _ => 'any source',
    };
    final scopeSuffix = scope == null ? '' : ', $scope';
    final count =
        '${consoleCount(row.firing)} of ${consoleCount(row.members)} firing';
    final severity = row.currentSeverity == null
        ? 'No alert is firing.${row.peakSeverity == null ? '' : ' Peak ${row.peakSeverity}.'}'
        : 'Severity ${row.currentSeverity}${row.currentSeverity == row.peakSeverity ? '' : ', peak ${row.peakSeverity}'}.';
    final a11y =
        'Incident ${row.id}, $lifecycle. $severity $count. Rule ${row.ruleId}${values.isEmpty ? '' : ', $values'}$scopeSuffix. ${owner == null ? acknowledged : 'Acknowledged by $owner'}. Opened ${consoleShortTime(row.openedAt, now)}${row.lastChange == null ? '' : ', last change ${consoleShortTime(row.lastChange!, now)}'}.';
    final arrow = ExcludeSemantics(
      child: AnimatedRotation(
        turns: open ? 0.25 : 0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        child: const Icon(Icons.chevron_right, size: 19),
      ),
    );
    final rule = Text(
      row.ruleId,
      maxLines: width < 700 ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: row.status == 'open'
          ? const TextStyle(fontWeight: FontWeight.w600)
          : null,
    );
    final peak = row.peakSeverity;
    final peakDiffers = peak != row.currentSeverity;
    final detail = Text(
      values,
      maxLines: width < 700
          ? 2
          : width <= 1000
          ? 2
          : 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: colors.muted),
    );
    final label = !distinguishNamespace
        ? null
        : short != null
        ? Tooltip(
            message: id!,
            excludeFromSemantics: true,
            child: Text('source $short'),
          )
        : id != null
        ? Wrap(
            children: [
              const Text('source '),
              for (final part in sourceIdSegments(id))
                Text(part, softWrap: false),
            ],
          )
        : Text(namespace == null ? 'any source' : 'namespace $namespace');
    final inlineText = !distinguishNamespace || width <= 1000
        ? null
        : short != null
        ? 'source $short'
        : namespace == null
        ? 'any source'
        : null;
    final heading = LayoutBuilder(
      builder: (context, constraints) {
        final splitHeading = width < _singleLineIncidentWidth;
        final ruleLimit = constraints.maxWidth * .62;
        final comma = values.isEmpty ? '' : ', ';
        Widget? inline;
        if (inlineText != null) {
          final style = DefaultTextStyle.of(context).style;
          final direction = Directionality.of(context);
          final scale = MediaQuery.textScalerOf(context);
          double measure(String text, [TextStyle? override]) => text.isEmpty
              ? 0
              : TextPainter.computeWidth(
                  text: TextSpan(text: text, style: style.merge(override)),
                  textDirection: direction,
                  textScaler: scale,
                );
          final valuesWidth = splitHeading
              ? constraints.maxWidth
              : constraints.maxWidth -
                    measure(row.ruleId, rule.style).clamp(0, ruleLimit) -
                    8;
          if (valuesWidth >=
              measure(values).clamp(0, 80) +
                  measure(comma) +
                  measure(inlineText)) {
            inline = Row(
              mainAxisSize: MainAxisSize.min,
              children: [if (comma.isNotEmpty) Text(comma), label!],
            );
          }
        }
        final firstLine = splitHeading
            ? rule
            : Row(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: ruleLimit),
                    child: rule,
                  ),
                  if (values.isNotEmpty || inline != null) ...[
                    const SizedBox(width: 8),
                    if (values.isNotEmpty)
                      Flexible(
                        child: Tooltip(
                          message: values,
                          excludeFromSemantics: true,
                          child: detail,
                        ),
                      ),
                    ?inline,
                  ],
                ],
              );
        if (!splitHeading && (label == null || inline != null)) {
          return firstLine;
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            firstLine,
            if (splitHeading)
              if (inline != null)
                Row(
                  children: [
                    if (values.isNotEmpty) Flexible(child: detail),
                    inline,
                  ],
                )
              else if (values.isNotEmpty)
                detail,
            if (inline == null) ?label,
          ],
        );
      },
    );
    return Focus(
      focusNode: focus,
      onFocusChange: focusChanged,
      onKeyEvent: (_, event) => onKey(event),
      includeSemantics: false,
      child: Builder(
        builder: (context) => Semantics(
          key: ValueKey('incident-${row.id}'),
          label: a11y,
          button: true,
          expanded: open,
          focusable: true,
          focused: Focus.of(context).hasFocus,
          container: true,
          excludeSemantics: true,
          onTap: onToggle,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: Container(
                constraints: BoxConstraints(
                  minHeight: incidentRowHeight(context, width),
                ),
                decoration: BoxDecoration(
                  color: open || tinted ? colors.held : colors.surface,
                  border: Border(
                    bottom: BorderSide(color: colors.line),
                  ),
                ),
                foregroundDecoration: focus.hasFocus
                    ? BoxDecoration(
                        border: Border.all(width: 2, color: colors.link),
                      )
                    : null,
                alignment: Alignment.centerLeft,
                padding: EdgeInsets.symmetric(
                  horizontal: consoleMargin(width),
                  vertical: width < 700 ? 8 : 4,
                ),
                child: _IncidentCells(
                  width: width,
                  cells: [
                    arrow,
                    Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: 1,
                      child: ConsoleSeverity(
                        severity: row.currentSeverity,
                        chip: true,
                        emphasize: row.currentSeverity != null,
                        peakSeverity: peak,
                      ),
                    ),
                    if (width >= 700 && width < _singleLineIncidentWidth)
                      Text.rich(
                        TextSpan(
                          text: 'Peak ',
                          children: [
                            TextSpan(
                              text: _severityWord(peak),
                              style: peakDiffers
                                  ? TextStyle(
                                      color: colors.ink,
                                      fontWeight: FontWeight.w700,
                                    )
                                  : null,
                            ),
                          ],
                        ),
                        style: TextStyle(color: colors.muted),
                      )
                    else
                      Text(
                        width < 700
                            ? (peakDiffers ? 'peak ${peak ?? 'none'}' : '')
                            : _severityWord(peak),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: width >= 700 && peakDiffers
                              ? colors.ink
                              : colors.muted,
                          fontWeight: width >= 700 && peakDiffers
                              ? FontWeight.w700
                              : null,
                        ),
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_statusIcon(row), size: 13, color: colors.muted),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(lifecycle),
                        ),
                      ],
                    ),
                    Text(
                      width < 700
                          ? '${row.id}, opened'
                          : width <= 1000
                          ? 'No. ${row.id}'
                          : row.id,
                      style: TextStyle(color: colors.muted),
                    ),
                    heading,
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (owner != null) ...[
                          Icon(
                            Icons.person_outline,
                            size: 15,
                            color: colors.ink,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: Text(
                            acknowledged,
                            maxLines: owner == null ? null : 1,
                            overflow: owner == null
                                ? null
                                : TextOverflow.ellipsis,
                            style: TextStyle(
                              color: owner == null && row.status != 'open'
                                  ? colors.muted
                                  : colors.ink,
                              fontWeight: owner == null && row.status == 'open'
                                  ? FontWeight.w700
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(count, textAlign: TextAlign.right),
                    ConsoleTime(
                      value: row.openedAt,
                      now: now,
                      focusable: false,
                    ),
                    if (!fresh)
                      ConsoleTime(
                        value: row.lastChange,
                        now: now,
                        focusable: false,
                        prefix: width < 700 ? 'Changed ' : '',
                      )
                    else
                      Wrap(
                        spacing: 4,
                        alignment: WrapAlignment.end,
                        children: [
                          ConsoleTime(
                            value: row.lastChange,
                            now: now,
                            focusable: false,
                            prefix: width < 700 ? 'Changed ' : '',
                          ),
                          Text(
                            'New',
                            style: TextStyle(
                              color: colors.link,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _severityWord(String? severity) => severity == null
      ? 'None'
      : '${severity[0].toUpperCase()}${severity.substring(1)}';

  static IconData _statusIcon(ConsoleIncidentView row) => switch (row) {
    ConsoleIncidentView(mergedInto: final String _) => Icons.merge,
    ConsoleIncidentView(status: 'closed') =>
      Icons.indeterminate_check_box_outlined,
    ConsoleIncidentView(status: 'resolved') => Icons.check_circle_outline,
    ConsoleIncidentView(splitFrom: final String _) => Icons.call_split,
    ConsoleIncidentView(wasReopened: true) => Icons.history,
    _ => Icons.circle_outlined,
  };
}

final class _OpeningGrouping extends StatelessWidget {
  const _OpeningGrouping({
    required this.row,
    required this.width,
    required this.sources,
    required this.related,
  });
  final ConsoleIncidentView row;
  final double width;
  final ConsoleSourceIds sources;
  final List<ConsoleIncidentRelation> related;

  @override
  Widget build(BuildContext context) {
    final one = row.members == 1;
    final splitFrom = row.splitFrom;
    final prefix = splitFrom == null
        ? 'Rule '
        : 'This incident keeps the grouping of incident $splitFrom: rule ';
    final values = grouping(row, expanded: true);
    final introduction = switch (splitFrom) {
      String() => values.isEmpty ? '' : ', ',
      _ when one => ' grouped this alert by ',
      _ when related.any((r) => r.kind == 'merge' && !r.outgoing) =>
        ' put these alerts together, except those merged in, because they share ',
      _ => ' put these alerts together because they share ',
    };
    final namespace = row.namespace;
    final id = namespace != null && isSourceNamespace(namespace)
        ? namespace
        : null;
    final ending = id != null && width > 1000 ? sources.shortened(id) : null;
    final suffix = switch ((namespace, splitFrom, id, one)) {
      (null, _, _, _) => '',
      (_, String(), null, _) => ', namespace ',
      (_, String(), String(), _) => ', source ',
      (_, _, String(), true) => ', and by its source ',
      (_, _, String(), false) => ', and come from source ',
      (_, _, null, true) => ', and by the namespace of its source, ',
      _ => ', and come from sources in namespace ',
    };
    WidgetSpan inline(Widget child) => WidgetSpan(
      child: child,
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
    );
    final explanation = Text.rich(
      TextSpan(
        children: [
          TextSpan(text: prefix),
          TextSpan(
            text: row.ruleId,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: '$introduction$values$suffix'),
          if (ending != null)
            inline(
              Tooltip(
                message: id!,
                excludeFromSemantics: true,
                child: Text('$ending.'),
              ),
            )
          else if (id != null)
            for (final part in sourceIdSegments(id))
              inline(
                Text(part.endsWith('-') ? part : '$part.', softWrap: false),
              )
          else
            TextSpan(text: '${namespace ?? ''}.'),
        ],
      ),
      semanticsLabel:
          '$prefix${row.ruleId}$introduction$values$suffix${ending == null ? namespace ?? '' : 'ending $ending'}.',
    );
    return id == null ? explanation : ConsoleTextSelection(child: explanation);
  }
}

/// One incident's facts and member history in the surrounding scroll view.
final class IncidentDetails extends StatefulWidget {
  const IncidentDetails({
    super.key,
    required this.row,
    required this.panel,
    required this.reading,
    required this.preserveReading,
    required this.width,
    required this.controller,
    required this.onLink,
    required this.onCollapse,
    required this.onSpeech,
  });
  final ConsoleIncidentView row;
  final IncidentPanel panel;
  final ConsoleReadingPosition reading;
  final VoidCallback preserveReading;
  final double width;
  final IncidentFeedController controller;
  final ValueChanged<String> onLink;
  final VoidCallback onCollapse;
  final ValueChanged<String> onSpeech;
  @override
  State<IncidentDetails> createState() => _IncidentDetailsState();
}

final class _IncidentDetailsState extends State<IncidentDetails> {
  final _count = FocusNode(skipTraversal: true);
  final _member = FocusNode(skipTraversal: true);
  final _firstNew = GlobalKey();
  String? _focusAlert;
  bool _pageInFlight = false;
  late List<ConsoleIncidentRelation> _lastRelated;

  @override
  void initState() {
    super.initState();
    _lastRelated = widget.panel.related;
  }

  @override
  void didUpdateWidget(IncidentDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    final related = widget.panel.related;
    if (identical(_lastRelated, related)) return;
    _lastRelated = related;
    widget.preserveReading();
  }

  @override
  void dispose() {
    _count.dispose();
    _member.dispose();
    super.dispose();
  }

  Future<void> _page(
    Future<void> Function(String) action, {
    bool arrivals = false,
    bool retry = false,
  }) async {
    if (_pageInFlight) return;
    _pageInFlight = true;
    final size = widget.panel.renderedRows.length;
    await action(widget.row.id);
    if (!mounted) return;
    _pageInFlight = false;
    final panel = widget.panel;
    if (panel.failed || panel.frozenAt != null) return;
    final rows = panel.renderedRows;
    if (arrivals) {
      _count.requestFocus();
    } else if (!retry && rows.length > size) {
      setState(() => _focusAlert = rows[size].alertId);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final context = _firstNew.currentContext;
        if (context != null) {
          _member.requestFocus();
          unawaited(Scrollable.ensureVisible(context));
        }
      });
    }
    if (rows.length != size) {
      widget.onSpeech(
        '${consoleCount(rows.length)} of ${consoleCount(widget.row.members)} alerts shown.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final panel = widget.panel;
    final width = widget.width;
    final colors = ConsoleColors.of(context);
    final now = widget.controller.clock();
    final rows = panel.renderedRows;
    final sources = widget.controller.sourceIds;
    final frozen = panel.frozenAt;
    final related = panel.related;
    final arrivals = panel.arrivals(row.members);
    final margin = EdgeInsets.fromLTRB(
      consoleMargin(width) + (width < 700 ? 0 : 36),
      0,
      consoleMargin(width),
      0,
    );
    final bodyFacts = <Widget>[
      if (frozen != null)
        _notice(
          'This incident is no longer among the 500 listed. Its details stay as they were at ${consoleClock(frozen)} until you collapse it.',
        ),
      if (ruleNotice(row) case final notice?) _notice(notice),
      _OpeningGrouping(
        row: row,
        width: width,
        sources: sources,
        related: related,
      ),
      const SizedBox(height: 8),
      if (width >= _twoColumnFactsWidth)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 7,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _statusFacts(row, related, now, labelWidth: 92),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _timingFacts(row, now),
              ),
            ),
          ],
        )
      else ...[
        ..._statusFacts(row, related, now),
        ..._timingFacts(row, now),
      ],
    ];
    return SliverSemantics(
      label: 'Incident ${row.id} details',
      container: true,
      explicitChildNodes: true,
      role: SemanticsRole.region,
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: ColoredBox(
              color: colors.panel,
              child: Padding(
                padding: margin.add(const EdgeInsets.symmetric(vertical: 12)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ...bodyFacts,
                    const SizedBox(height: 8),
                    Focus(
                      focusNode: _count,
                      child: Semantics(
                        headingLevel: 3,
                        child: Text(
                          incidentAlerts(row.members, row.firing),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    if (frozen == null && arrivals > 0 && rows.isNotEmpty)
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          Text(
                            '${consoleCount(arrivals)} ${arrivals == 1 ? 'alert' : 'alerts'} joined.',
                          ),
                          TextButton(
                            onPressed: panel.loading
                                ? null
                                : () => _page(
                                    widget.controller.showArrivals,
                                    arrivals: true,
                                  ),
                            child: const Text('Show them'),
                          ),
                        ],
                      ),
                    if (panel.loading && !panel.failed && rows.isEmpty)
                      Semantics(
                        liveRegion: true,
                        child: const Text('Loading alerts'),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (panel.loading && !panel.failed && rows.isEmpty)
            SliverToBoxAdapter(
              child: ColoredBox(
                color: colors.panel,
                child: Padding(
                  padding: margin,
                  child: Column(
                    children: List.generate(
                      row.members.clamp(0, 50),
                      (_) => const ConsoleSkeleton(
                        height: 34,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (!panel.loading || rows.isNotEmpty)
            SliverSemantics(
              label: 'Alerts in incident ${row.id}',
              container: true,
              role: SemanticsRole.table,
              explicitChildNodes: true,
              sliver: SliverMainAxisGroup(
                slivers: [
                  if (width >= 700)
                    SliverToBoxAdapter(
                      child: ColoredBox(
                        color: colors.panel,
                        child: Padding(
                          padding: margin,
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 30),
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(color: colors.lineStrong),
                                bottom: BorderSide(color: colors.line),
                              ),
                            ),
                            child: DefaultTextStyle(
                              style: Theme.of(context).textTheme.bodySmall!,
                              child: _MemberCells(
                                width: width,
                                sources: sources,
                                heading: true,
                                cells: [
                                  const Text('State'),
                                  const Text('Severity'),
                                  const Text('Alert'),
                                  if (width > 1000)
                                    ConsoleSourceHeader(ids: sources)
                                  else
                                    const SizedBox.shrink(),
                                  const Text('Joined'),
                                  const Text('Left'),
                                  const SizedBox.shrink(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  SliverList.builder(
                    itemCount: rows.length,
                    addSemanticIndexes: false,
                    itemBuilder: (context, index) {
                      final member = rows[index];
                      final item = ConsoleReadingRow(
                        key: ValueKey(member.alertId),
                        position: widget.reading,
                        child: _MemberRow(
                          member: member,
                          width: width,
                          now: now,
                          controller: widget.controller,
                          onLink: widget.onLink,
                          margin: margin,
                        ),
                      );
                      if (member.alertId != _focusAlert) return item;
                      return Focus(
                        key: _firstNew,
                        focusNode: _member,
                        includeSemantics: false,
                        child: item,
                      );
                    },
                  ),
                ],
              ),
            ),
          SliverToBoxAdapter(
            child: ColoredBox(
              color: colors.panel,
              child: Padding(
                padding: margin.add(const EdgeInsets.symmetric(vertical: 6)),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (panel.failed && frozen == null) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          rows.isEmpty
                              ? 'The alerts in this incident did not load.'
                              : 'The next alerts did not load. The ${consoleCount(rows.length)} above loaded earlier and may have changed since.',
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            _page(widget.controller.retryMembers, retry: true),
                        child: const Text('Try again'),
                      ),
                    ] else if (frozen == null && panel.hasMore) ...[
                      TextButton(
                        onPressed: panel.loading
                            ? null
                            : () => _page(widget.controller.loadMore),
                        child: const Text('Show 200 more'),
                      ),
                      Text(
                        '${consoleCount(rows.length)} of ${consoleCount(row.members)} shown, most severe first',
                        style: TextStyle(color: colors.muted),
                      ),
                    ],
                    TextButton(
                      onPressed: widget.onCollapse,
                      child: const Text('Collapse incident'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _statusFacts(
    ConsoleIncidentView row,
    List<ConsoleIncidentRelation> related,
    DateTime now, {
    double labelWidth = 132,
  }) {
    final status = incidentExplanation(row, related, now);
    final target = status.incidentId;
    ConsoleIncidentRelation? statusRelation;
    final other = <ConsoleIncidentRelation>[];
    for (final relation in related) {
      if (_inStatus(relation, row, target)) {
        statusRelation = relation;
      } else {
        other.add(relation);
      }
    }
    return [
      _fact(
        'Status',
        target == null
            ? Text(status.before)
            : _reference(
                id: target,
                before: status.before,
                after: status.after,
                capitalized: status.capitalized,
                crossed: statusRelation?.crossed ?? true,
              ),
        labelWidth: labelWidth,
      ),
      _fact('Severity', Text(severityExplanation(row)), labelWidth: labelWidth),
      if (other.isNotEmpty)
        _fact(
          'Related',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              for (final relation in other) _related(relation, now),
            ],
          ),
          labelWidth: labelWidth,
        ),
    ];
  }

  bool _inStatus(
    ConsoleIncidentRelation relation,
    ConsoleIncidentView row,
    String? target,
  ) =>
      relation.incidentId == target &&
      switch ((relation.kind, relation.outgoing)) {
        ('merge', true) => row.mergedInto == target,
        ('split', false) => row.status == 'open' && row.splitFrom == target,
        ('cap', true) => row.status == 'open' && row.admissionEnd == 'cap',
        _ => false,
      };

  List<Widget> _timingFacts(ConsoleIncidentView row, DateTime now) => [
    _fact(
      'Acknowledged by',
      Text(
        row.owner == null
            ? (row.status == 'open' ? 'Nobody yet' : 'Nobody')
            : '${row.owner}${row.acknowledgedAt == null ? '' : ' at ${incidentDetailTime(row.acknowledgedAt!, now)}'}',
      ),
    ),
    _fact('Opened', Text(consoleExactTime(row.openedAt))),
    if (row.lastChange case final at?)
      _fact('Last change', Text(consoleExactTime(at))),
  ];

  Widget _notice(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: TextStyle(color: ConsoleColors.of(context).muted)),
  );

  Widget _fact(String label, Widget value, {double labelWidth = 132}) =>
      widget.width < 700
      ? Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(color: ConsoleColors.of(context).muted),
              ),
              value,
            ],
          ),
        )
      : Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: labelWidth,
                child: Text(
                  label,
                  style: TextStyle(color: ConsoleColors.of(context).muted),
                ),
              ),
              Expanded(child: value),
            ],
          ),
        );

  Widget _related(ConsoleIncidentRelation relation, DateTime now) {
    final id = relation.incidentId;
    final at = consoleShortTime(relation.occurredAt, now);
    final (before, after) = switch ((relation.kind, relation.outgoing)) {
      ('merge', true) => ('Merged into ', ' at $at.'),
      ('merge', false) => ('', ' was merged into this one at $at.'),
      ('split', true) => ('', ' was split off from this one at $at.'),
      ('split', false) => ('Split off from ', ' at $at.'),
      ('cap', false) => ('Follows ', ', which reached its age limit.'),
      ('closed', false) => ('Follows ', ', which was closed.'),
      ('resolved', false) => ('Follows ', ', which had resolved.'),
      ('cap', true) => (
        'Followed by ',
        ' at ${incidentDetailTime(relation.openedAt, now, seconds: false)}.',
      ),
      ('closed' || 'resolved', true) => (
        'Followed by ',
        ' at ${incidentDetailTime(relation.occurredAt, now, seconds: false)}.',
      ),
      _ => ('Linked by hand at $at to ', '.'),
    };
    return _reference(
      id: id,
      before: before,
      after: after,
      capitalized: before.isEmpty,
      crossed: relation.crossed,
      manual: relation.kind == 'manual',
    );
  }

  Widget _reference({
    required String id,
    required String before,
    required String after,
    required bool capitalized,
    bool crossed = true,
    bool manual = false,
  }) {
    final caption = '${capitalized ? 'Incident' : 'incident'} $id';
    if (widget.controller.currentRow(id) == null) {
      const belowThreshold = "below its rule's threshold and not listed";
      final note = crossed ? 'not in this list' : belowThreshold;
      final sentence = !crossed && manual
          ? '$before$caption, which is $belowThreshold.'
          : '$before$caption ($note)$after';
      return Semantics(container: true, child: Text(sentence));
    }
    return _incidentLinkLine(
      id: id,
      caption: caption,
      label: caption,
      before: before,
      after: after,
      onLink: widget.onLink,
      touch: widget.width < 700,
    );
  }
}

Widget _incidentLinkLine({
  required String id,
  required String caption,
  required String label,
  required String before,
  required String after,
  required ValueChanged<String> onLink,
  required bool touch,
}) {
  final line = Text.rich(
    TextSpan(
      children: [
        if (before.isNotEmpty)
          TextSpan(text: before, semanticsIdentifier: 'reference-prefix'),
        _incidentLinkSpan(
          _IncidentLink(
            id: id,
            label: label,
            caption: caption,
            onLink: onLink,
            order: before.isEmpty ? -.5 : .5,
          ),
        ),
        if (after.isNotEmpty)
          TextSpan(text: after, semanticsIdentifier: 'reference-suffix'),
      ],
    ),
  );
  if (!touch) return line;
  // Give the whole line to touch without padding the inline link.
  return GestureDetector(
    excludeFromSemantics: true,
    behavior: HitTestBehavior.opaque,
    onTap: () => onLink(id),
    child: Align(alignment: Alignment.topLeft, heightFactor: 1, child: line),
  );
}

WidgetSpan _incidentLinkSpan(_IncidentLink link) => WidgetSpan(
  child: link,
  alignment: PlaceholderAlignment.baseline,
  baseline: TextBaseline.alphabetic,
);

final class _IncidentLink extends StatelessWidget {
  const _IncidentLink({
    required this.id,
    required this.label,
    required this.caption,
    required this.onLink,
    this.order,
  });
  final String id, label, caption;
  final double? order;
  final ValueChanged<String> onLink;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: label,
    link: true,
    sortKey: order == null ? null : OrdinalSortKey(order!),
    child: InkWell(
      onTap: () => onLink(id),
      child: ExcludeSemantics(
        child: Text(
          caption,
          style: TextStyle(
            color: ConsoleColors.of(context).link,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    ),
  );
}

final class _MemberCells extends StatelessWidget {
  const _MemberCells({
    required this.width,
    required this.sources,
    required this._cells,
    this.heading = false,
    this.sourceLink,
  });
  final double width;
  final List<Widget> _cells;
  final bool heading;
  final ConsoleSourceIds sources;
  final Widget? sourceLink;
  @override
  Widget build(BuildContext context) {
    final cells = [
      for (final entry in _cells)
        Semantics(
          container: true,
          explicitChildNodes: true,
          role: heading ? SemanticsRole.columnHeader : SemanticsRole.cell,
          child: entry,
        ),
    ];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      role: SemanticsRole.row,
      child: _layout(cells),
    );
  }

  Widget _layout(List<Widget> cells) {
    if (width < 700) {
      final identity = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [cells[2], cells[3]],
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: 8, children: [cells[0], cells[1]]),
          if (sourceLink case final link?)
            Row(
              children: [
                Expanded(child: identity),
                link,
              ],
            )
          else
            identity,
          cells[4],
          cells[5],
          cells[6],
        ],
      );
    }
    if (width <= 1000) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 92, child: cells[0]),
          SizedBox(width: 111, child: cells[1]),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cells[2],
                if (!heading) ...[cells[3], cells[6]],
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 117,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cells[4],
                if (!heading) cells[5],
              ],
            ),
          ),
          SizedBox(width: 24, child: sourceLink),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(width: 108, child: cells[0]),
        SizedBox(width: 128, child: cells[1]),
        Expanded(flex: 4, child: cells[2]),
        const SizedBox(width: 8),
        SizedBox(width: sources.needsFullColumn ? 160 : 130, child: cells[3]),
        const SizedBox(width: 8),
        SizedBox(width: width > 1000 ? 154 : 117, child: cells[4]),
        SizedBox(width: width > 1000 ? 108 : 92, child: cells[5]),
        Expanded(flex: 2, child: cells[6]),
        SizedBox(width: 24, child: sourceLink),
      ],
    );
  }
}

final class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.width,
    required this.now,
    required this.controller,
    required this.onLink,
    required this.margin,
  });
  final ConsoleIncidentMember member;
  final double width;
  final DateTime now;
  final EdgeInsets margin;
  final IncidentFeedController controller;
  final ValueChanged<String> onLink;
  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final state = member.active
        ? 'Firing'
        : switch (member.departure) {
            'cleared' => 'Cleared',
            'merge' || 'split' => 'Moved',
            _ => 'Left',
          };
    final join = incidentDetailTime(member.firstJoined, now);
    final joined = member.rejoined
        ? '$join, again ${incidentDetailTime(member.lastJoined, now)}'
        : join;
    final left = member.leftAt;
    final destination = member.departureIncidentId;
    final leftText = left == null
        ? ''
        : incidentDetailTime(left, now, seconds: destination == null);
    final opens =
        destination != null && controller.currentRow(destination) != null;
    final onPhone = width < 700;
    final movedPrefix = onPhone ? 'Moved to ' : 'To ';
    final departure = member.active
        ? const SizedBox.shrink()
        : destination == null
        ? Text('${onPhone ? '$state ' : ''}$leftText')
        : opens
        ? _incidentLinkLine(
            id: destination,
            label: 'Moved to incident $destination',
            caption: destination,
            before: movedPrefix,
            after: ', $leftText',
            onLink: onLink,
            touch: onPhone,
          )
        : Text('$movedPrefix$destination, $leftText');
    final uri = Uri.tryParse(member.sourceUrl ?? '');
    final source =
        uri == null ||
            !uri.hasAuthority ||
            uri.scheme != 'http' && uri.scheme != 'https'
        ? null
        : Link(
            uri: uri,
            target: LinkTarget.blank,
            builder: (context, follow) => IconButton(
              onPressed: follow,
              tooltip: 'Open source',
              color: colors.link,
              icon: const Icon(Icons.open_in_new, size: 15),
              constraints: BoxConstraints.tightFor(
                width: onPhone ? 44 : 24,
                height: onPhone ? 44 : 24,
              ),
              padding: EdgeInsets.zero,
            ),
          );
    final other = member.alsoIn;
    return ColoredBox(
      color: colors.panel,
      child: Container(
        padding: margin.add(const EdgeInsets.symmetric(vertical: 4)),
        constraints: const BoxConstraints(minHeight: 34),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.line)),
        ),
        child: _MemberCells(
          width: width,
          sources: controller.sourceIds,
          sourceLink: source,
          cells: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state != 'Left')
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: Icon(
                        state == 'Firing'
                            ? Icons.circle
                            : state == 'Cleared'
                            ? Icons.check
                            : Icons.arrow_forward,
                        size: state == 'Firing' ? 8 : 13,
                        color: member.active ? colors.ink : colors.muted,
                      ),
                    ),
                  ),
                Flexible(
                  child: Text(
                    state,
                    style: TextStyle(
                      color: member.active ? colors.ink : colors.muted,
                      fontWeight: member.active ? FontWeight.w700 : null,
                    ),
                  ),
                ),
              ],
            ),
            ConsoleSeverity(
              severity: member.severity,
              emphasize: true,
              muted: !member.active,
            ),
            Text(
              member.summary ?? 'Details of this alert have expired',
              style: TextStyle(
                color: member.active ? colors.ink : colors.muted,
              ),
            ),
            ConsoleSourceLabel(
              id: member.source,
              ids: controller.sourceIds,
              wide: width > 1000,
              style: width > 1000
                  ? Theme.of(context).textTheme.bodySmall
                  : TextStyle(color: colors.muted),
            ),
            Text(onPhone ? 'Joined $joined' : joined),
            departure,
            if (other.isEmpty)
              const SizedBox.shrink()
            else if (other.length == 1 &&
                controller.currentRow(other.single) != null)
              _incidentLinkLine(
                id: other.single,
                caption: other.single,
                label: 'Also in incident ${other.single}',
                before: 'Also in ',
                after: '',
                onLink: onLink,
                touch: onPhone,
              )
            else
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Also in ',
                      semanticsIdentifier: 'membership-prefix',
                    ),
                    for (var i = 0; i < other.length; i++) ...[
                      if (i > 0) const TextSpan(text: ', '),
                      if (controller.currentRow(other[i]) != null)
                        _incidentLinkSpan(
                          _IncidentLink(
                            id: other[i],
                            label: 'Also in incident ${other[i]}',
                            caption: other[i],
                            onLink: onLink,
                          ),
                        )
                      else
                        TextSpan(text: other[i]),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
