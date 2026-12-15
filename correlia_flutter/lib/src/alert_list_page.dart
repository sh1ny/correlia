import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/link.dart';

import 'alert_feed_controller.dart';
import 'console_connection.dart';
import 'console_foundation.dart';

/// The bounded, live firing-alert view of the development console.
final class AlertListPage extends StatefulWidget {
  const AlertListPage({super.key, required this.controller});
  final AlertFeedController controller;

  @override
  State<AlertListPage> createState() => _AlertListPageState();
}

final class _AlertListPageState extends State<AlertListPage> {
  String _filter = '';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final controller = widget.controller;
        final width = consoleLayoutWidth(context, constraints.maxWidth);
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
        final status = consoleConnectionText(
          controller.phase,
          controller.lastRead,
          controller.retryDelay,
          held: controller.heldDelay,
        );
        final total = alerts.length + controller.omittedCount;
        final count = controller.omittedCount > 0
            ? '${consoleCount(alerts.length)} of ${consoleCount(total)} firing alerts shown, most severe first'
            : controller.partial
            ? 'Partial list · refreshing bounds'
            : '${consoleCount(total)} firing ${total == 1 ? 'alert' : 'alerts'} shown, most severe first';
        final firstFailure =
            controller.phase == ConsolePhase.error &&
            controller.lastRead == null;
        return Material(
          color: colors.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConsoleStatusLine(
                width: width,
                live: status != null,
                child: Text(
                  status ??
                      (controller.lastRead == null ? 'Loading alerts' : count),
                ),
              ),
              if (controller.lastRead != null)
                Padding(
                  padding: padding.add(const EdgeInsets.symmetric(vertical: 6)),
                  child: TextField(
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Filter by summary, source or severity',
                      prefixIcon: Icon(Icons.search, size: 18),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) =>
                        setState(() => _filter = value.toLowerCase()),
                  ),
                ),
              if (width >= 700 && filtered.isNotEmpty)
                ColoredBox(
                  color: colors.panel,
                  child: Padding(
                    padding: padding,
                    child: const SizedBox(
                      height: 32,
                      child: _WideAlertCells(
                        severity: Text('Severity'),
                        alert: Text('Alert'),
                        source: Text('Source'),
                        age: Text('Firing for'),
                        time: Text('Last observed'),
                        action: SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: SelectionArea(
                  child: firstFailure
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('The alerts did not load'),
                              const Text(
                                'The server reported an error. The console tries again by itself every 10 seconds.',
                              ),
                              TextButton(
                                onPressed: controller.pull,
                                child: const Text('Try now'),
                              ),
                            ],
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
                          itemCount: filtered.length,
                          itemBuilder: (context, index) => _AlertRow(
                            key: ValueKey(filtered[index].id),
                            alert: filtered[index],
                            now: controller.clock(),
                            width: width,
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
  final Widget severity, alert, source, age, time, action;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 96, child: severity),
      Expanded(flex: 5, child: alert),
      const SizedBox(width: 12),
      Expanded(flex: 2, child: source),
      const SizedBox(width: 12),
      SizedBox(width: 96, child: age),
      SizedBox(width: 120, child: time),
      SizedBox(width: 100, child: action),
    ],
  );
}

final class _AlertRow extends StatelessWidget {
  const _AlertRow({
    super.key,
    required this.alert,
    required this.now,
    required this.width,
  });
  final AlertView alert;
  final DateTime now;
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final firing = alert.firingSince;
    final age = firing == null ? 'Unknown' : _age(now.difference(firing));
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
                    icon: const Icon(Icons.open_in_new, size: 16),
                    tooltip: 'Open source',
                  )
                : TextButton(
                    onPressed: follow,
                    child: const Text('Open source'),
                  ),
          )
        : const SizedBox.shrink();
    final severity = Align(
      alignment: Alignment.centerLeft,
      child: ConsoleSeverity(severity: alert.severity, chip: true),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label:
          '${alert.severity}: ${alert.summary}; source ${alert.sourceInstance}',
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: EdgeInsets.symmetric(
          horizontal: consoleMargin(width),
          vertical: 4,
        ),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.line)),
        ),
        child: width >= 700
            ? _WideAlertCells(
                severity: severity,
                alert: Text(alert.summary),
                source: Text(alert.sourceInstance),
                age: Text(age),
                time: ConsoleTime(value: alert.lastObservedAt, now: now),
                action: action,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  severity,
                  Text(alert.summary),
                  Text(alert.sourceInstance),
                  Wrap(
                    spacing: 8,
                    children: [
                      Text('Firing for $age'),
                      ConsoleTime(value: alert.lastObservedAt, now: now),
                    ],
                  ),
                  action,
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
