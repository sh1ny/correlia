import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';

import 'console_connection.dart';
import 'console_foundation.dart';
import 'incident_feed_controller.dart';

/// The current incident window with read-only member panels in the list.
final class IncidentListPage extends StatelessWidget {
  const IncidentListPage({super.key, required this.controller});
  final IncidentFeedController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final width = consoleLayoutWidth(context, constraints.maxWidth);
        final colors = ConsoleColors.of(context);
        final window = controller.window;
        final status = consoleConnectionText(
          controller.phase,
          controller.lastRead,
          controller.retryDelay,
        );
        final slivers = <Widget>[];
        if (window == null) {
          if (controller.phase == ConsolePhase.error) {
            slivers.add(
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('The incidents did not load'),
                      const Text(
                        'The server reported an error. The console tries again by itself every 10 seconds.',
                      ),
                      TextButton(
                        onPressed: controller.pull,
                        child: const Text('Try now'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          } else if (controller.phase == ConsolePhase.loading) {
            slivers.add(
              SliverList.builder(
                itemCount: 14,
                itemBuilder: (context, index) => const _Skeleton(),
              ),
            );
          }
        } else if (window.rows.isEmpty) {
          slivers.add(
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      window.hasRules
                          ? 'No incidents yet'
                          : 'No correlation rules are configured',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (window.hasRules)
                      const Text(
                        'An incident appears here by itself when firing alerts match a correlation rule and reach its threshold.',
                      ),
                  ],
                ),
              ),
            ),
          );
        } else {
          for (final open in [true, false]) {
            final rows = window.rows.where((i) => (i.status == 'open') == open);
            final total = open ? window.openTotal : window.endedTotal;
            slivers.add(
              SliverToBoxAdapter(
                child: Semantics(
                  headingLevel: 2,
                  child: Text(
                    '${open ? 'Open' : 'Resolved and closed'} ${consoleCount(total)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            );
            if (rows.isEmpty)
              slivers.add(
                SliverToBoxAdapter(
                  child: Text(
                    open
                        ? 'No incident is open.'
                        : 'No incident is resolved or closed.',
                  ),
                ),
              );
            for (final row in rows) {
              final panel = controller.panel(row.id);
              slivers.add(
                SliverToBoxAdapter(
                  child: Material(
                    color: colors.surface,
                    child: InkWell(
                      key: ValueKey('incident-${row.id}'),
                      onTap: () => panel == null
                          ? unawaited(controller.open(row.id))
                          : controller.collapse(row.id),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 40),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: colors.line),
                          ),
                        ),
                        child: Wrap(
                          spacing: 16,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ConsoleSeverity(
                              severity: row.currentSeverity,
                              chip: true,
                            ),
                            ConsoleSeverity(severity: row.peakSeverity),
                            Text(
                              row.status == 'open'
                                  ? 'Open'
                                  : row.status == 'resolved'
                                  ? 'Resolved'
                                  : 'Closed by hand',
                            ),
                            Text(row.id),
                            Text(row.ruleId),
                            Text(row.owner ?? 'Not acknowledged'),
                            Text('${row.firing} of ${row.members} firing'),
                            ConsoleTime(
                              value: row.openedAt,
                              now: controller.clock(),
                            ),
                            ConsoleTime(
                              value: row.lastChange,
                              now: controller.clock(),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
              if (panel != null) {
                final loaded = panel.rows.toList(growable: false);
                slivers.add(SliverToBoxAdapter(child: _PanelFacts(row: row)));
                if (panel.loading && loaded.isEmpty) {
                  slivers.add(
                    SliverToBoxAdapter(
                      child: Semantics(
                        liveRegion: true,
                        child: const Text('Loading alerts'),
                      ),
                    ),
                  );
                }
                slivers.add(
                  SliverList.builder(
                    itemCount: loaded.length,
                    itemBuilder: (context, index) =>
                        _MemberLine(member: loaded[index]),
                  ),
                );
                slivers.add(
                  SliverToBoxAdapter(
                    child: Wrap(
                      spacing: 12,
                      children: [
                        if (panel.failed) ...[
                          Text(
                            loaded.isEmpty
                                ? 'The alerts in this incident did not load.'
                                : 'The next alerts did not load. The ${consoleCount(loaded.length)} above loaded earlier and may have changed since.',
                          ),
                          TextButton(
                            onPressed: () => controller.retryMembers(row.id),
                            child: const Text('Try again'),
                          ),
                        ] else if (panel.hasMore)
                          TextButton(
                            onPressed: panel.loading
                                ? null
                                : () => controller.loadMore(row.id),
                            child: const Text('Show 200 more'),
                          ),
                        TextButton(
                          onPressed: () => controller.collapse(row.id),
                          child: const Text('Collapse incident'),
                        ),
                      ],
                    ),
                  ),
                );
              }
            }
          }
        }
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
                      (window == null
                          ? 'Loading incidents'
                          : 'Last update ${consoleClock(controller.lastRead!)}'),
                ),
              ),
              Expanded(
                child: SelectionArea(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: consoleMargin(width),
                    ),
                    child: CustomScrollView(slivers: slivers),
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

final class _PanelFacts extends StatelessWidget {
  const _PanelFacts({required this.row});
  final ConsoleIncidentView row;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: ConsoleColors.of(context).panel,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Rule ${row.ruleId} put these alerts together because they share ${row.parts.map((p) => '${p.selector} = ${p.value ?? ''}').join(' and ')}.',
          ),
          Text('Acknowledged by ${row.owner ?? 'Not acknowledged'}'),
          Text('Opened ${consoleExactTime(row.openedAt)}'),
          if (row.lastChange case final at?)
            Text('Last change ${consoleExactTime(at)}'),
          Semantics(
            headingLevel: 3,
            child: Text(
              '${consoleCount(row.members)} alerts, ${consoleCount(row.firing)} firing',
            ),
          ),
        ],
      ),
    ),
  );
}

final class _MemberLine extends StatelessWidget {
  const _MemberLine({required this.member});
  final ConsoleIncidentMember member;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        Text(
          member.active
              ? 'Firing'
              : member.departure == 'cleared'
              ? 'Cleared'
              : member.departure == null
              ? 'Left'
              : 'Moved',
        ),
        ConsoleSeverity(severity: member.severity),
        Text(member.summary ?? 'Details of this alert have expired'),
        Text(member.source ?? 'Unknown'),
        Text(consoleClock(member.firstJoined)),
        if (member.leftAt case final left?) Text(consoleClock(left)),
      ],
    ),
  );
}

final class _Skeleton extends StatelessWidget {
  const _Skeleton();
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      height: 40,
      margin: const EdgeInsets.only(bottom: 1),
      color: ConsoleColors.of(context).panel,
    ),
  );
}
