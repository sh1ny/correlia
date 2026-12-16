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
  }

  @override
  void didUpdateWidget(AlertListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.sourceIds.removeListener(_sourceChanged);
    widget.controller.sourceIds.addListener(_sourceChanged);
  }

  void _sourceChanged() {
    _reading.preserve(_scroll);
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.sourceIds.removeListener(_sourceChanged);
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
        final filtered = _filter.isEmpty
            ? alerts
            : alerts
                  .where(
                    (a) => '${a.summary} ${a.sourceInstance} ${a.severity}'
                        .toLowerCase()
                        .contains(_filter),
                  )
                  .toList();
        if ((!wide || filtered.isEmpty) && _sourceFocus.hasFocus) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _filterFocus.requestFocus();
          });
        }
        final status = consoleConnectionText(
          controller.phase,
          controller.lastRead,
          controller.retryDelay,
          held: controller.heldDelay,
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
        return Material(
          color: colors.surface,
          animationDuration: Duration.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
              if (controller.lastRead != null)
                Container(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: colors.line)),
                  ),
                  padding: padding.add(
                    EdgeInsets.symmetric(vertical: width < 700 ? 8 : 10),
                  ),
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: width < 700 ? double.infinity : 380,
                    constraints: BoxConstraints(
                      minHeight: width < 700 ? 44 : 36,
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
                              horizontal: 10,
                              vertical: 8,
                            ),
                            hintText: 'Filter by summary, source or severity',
                            hintMaxLines: 3,
                            hintStyle: TextStyle(color: colors.muted),
                            prefixIconConstraints: const BoxConstraints(
                              minWidth: 34,
                            ),
                            prefixIcon: Center(
                              widthFactor: 1.6,
                              heightFactor: 1,
                              child: ConsoleGlyph(
                                ConsoleSymbol.search,
                                color: colors.ink,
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
              if (width >= 700 && filtered.isNotEmpty)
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
                      : filtered.isEmpty
                      ? Center(
                          child: Text(
                            controller.lastRead == null
                                ? (controller.phase == ConsolePhase.loading
                                      ? 'Loading alerts'
                                      : controller.phase.label)
                                : _filter.isEmpty
                                ? 'No firing alerts'
                                : 'No alerts match',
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
          width: 110 * scale,
          child: Align(alignment: Alignment.centerRight, child: age),
        ),
        SizedBox(
          width: 120 * scale,
          child: Align(alignment: Alignment.centerRight, child: time),
        ),
        SizedBox(
          width: (source == null ? 20 : 128) * scale,
          child: Align(alignment: Alignment.centerRight, child: action),
        ),
      ],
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
      ids: sources,
      wide: wide,
      style: TextStyle(color: colors.muted, fontSize: width < 700 ? 14 : 15),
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
                : TextButton.icon(
                    onPressed: follow,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.only(left: 5),
                      minimumSize: Size(0, width < 700 ? 44 : 32),
                    ),
                    icon: const ConsoleGlyph(ConsoleSymbol.sourceLink),
                    label: const Text(
                      'Open source',
                      style: TextStyle(decoration: TextDecoration.underline),
                    ),
                  ),
          )
        : const SizedBox.shrink();
    final severity = Align(
      alignment: Alignment.centerLeft,
      child: ConsoleSeverity(severity: alert.severity, emphasize: true),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label:
          '${alert.severity}: ${alert.summary}; ${sources.alertRowLabel(alert.sourceInstance)}',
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
                  Text(alert.summary),
                  id,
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
