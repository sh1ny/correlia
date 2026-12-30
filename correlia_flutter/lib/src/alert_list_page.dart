import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/link.dart';

import 'alert_feed_controller.dart';
import 'console_connection.dart';
import 'console_foundation.dart';
import 'console_glyph.dart';
import 'console_reading_position.dart';
import 'console_source_ids.dart';

/// The bounded, live firing-alert view of the development console.
final class AlertListPage extends StatefulWidget {
  const AlertListPage({super.key, required this.controller});
  final AlertFeedController controller;

  @override
  State<AlertListPage> createState() => _AlertListPageState();
}

final class _AlertListPageState extends State<AlertListPage> {
  String _filter = '';
  final _scroll = ScrollController();
  final _reading = ConsoleReadingPosition();
  final _filterFocus = FocusNode();
  final _sourceFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.sourceIds.addListener(_sourceChanged);
    widget.controller.addListener(_rowsChanged);
  }

  @override
  void didUpdateWidget(AlertListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.sourceIds.removeListener(_sourceChanged);
    oldWidget.controller.removeListener(_rowsChanged);
    widget.controller.sourceIds.addListener(_sourceChanged);
    widget.controller.addListener(_rowsChanged);
  }

  void _sourceChanged() {
    _reading.preserve(_scroll);
    setState(() {});
  }

  /// Holds the first visible row that stays, as a new name can change heights.
  void _rowsChanged() {
    _reading.preserve(
      _scroll,
      order: {
        for (final (index, alert) in _filtered.indexed)
          ValueKey(alert.id): index,
      },
    );
  }

  List<AlertView> get _filtered => _filter.isEmpty
      ? widget.controller.alerts
      : widget.controller.alerts
            .where(
              (a) =>
                  '${a.summary} ${a.sourceInstance} ${a.severity}'
                      .toLowerCase()
                      .contains(_filter) ||
                  (a.sourceName?.toLowerCase().contains(_filter) ?? false),
            )
            .toList();

  @override
  void dispose() {
    widget.controller.sourceIds.removeListener(_sourceChanged);
    widget.controller.removeListener(_rowsChanged);
    _scroll.dispose();
    _filterFocus.dispose();
    _sourceFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final controller = widget.controller;
        final width = consoleLayoutWidth(context, constraints.maxWidth);
        final sources = controller.sourceIds;
        final wide = width > 1000;
        final padding = EdgeInsets.symmetric(horizontal: consoleMargin(width));
        final colors = ConsoleColors.of(context);
        final alerts = controller.alerts;
        final filtered = _filtered;
        if ((!wide || filtered.isEmpty) && _sourceFocus.hasFocus) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _filterFocus.requestFocus();
          });
        }
        final status = consoleConnectionText(
          controller.phase,
          controller.lastRead,
          controller.retryDelay,
        );
        final total = alerts.length + controller.omittedCount;
        final String count;
        if (_filter.isNotEmpty) {
          final matches = filtered.length;
          final noun = matches == 1 && alerts.length == 1 ? 'alert' : 'alerts';
          final verb = matches == 1 ? 'matches' : 'match';
          final remaining = controller.omittedCount > 0
              ? ' ${consoleCount(total)} firing alerts in total.'
              : '';
          count =
              '${consoleCount(matches)} of ${consoleCount(alerts.length)} loaded $noun $verb the filter.$remaining';
        } else if (controller.omittedCount > 0) {
          count =
              '${consoleCount(alerts.length)} of ${consoleCount(total)} firing alerts shown, most severe first';
        } else if (controller.partial) {
          count = 'Partial list · refreshing bounds';
        } else {
          count =
              '${consoleCount(total)} firing ${total == 1 ? 'alert' : 'alerts'} shown, most severe first';
        }
        final firstFailure =
            controller.phase == ConsolePhase.error &&
            controller.lastRead == null;
        final loading =
            controller.lastRead == null &&
            !firstFailure &&
            controller.phase != ConsolePhase.denied;
        return Material(
          color: colors.surface,
          animationDuration: Duration.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (controller.lastRead != null)
                Container(
                  padding: padding.add(
                    EdgeInsets.symmetric(vertical: width < 700 ? 8 : 10),
                  ),
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: width < 700 ? double.infinity : 380,
                    constraints: BoxConstraints(
                      minHeight: width < 700 ? 44 : 32,
                    ),
                    child: ListenableBuilder(
                      listenable: _filterFocus,
                      builder: (context, field) => DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: _filterFocus.hasFocus
                                ? colors.link
                                : colors.lineStrong,
                            width: _filterFocus.hasFocus ? 2 : 1,
                          ),
                        ),
                        child: field,
                      ),
                      child: Center(
                        child: TextField(
                          focusNode: _filterFocus,
                          style: Theme.of(context).textTheme.bodyMedium,
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 5,
                            ),
                            hintText: 'Filter by summary, source or severity',
                            hintMaxLines: 3,
                            hintStyle: TextStyle(color: colors.muted),
                            prefixIconConstraints: const BoxConstraints(),
                            prefixIcon: Padding(
                              padding: const EdgeInsets.only(left: 9, right: 3),
                              child: ConsoleGlyph(
                                ConsoleSymbol.search,
                                color: colors.muted,
                              ),
                            ),
                          ),
                          onChanged: (value) =>
                              setState(() => _filter = value.toLowerCase()),
                        ),
                      ),
                    ),
                  ),
                ),
              if (!firstFailure)
                ConsoleStatusLine(
                  width: width,
                  warning: status != null,
                  live: status != null,
                  lastRead: status == null ? controller.lastRead : null,
                  tone: controller.phase == ConsolePhase.error
                      ? ConsoleTone.error
                      : status == null
                      ? ConsoleTone.plain
                      : ConsoleTone.warning,
                  child: Text(
                    status ??
                        (firstFailure
                            ? ''
                            : controller.lastRead == null
                            ? 'Loading alerts'
                            : count),
                  ),
                ),
              if (width >= 700 && (loading || filtered.isNotEmpty))
                Container(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: colors.lineStrong),
                    ),
                  ),
                  padding: padding,
                  constraints: const BoxConstraints(minHeight: 32),
                  child: DefaultTextStyle(
                    style: Theme.of(context).textTheme.bodySmall!,
                    child: _WideAlertCells(
                      severity: const Text('Severity'),
                      alert: const Text('Alert'),
                      source: wide
                          ? ConsoleSourceHeader(
                              ids: sources,
                              focusNode: _sourceFocus,
                            )
                          : null,
                      age: const Text('Firing for'),
                      time: const Text('Last observed'),
                      action: const SizedBox.shrink(),
                    ),
                  ),
                ),
              Expanded(
                child: SelectionArea(
                  child: firstFailure
                      ? SingleChildScrollView(
                          child: ConsoleBlank(
                            width: width,
                            title: 'The alerts did not load',
                            body:
                                'The server reported an error. The console tries again by itself every 10 seconds.',
                            action: ConsoleAction(
                              width: width,
                              label: 'Try now',
                              onPressed: controller.pull,
                            ),
                          ),
                        )
                      : loading
                      ? _AlertSkeletons(width: width)
                      : filtered.isEmpty
                      ? SingleChildScrollView(
                          child: Container(
                            alignment: Alignment.topCenter,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 60,
                            ),
                            child: Text(
                              controller.lastRead == null
                                  ? controller.phase.label
                                  : _filter.isEmpty
                                  ? 'No firing alerts'
                                  : 'No alerts match',
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: _scroll,
                          itemCount: filtered.length,
                          itemBuilder: (context, index) => ConsoleReadingRow(
                            key: ValueKey(filtered[index].id),
                            position: _reading,
                            child: _AlertRow(
                              alert: filtered[index],
                              now: controller.clock(),
                              width: width,
                              sources: sources,
                            ),
                          ),
                        ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

final class _WideAlertCells extends StatelessWidget {
  const _WideAlertCells({
    required this.severity,
    required this.alert,
    required this.source,
    required this.age,
    required this.time,
    required this.action,
  });
  final Widget severity, alert, age, time, action;
  final Widget? source;
  @override
  Widget build(BuildContext context) {
    final scale = (MediaQuery.textScalerOf(context).scale(15) / 15)
        .clamp(1, 2)
        .toDouble();
    return Row(
      spacing: 16,
      children: [
        SizedBox(width: 112 * scale, child: severity),
        Expanded(child: alert),
        if (source case final column?)
          SizedBox(width: 170 * scale, child: column),
        SizedBox(
          width: (source == null ? 90 : 110) * scale,
          child: Align(alignment: Alignment.centerRight, child: age),
        ),
        SizedBox(
          width: (source == null ? 110 : 120) * scale,
          child: Align(alignment: Alignment.centerRight, child: time),
        ),
        SizedBox(
          width: (source == null ? 24 : 112) * scale,
          child: Align(alignment: Alignment.centerRight, child: action),
        ),
      ],
    );
  }
}

/// The shape of the rows while the first alerts load.
final class _AlertSkeletons extends StatelessWidget {
  const _AlertSkeletons({required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    Widget bar({double? width, double share = 1}) => FractionallySizedBox(
      widthFactor: width == null ? share : null,
      child: Container(
        width: width,
        height: 10,
        decoration: BoxDecoration(
          color: colors.line,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    );
    return ExcludeSemantics(
      key: const ValueKey('alert-skeletons'),
      child: ListView.builder(
        itemCount: 14,
        itemBuilder: (context, index) {
          final alert = Align(
            alignment: Alignment.centerLeft,
            child: bar(share: const [.62, .48, .55, .4][index % 4]),
          );
          return Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: EdgeInsets.symmetric(
              horizontal: consoleMargin(width),
              vertical: width < 700 ? 11 : 6,
            ),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.line)),
            ),
            child: width >= 700
                ? _WideAlertCells(
                    severity: Row(children: [bar(width: 72)]),
                    alert: alert,
                    source: width > 1000
                        ? Row(children: [bar(width: 72)])
                        : null,
                    age: bar(width: 44),
                    time: bar(width: 56),
                    action: const SizedBox.shrink(),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [bar(width: 72), bar(width: 44)],
                      ),
                      alert,
                      const SizedBox.shrink(),
                    ],
                  ),
          );
        },
      ),
    );
  }
}

final class _AlertRow extends StatelessWidget {
  const _AlertRow({
    required this.alert,
    required this.now,
    required this.width,
    required this.sources,
  });
  final AlertView alert;
  final DateTime now;
  final double width;
  final ConsoleSourceIds sources;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final wide = width > 1000;
    final id = ConsoleSourceLabel(
      id: alert.sourceInstance,
      name: alert.sourceName,
      ids: sources,
      width: width,
      style: width < 700
          ? TextStyle(color: colors.muted, fontSize: 14, height: 20 / 14)
          : TextStyle(color: colors.muted),
    );
    final firing = alert.firingSince;
    final age = firing == null ? 'unknown' : _age(now.difference(firing));
    final uri = Uri.tryParse(alert.generatorUrl ?? '');
    final Widget action =
        uri != null &&
            (uri.scheme == 'http' || uri.scheme == 'https') &&
            uri.hasAuthority
        ? Link(
            uri: uri,
            target: LinkTarget.blank,
            builder: (context, follow) => width >= 700 && width <= 1000
                ? IconButton(
                    onPressed: follow,
                    color: colors.link,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minHeight: 32,
                      minWidth: 20,
                    ),
                    icon: const ConsoleGlyph(ConsoleSymbol.sourceLink),
                    tooltip: 'Open source',
                  )
                : TextButton(
                    onPressed: follow,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: Size(0, width < 700 ? 44 : 28),
                      visualDensity: VisualDensity.standard,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        const ConsoleGlyph(ConsoleSymbol.sourceLink),
                        Flexible(
                          child: Text(
                            'Open source',
                            style: consoleLinkText(
                              Theme.of(context).textTheme.bodyMedium!,
                              colors.link,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          )
        : const SizedBox.shrink();
    final severity = Align(
      alignment: Alignment.centerLeft,
      child: ConsoleSeverity(
        severity: alert.severity,
        chip: true,
        emphasize: true,
      ),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label:
          '${alert.severity}: ${alert.summary}; ${sources.alertRowLabel(alert.sourceInstance, alert.sourceName)}',
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: EdgeInsets.symmetric(
          horizontal: consoleMargin(width),
          vertical: width < 700 ? 11 : 6,
        ),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.line)),
        ),
        child: width >= 700
            ? _WideAlertCells(
                severity: severity,
                alert: wide
                    ? Text(alert.summary)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [Text(alert.summary), id],
                      ),
                source: wide ? id : null,
                age: Text(age),
                time: ConsoleTime(
                  value: alert.lastObservedAt,
                  now: now,
                  seconds: true,
                ),
                action: action,
              )
            : Column(
                spacing: 3,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: severity),
                      Text(age),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [Text(alert.summary), id],
                  ),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          DefaultTextStyle.merge(
                            style: TextStyle(color: colors.muted, fontSize: 14),
                            child: ConsoleTime(
                              value: alert.lastObservedAt,
                              now: now,
                              prefix: 'Last observed ',
                              seconds: true,
                            ),
                          ),
                          action,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  String _age(Duration age) {
    if (age.isNegative) return '0s';
    if (age.inDays > 0) return '${age.inDays}d ${age.inHours % 24}h';
    if (age.inHours > 0) return '${age.inHours}h ${age.inMinutes % 60}m';
    if (age.inMinutes > 0) return '${age.inMinutes}m';
    return '${age.inSeconds}s';
  }
}
