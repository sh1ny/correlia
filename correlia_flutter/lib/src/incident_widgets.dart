import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey, SemanticsRole;
import 'package:url_launcher/link.dart';

import 'console_connection.dart';
import 'console_foundation.dart';
import 'console_glyph.dart';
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
    this.count,
    this.highlighted = false,
    this.padding,
  });
  final double width;
  final String text;
  final int? count;
  final bool highlighted;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final total = count;
    final label = Text(text, style: TextStyle(color: colors.muted));
    return Container(
      padding:
          padding ??
          EdgeInsets.fromLTRB(
            consoleMargin(width),
            total == null ? 10 : 16,
            consoleMargin(width),
            total == null ? 10 : (width < 700 ? 8 : 6),
          ),
      decoration: padding == null
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.line)),
            )
          : null,
      alignment: Alignment.centerLeft,
      child: total == null
          ? (highlighted
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.held,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: [
                        BoxShadow(color: colors.held, spreadRadius: 4),
                      ],
                    ),
                    child: label,
                  )
                : label)
          : Semantics(
              headingLevel: 2,
              child: Text.rich(
                TextSpan(
                  text: text,
                  children: [
                    const TextSpan(
                      text: ' ',
                      style: TextStyle(letterSpacing: 4),
                    ),
                    TextSpan(
                      text: consoleCount(total),
                      style: TextStyle(
                        color: colors.muted,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
                style: TextStyle(
                  color: colors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
    );
  }
}

/// A loading incident using the same layout as the populated list.
final class IncidentSkeleton extends StatelessWidget {
  const IncidentSkeleton({super.key, required this.width, required this.index});
  final double width;
  final int index;

  @override
  Widget build(BuildContext context) => _SkeletonRow(
    height: incidentRowHeight(context, width),
    padding: EdgeInsets.symmetric(horizontal: consoleMargin(width)),
    child: _IncidentCells(
      width: width,
      cells: [
        const SizedBox.shrink(),
        const _SkeletonBar(78),
        const _SkeletonBar(52),
        const _SkeletonBar(70),
        const _SkeletonBar(34),
        LayoutBuilder(
          builder: (context, constraints) => Flex(
            direction: width < _singleLineIncidentWidth
                ? Axis.vertical
                : Axis.horizontal,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              _SkeletonBar(
                const [.46, .38, .52, .30][index % 4] * constraints.maxWidth,
              ),
              _SkeletonBar(
                const [.24, .32, .20, .36][index % 4] * constraints.maxWidth,
              ),
            ],
          ),
        ),
        const _SkeletonBar(96),
        const _SkeletonBar(80, right: true),
        const _SkeletonBar(58, right: true),
        const _SkeletonBar(58, right: true),
      ],
    ),
  );
}

final class _MemberSkeleton extends StatelessWidget {
  const _MemberSkeleton(this.width, this.index, this.sources);
  final double width;
  final int index;
  final ConsoleSourceIds sources;

  @override
  Widget build(BuildContext context) => _SkeletonRow(
    height: width < 700 ? 54 : 34,
    child: width < 700
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Row(
                spacing: 14,
                children: [
                  const _SkeletonBar(60),
                  const _SkeletonBar(74),
                  const Spacer(),
                  _SkeletonBar(index.isEven ? 27 : 21),
                  const SizedBox(width: 3),
                ],
              ),
              const _SkeletonBar(64),
            ],
          )
        : _MemberCells(
            width: width,
            sources: sources,
            cells: [
              const _SkeletonBar(60),
              const _SkeletonBar(74),
              _SkeletonBar(
                [.62, .48, .71, .55, .66][index % 5],
                fraction: true,
              ),
              const _SkeletonBar(80),
              const _SkeletonBar(64),
              const SizedBox.shrink(),
              const SizedBox.shrink(),
            ],
          ),
  );
}

final class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({required this.height, required this.child, this.padding});
  final double height;
  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      height: height,
      alignment: Alignment.centerLeft,
      padding: padding,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: ConsoleColors.of(context).line),
        ),
      ),
      child: child,
    ),
  );
}

final class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar(this.width, {this.fraction = false, this.right = false});
  final double width;
  final bool fraction, right;

  @override
  Widget build(BuildContext context) {
    final color = ConsoleColors.of(context).dark
        ? const Color(0xff22373c)
        : const Color(0xffdce6e7);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = fraction && constraints.hasBoundedWidth
            ? constraints.maxWidth * width
            : fraction
            ? 160 * width
            : width;
        return Align(
          alignment: right ? Alignment.centerRight : Alignment.centerLeft,
          heightFactor: 1,
          widthFactor: 1,
          child: Container(
            width: size,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        );
      },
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
        color: colors.surface,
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
      spacing: 2,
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
      final enlarged = MediaQuery.textScalerOf(context).scale(15) > 15;
      Widget sides(Widget first, Widget second) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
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
        spacing: 3,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                inline(1, 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Flexible(child: cells[3]),
                    cells[0],
                  ],
                ),
              ],
            ),
          ),
          cells[5],
          if (enlarged) ...[cells[6], cells[7]] else sides(cells[6], cells[7]),
          DefaultTextStyle.merge(
            style: const TextStyle(fontSize: 14, height: 20 / 14),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 3,
                children: [cells[8], cells[9]],
              ),
            ),
          ),
        ],
      );
    }
    final narrow = width <= 1000;
    final compact = width <= 1100;
    final singleLine = width >= _singleLineIncidentWidth;
    final scale = (MediaQuery.textScalerOf(context).scale(15) / 15).clamp(1, 2);
    SizedBox column(double base, Widget child) =>
        SizedBox(width: base * scale, child: child);
    return Row(
      children: [
        column(32, Align(alignment: Alignment.centerLeft, child: cells[0])),
        column(
          singleLine ? 124 : (compact ? 118 : 124),
          !singleLine && !headings ? stack(1, 2) : cells[1],
        ),
        if (singleLine) column(76, cells[2]),
        column(
          singleLine ? 154 : 160,
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: narrow && !headings ? stack(3, 4) : cells[3],
          ),
        ),
        if (!narrow) column(singleLine ? 52 : 64, cells[4]),
        Expanded(child: cells[5]),
        if (!headings || !narrow) const SizedBox(width: 8),
        if (!narrow) column(singleLine ? 152 : (compact ? 116 : 142), cells[6]),
        column(
          singleLine
              ? 164
              : (narrow ? (headings ? 38 : 146) : (compact ? 110 : 126)),
          narrow && !headings
              ? right(stack(7, 6, trailing: true))
              : right(cells[7]),
        ),
        column(
          113,
          !singleLine
              ? (headings
                    ? const Text(
                        'Opened, changed',
                        textAlign: TextAlign.right,
                      )
                    : right(stack(8, 9, trailing: true)))
              : right(cells[8]),
        ),
        if (singleLine) column(105, right(cells[9])),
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
    this.keyboardFocus = false,
  });
  final double width;
  final ConsoleIncidentView row;
  final String values;
  final bool distinguishNamespace;
  final ConsoleSourceIds sources;
  final DateTime now;
  final bool open, tinted, fresh, keyboardFocus;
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
        'Incident ${row.id}, $lifecycle. $severity $count. Rule ${row.ruleId}${values.isEmpty ? '' : ', $values'}$scopeSuffix. ${owner == null ? acknowledged : 'Acknowledged by ${actorName(owner, removed: row.ownerRemoved)}'}. Opened ${consoleShortTime(row.openedAt, now)}${row.lastChange == null ? '' : ', last change ${consoleShortTime(row.lastChange!, now)}'}.';
    final arrow = ExcludeSemantics(
      child: AnimatedRotation(
        turns: open ? 0.25 : 0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        child: ConsoleGlyph(ConsoleSymbol.chevron, color: colors.muted),
      ),
    );
    final enlarged = MediaQuery.textScalerOf(context).scale(15) > 15;
    final overflow = enlarged ? TextOverflow.visible : TextOverflow.ellipsis;
    final rule = Text(
      row.ruleId,
      maxLines: enlarged ? null : (width < 700 ? 2 : 1),
      overflow: overflow,
      style: row.status == 'open'
          ? const TextStyle(fontWeight: FontWeight.w600)
          : null,
    );
    final peak = row.peakSeverity;
    final peakDiffers = peak != row.currentSeverity;
    final detail = Text(
      values,
      maxLines: enlarged ? null : (width <= 1000 ? 2 : 1),
      overflow: overflow,
      textWidthBasis: TextWidthBasis.longestLine,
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
                    12;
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
                    const SizedBox(width: 12),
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
                    bottom: BorderSide(
                      color: open ? colors.lineStrong : colors.line,
                    ),
                  ),
                ),
                foregroundDecoration: focus.hasFocus && keyboardFocus
                    ? BoxDecoration(
                        border: Border.all(width: 2, color: colors.link),
                      )
                    : null,
                alignment: Alignment.centerLeft,
                padding: EdgeInsets.symmetric(
                  horizontal: consoleMargin(width),
                  vertical: width < 700 ? 11 : 4,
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
                        maxLines: enlarged ? null : 1,
                        overflow: overflow,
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
                        ConsoleGlyph(_statusIcon(row), color: colors.ink),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(lifecycle),
                        ),
                      ],
                    ),
                    Text(
                      width <= 1000 ? 'No. ${row.id}' : row.id,
                      style: width <= 1000 && width >= 700
                          ? TextStyle(color: colors.muted)
                          : null,
                    ),
                    heading,
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (owner != null && (width < 700 || width > 1000)) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: ConsoleGlyph(
                              ConsoleSymbol.person,
                              color: colors.ink,
                            ),
                          ),
                          const SizedBox(width: 7),
                        ],
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: width >= 700 && width <= 1000
                                ? CrossAxisAlignment.end
                                : CrossAxisAlignment.start,
                            children: [
                              Text(
                                acknowledged,
                                maxLines: owner == null || enlarged ? null : 1,
                                overflow: owner == null ? null : overflow,
                                textAlign:
                                    owner != null &&
                                        enlarged &&
                                        width >= 700 &&
                                        width <= 1000
                                    ? TextAlign.end
                                    : null,
                                style: TextStyle(
                                  color: owner == null && row.status != 'open'
                                      ? colors.muted
                                      : colors.ink,
                                  fontWeight:
                                      owner == null && row.status == 'open'
                                      ? FontWeight.w700
                                      : null,
                                ),
                              ),
                              if (row.ownerRemoved)
                                Text(
                                  personRemoved,
                                  style: TextStyle(
                                    color: colors.muted,
                                    fontSize: 13,
                                    height: 16 / 13,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Text(
                      count,
                      textAlign: TextAlign.right,
                    ),
                    ConsoleTime(
                      value: row.openedAt,
                      now: now,
                      focusable: false,
                      prefix: width < 700 ? '${row.id}, opened ' : '',
                      wrap: width < 700,
                    ),
                    if (!fresh)
                      ConsoleTime(
                        value: row.lastChange,
                        now: now,
                        focusable: false,
                        prefix: width < 700 ? 'Changed ' : '',
                        mutedPrefix: width < 700,
                        wrap: width < 700,
                      )
                    else
                      Wrap(
                        spacing: 4,
                        alignment: WrapAlignment.end,
                        children: [
                          Text(
                            'New',
                            style: TextStyle(
                              color: colors.link,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          ConsoleTime(
                            value: row.lastChange,
                            now: now,
                            focusable: false,
                            prefix: width < 700 ? 'Changed ' : '',
                            mutedPrefix: width < 700,
                            wrap: width < 700,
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

  static ConsoleSymbol _statusIcon(ConsoleIncidentView row) => switch (row) {
    ConsoleIncidentView(mergedInto: final String _) => ConsoleSymbol.merge,
    ConsoleIncidentView(status: 'closed') => ConsoleSymbol.closed,
    ConsoleIncidentView(status: 'resolved') => ConsoleSymbol.resolved,
    ConsoleIncidentView(splitFrom: final String _) => ConsoleSymbol.split,
    ConsoleIncidentView(wasReopened: true) => ConsoleSymbol.reopen,
    _ => ConsoleSymbol.open,
  };
}

final class _OpeningGrouping extends StatelessWidget {
  const _OpeningGrouping({
    required this.row,
    required this.width,
    required this.sources,
    required this.related,
    required this.linkedElsewhere,
  });
  final ConsoleIncidentView row;
  final double width;
  final ConsoleSourceIds sources;
  final List<ConsoleIncidentRelation> related;
  final bool linkedElsewhere;

  @override
  Widget build(BuildContext context) {
    final one = row.members == 1;
    final splitFrom = row.splitFrom;
    final mergedIn = related.any((r) => r.kind == 'merge' && !r.outgoing);
    // Behind a hidden link, alerts may have come or gone by hand. Then the rule
    // did not put exactly these alerts together.
    final stated = row.wasSplitOff || linkedElsewhere && !mergedIn;
    final prefix = splitFrom != null
        ? 'This incident keeps the grouping of incident $splitFrom: rule '
        : stated
        ? 'This incident has this grouping: rule '
        : 'Rule ';
    final values = grouping(row, expanded: true);
    final introduction = switch (stated) {
      true => values.isEmpty ? '' : ', ',
      _ when one => ' grouped this alert by ',
      _ when mergedIn =>
        ' put these alerts together, except those merged in, because they share ',
      _ => ' put these alerts together because they share ',
    };
    final namespace = row.namespace;
    final id = namespace != null && isSourceNamespace(namespace)
        ? namespace
        : null;
    final ending = id != null && width > 1000 ? sources.shortened(id) : null;
    final suffix = switch ((namespace, stated, id, one)) {
      (null, _, _, _) => '',
      (_, true, null, _) => ', namespace ',
      (_, true, String(), _) => ', source ',
      (_, _, String(), true) => ', and by its source ',
      (_, _, String(), false) => ', and come from source ',
      (_, _, null, true) => ', and by the namespace of its source, ',
      _ => ', and come from sources in namespace ',
    };
    // The sentence already applies the reader's text size to the ID. The tooltip
    // is drawn outside the sentence, so it still scales by itself.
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
                child: MediaQuery.withNoTextScaling(child: Text('$ending.')),
              ),
            )
          else if (id != null)
            for (final part in sourceIdSegments(id))
              inline(
                MediaQuery.withNoTextScaling(
                  child: Text(
                    part.endsWith('-') ? part : '$part.',
                    softWrap: false,
                  ),
                ),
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
    required this.onReturnFocus,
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
  final VoidCallback onReturnFocus;
  final ValueChanged<String> onSpeech;
  @override
  State<IncidentDetails> createState() => _IncidentDetailsState();
}

final class _IncidentDetailsState extends State<IncidentDetails> {
  final _count = FocusNode(skipTraversal: true);
  final _member = FocusNode(skipTraversal: true);
  final _refreshRetry = FocusNode();
  final _firstNew = GlobalKey();
  String? _focusAlert;
  bool _pageInFlight = false;
  late List<ConsoleIncidentRelation> _lastRelated;
  late bool _showedRefreshFailure;
  int _refreshAnnouncement = 0;
  bool _announceFailure = false;
  int? _announcedLoadedCount;

  bool get _showRefreshFailure =>
      widget.panel.refreshFailed &&
      widget.panel.frozenAt == null &&
      (widget.controller.phase == ConsolePhase.live ||
          widget.controller.phase == ConsolePhase.delayed);

  @override
  void initState() {
    super.initState();
    _lastRelated = widget.panel.related;
    _showedRefreshFailure = _showRefreshFailure;
    if (_showedRefreshFailure) _claimRefreshAnnouncement();
  }

  void _claimRefreshAnnouncement() {
    if (widget.panel.takeRefreshFailureAnnouncement()) {
      _refreshAnnouncement++;
      _announceFailure = true;
    }
  }

  @override
  void didUpdateWidget(IncidentDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    final related = widget.panel.related;
    final refreshFailure = _showRefreshFailure;
    if (!identical(_lastRelated, related) ||
        _showedRefreshFailure != refreshFailure) {
      widget.preserveReading();
    }
    _lastRelated = related;
    if (refreshFailure) {
      _claimRefreshAnnouncement();
      _announcedLoadedCount = null;
    } else if (_showedRefreshFailure && !widget.panel.refreshFailed) {
      _announcedLoadedCount = widget.panel.renderedRows.length;
      if (_refreshRetry.hasPrimaryFocus) widget.onReturnFocus();
    } else if (_announcedLoadedCount != widget.panel.renderedRows.length) {
      _announcedLoadedCount = null;
    }
    if (!refreshFailure) _announceFailure = false;
    _showedRefreshFailure = refreshFailure;
  }

  @override
  void dispose() {
    _count.dispose();
    _member.dispose();
    _refreshRetry.dispose();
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
    if (panel.failed || panel.refreshFailed || panel.frozenAt != null) return;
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
    final initialLoad = panel.loading && !panel.failed && rows.isEmpty;
    final refreshFailure = _showRefreshFailure;
    final failed = panel.failed && frozen == null && !panel.refreshFailed;
    final initialFailure = failed && rows.isEmpty;
    final separatePageWarning = failed && (initialFailure || width < 700);
    String pageFailureText() => initialFailure
        ? 'The alerts in this incident did not load.'
        : 'The next alerts did not load. The ${consoleCount(rows.length)} above loaded earlier and may have changed since.';
    Widget retryPage() => ConsoleAction(
      width: width,
      label: 'Try again',
      onPressed: () => _page(widget.controller.retryMembers, retry: true),
    );
    Widget failureNotice(String text, {Key? key, bool live = true}) =>
        Semantics(
          key: key,
          liveRegion: live,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: ConsoleWarning(color: colors.ink),
              ),
              Flexible(child: Text(text)),
            ],
          ),
        );
    final margin = EdgeInsets.fromLTRB(
      width < 700
          ? 16
          : width < 1240
          ? 58
          : 60,
      0,
      consoleMargin(width),
      0,
    );
    final zeroWidth = TextPainter.computeWidth(
      text: TextSpan(text: '0', style: Theme.of(context).textTheme.bodyMedium),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    final bodyFacts = <Widget>[
      if (frozen != null)
        _notice(
          'This incident is no longer among the 500 listed. Its details stay as they were at ${consoleClock(frozen)} until you collapse it.',
        ),
      if (ruleNotice(row) case final notice?) _notice(notice),
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: zeroWidth * 110),
        child: _OpeningGrouping(
          row: row,
          width: width,
          sources: sources,
          related: related,
          linkedElsewhere: panel.linkedElsewhere,
        ),
      ),
      const SizedBox(height: 12),
      if (width >= _twoColumnFactsWidth)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _statusFacts(row, panel, now, labelWidth: 92),
              ),
            ),
            const SizedBox(width: 48),
            SizedBox(
              width: 420,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _timingFacts(row, now),
              ),
            ),
          ],
        )
      else ...[
        ..._statusFacts(row, panel, now),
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
                padding: margin.add(
                  EdgeInsets.only(top: width < 700 ? 14 : 16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ...bodyFacts,
                    SizedBox(height: width < 700 ? 16 : 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 36),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 16,
                          children: [
                            Focus(
                              focusNode: _count,
                              child: Semantics(
                                headingLevel: 3,
                                child: Text(
                                  incidentAlerts(row.members, row.firing),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            if (frozen == null &&
                                arrivals > 0 &&
                                rows.isNotEmpty)
                              ConsoleMessageAction(
                                text:
                                    '${consoleCount(arrivals)} ${arrivals == 1 ? 'alert' : 'alerts'} joined.',
                                style: TextStyle(color: colors.muted),
                                label: 'Show them',
                                action: ConsoleAction(
                                  width: width,
                                  label: 'Show them',
                                  onPressed:
                                      panel.loading || panel.refreshFailed
                                      ? null
                                      : () => _page(
                                          widget.controller.showArrivals,
                                          arrivals: true,
                                        ),
                                ),
                              ),
                            if (initialLoad)
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  'Loading alerts',
                                  style: TextStyle(color: colors.muted),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (refreshFailure) ...[
                      const SizedBox(height: 8),
                      failureNotice(
                        rows.length == 1
                            ? 'This alert did not update. It loaded earlier and may have changed since.'
                            : 'These alerts did not update. They loaded earlier and may have changed since.',
                        key: ValueKey(_refreshAnnouncement),
                        live: _announceFailure,
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: MediaQuery.textScalerOf(context).scale(15) > 15
                            ? double.infinity
                            : null,
                        child: ConsoleAction(
                          width: width,
                          label: 'Try again',
                          focusNode: _refreshRetry,
                          onPressed: () {
                            if (panel.loading) return;
                            widget.preserveReading();
                            unawaited(widget.controller.retryMembers(row.id));
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_announcedLoadedCount case final count?)
                      Semantics(
                        liveRegion: true,
                        container: true,
                        label:
                            '${consoleCount(count)} ${count == 1 ? 'alert' : 'alerts'} loaded.',
                        child: const SizedBox(width: 1, height: 1),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (!initialFailure)
            SliverSemantics(
              label: 'Alerts in incident ${row.id}',
              container: true,
              role: SemanticsRole.table,
              explicitChildNodes: true,
              sliver: SliverMainAxisGroup(
                slivers: [
                  if (width < 700)
                    SliverToBoxAdapter(
                      child: ColoredBox(
                        color: colors.panel,
                        child: Padding(
                          padding: margin,
                          child: SizedBox(
                            height: 1,
                            child: ColoredBox(color: colors.lineStrong),
                          ),
                        ),
                      ),
                    ),
                  if (width >= 700)
                    SliverToBoxAdapter(
                      child: ColoredBox(
                        color: colors.panel,
                        child: Padding(
                          padding: margin,
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 28),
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
                  if (initialLoad)
                    SliverToBoxAdapter(
                      key: const ValueKey('member-placeholders'),
                      child: ColoredBox(
                        color: colors.panel,
                        child: Padding(
                          padding: margin,
                          child: Column(
                            children: [
                              for (
                                var index = 0;
                                index < row.members.clamp(0, 50);
                                index++
                              )
                                _MemberSkeleton(width, index, sources),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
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
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.panel,
                border: Border(bottom: BorderSide(color: colors.lineStrong)),
              ),
              child: Padding(
                padding: margin.add(
                  EdgeInsets.only(
                    top: initialFailure && width < 700
                        ? 8
                        : !initialFailure && (failed || panel.hasMore)
                        ? 12
                        : 0,
                    bottom: width < 700 ? 18 : 20,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (separatePageWarning) ...[
                      failureNotice(pageFailureText()),
                      SizedBox(height: width < 700 && !initialFailure ? 16 : 8),
                    ],
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (separatePageWarning)
                          SizedBox(
                            width:
                                MediaQuery.textScalerOf(context).scale(15) > 15
                                ? double.infinity
                                : null,
                            child: retryPage(),
                          )
                        else if (failed)
                          ConsoleMessageAction(
                            text: pageFailureText(),
                            label: 'Try again',
                            warning: true,
                            action: retryPage(),
                          )
                        else if (frozen == null &&
                            !panel.refreshFailed &&
                            panel.hasMore)
                          ConsoleMessageAction(
                            text:
                                '${consoleCount(rows.length)} of ${consoleCount(row.members)} shown, most severe first',
                            style: TextStyle(color: colors.muted),
                            label: 'Show 200 more',
                            actionFirst: true,
                            action: ConsoleAction(
                              width: width,
                              label: 'Show 200 more',
                              onPressed: panel.loading
                                  ? null
                                  : () => _page(widget.controller.loadMore),
                            ),
                          ),
                        if (frozen != null ||
                            (rows.isNotEmpty &&
                                (panel.failed || row.members > 50)))
                          ConsoleAction(
                            width: width,
                            label: 'Collapse incident',
                            onPressed: widget.onCollapse,
                          ),
                      ],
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
    IncidentPanel panel,
    DateTime now, {
    double labelWidth = 132,
  }) {
    final related = panel.related;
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
      if (other.isNotEmpty || panel.linkedElsewhere)
        _fact(
          'Related',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              for (final relation in other) _related(relation, now),
              if (panel.linkedElsewhere)
                Semantics(
                  container: true,
                  child: const Text('linked elsewhere'),
                ),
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
            : '${actorName(row.owner!, removed: row.ownerRemoved)}${row.acknowledgedAt == null ? '' : ' at ${incidentDetailTime(row.acknowledgedAt!, now)}'}',
      ),
    ),
    _fact('Opened', Text(consoleExactTime(row.openedAt))),
    if (row.lastChange case final at?)
      _fact('Last change', Text(consoleExactTime(at))),
  ];

  Widget _notice(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: ConsoleGlyph(
            ConsoleSymbol.information,
            color: ConsoleColors.of(context).ink,
          ),
        ),
        Flexible(child: Text(text)),
      ],
    ),
  );

  Widget _fact(String label, Widget value, {double labelWidth = 132}) =>
      widget.width < 700
      ? Padding(
          padding: const EdgeInsets.only(bottom: 10),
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
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width:
                    labelWidth *
                    (MediaQuery.textScalerOf(context).scale(15) / 15).clamp(
                      1,
                      2,
                    ),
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
  TextStyle? style,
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
            fontSize: style?.fontSize,
          ),
        ),
        if (after.isNotEmpty)
          TextSpan(text: after, semanticsIdentifier: 'reference-suffix'),
      ],
    ),
    style: style,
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
  // The surrounding text already applies the reader's text size.
  child: MediaQuery.withNoTextScaling(child: link),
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
    this.fontSize,
  });
  final String id, label, caption;
  final double? order;

  /// The size of the sentence, when it differs from the surrounding text.
  final double? fontSize;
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
            fontSize: fontSize,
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
      child: _layout(context, cells),
    );
  }

  Widget _layout(BuildContext context, List<Widget> cells) {
    if (width < 700) {
      final identity = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [cells[2], cells[3]],
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 3,
        children: [
          Wrap(spacing: 14, children: [cells[0], cells[1]]),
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
    final scale = (MediaQuery.textScalerOf(context).scale(15) / 15).clamp(1, 2);
    SizedBox column(double base, Widget? child) =>
        SizedBox(width: base * scale, child: child);
    if (width <= 1000) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: 12,
        children: [
          column(80, cells[0]),
          column(100, cells[1]),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cells[2],
                if (!heading) ...[cells[3], cells[6]],
              ],
            ),
          ),
          column(
            84,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cells[4],
                if (!heading) cells[5],
              ],
            ),
          ),
          column(20, sourceLink),
        ],
      );
    }
    final full = width >= _twoColumnFactsWidth;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: full ? 16 : 12,
      children: [
        column(full ? 92 : 84, cells[0]),
        column(full ? 112 : 106, cells[1]),
        Expanded(
          child: full || heading
              ? cells[2]
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [cells[2], cells[6]],
                ),
        ),
        column(sources.needsFullColumn ? 160 : (full ? 136 : 120), cells[3]),
        column(full ? 168 : 92, cells[4]),
        column(full ? 108 : 92, cells[5]),
        if (full) column(120, cells[6]),
        column(20, sourceLink),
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
    final departureStyle = TextStyle(
      color: colors.muted,
      fontSize: width <= 1000 ? 14 : null,
    );
    final movedPrefix = onPhone ? 'Moved to ' : 'To ';
    final departure = member.active || left == null && destination == null
        ? const SizedBox.shrink()
        : destination == null
        ? Text('${onPhone ? '$state ' : ''}$leftText', style: departureStyle)
        : opens
        ? _incidentLinkLine(
            id: destination,
            label: 'Moved to incident $destination',
            caption: destination,
            before: movedPrefix,
            after: ', $leftText',
            onLink: onLink,
            touch: onPhone,
            style: departureStyle,
          )
        : Text('$movedPrefix$destination, $leftText', style: departureStyle);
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
              icon: const ConsoleGlyph(ConsoleSymbol.sourceLink),
              constraints: BoxConstraints.tightFor(
                width: onPhone
                    ? 44
                    : MediaQuery.textScalerOf(context).scale(24),
                height: onPhone
                    ? 44
                    : MediaQuery.textScalerOf(context).scale(24),
              ),
              padding: EdgeInsets.zero,
            ),
          );
    final related = member.alsoIn;
    final other =
        !member.active && destination != null && related.contains(destination)
        ? [
            for (final id in related)
              if (id != destination) id,
          ]
        : related;
    return ColoredBox(
      color: colors.panel,
      child: Padding(
        padding: margin,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: onPhone ? 10 : 5),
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
                        child: ConsoleGlyph(
                          state == 'Firing'
                              ? ConsoleSymbol.live
                              : state == 'Cleared'
                              ? ConsoleSymbol.cleared
                              : ConsoleSymbol.moved,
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
                style: TextStyle(
                  color: colors.muted,
                  fontSize:
                      width > 1000 &&
                          controller.sourceIds.shortened(member.source ?? '') !=
                              null
                      ? 15
                      : 14,
                ),
              ),
              Text(
                onPhone ? 'Joined $joined' : joined,
                style: onPhone
                    ? TextStyle(color: colors.muted, fontSize: 14)
                    : null,
              ),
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
      ),
    );
  }
}
