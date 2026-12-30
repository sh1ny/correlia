import 'package:correlia_client/correlia_client.dart';

import 'console_foundation.dart';
import 'console_source_ids.dart';

/// The lifecycle label is independent of the owner and severity.
///
/// Only a manual close records how many alerts were firing. Without that count
/// or a target, the incident was merged into one the person may not see.
String incidentStatus(ConsoleIncidentView row) => switch (row) {
  ConsoleIncidentView(mergedInto: final id?) => 'Merged into $id',
  ConsoleIncidentView(status: 'closed', firingAtClose: null) => 'Closed',
  ConsoleIncidentView(status: 'closed') => 'Closed by hand',
  ConsoleIncidentView(status: 'resolved') => 'Resolved',
  ConsoleIncidentView(splitFrom: final String _) => 'Open, split off',
  ConsoleIncidentView(wasReopened: true) => 'Open, reopened',
  _ => 'Open',
};

/// Facts that hold even when the other incident is withheld.
extension IncidentOrigin on ConsoleIncidentView {
  /// Whether this incident was split off, from a visible incident or not.
  bool get wasSplitOff => splitFrom != null || admissionEnd == 'split';
}

/// The line under the address of an owner who no longer has access.
const personRemoved = 'Person removed';

/// The full name of an actor, saying when that person no longer has access.
String actorName(String actor, {required bool removed}) =>
    removed ? '$actor (since removed from Correlia)' : actor;

/// The grouping values in their stored order, with redaction markers.
String grouping(ConsoleIncidentView row, {required bool expanded}) => row.parts
    .map((part) {
      final name = expanded ? part.selector : part.selector.split('.').last;
      return '$name = ${part.value ?? ''}${part.hashed
          ? ' (hashed)'
          : part.shortened
          ? '… (shortened)'
          : ''}';
    })
    .join(expanded ? ' and ' : ', ');

/// The independent notice about the current rule definition.
String? ruleNotice(ConsoleIncidentView row) => switch ((
  row.ruleState,
  row.status,
)) {
  ('edited', _) =>
    'This incident opened with a different version of this rule. It keeps the grouping and limits of that version.',
  ('removed', 'open') =>
    'This rule was removed. The incident still resolves when its alerts clear.',
  ('removed', _) => 'This rule was removed.',
  _ => null,
};

/// A status sentence with any incident reference separated for navigation.
typedef IncidentStatusText = ({
  String before,
  String? incidentId,
  bool capitalized,
  String after,
});

/// Keeps a short local time today and names the date of other observations.
String incidentDetailTime(DateTime at, DateTime now, {bool seconds = true}) {
  final local = at.toLocal();
  final today = now.toLocal();
  return (local.year, local.month, local.day) ==
          (today.year, today.month, today.day)
      ? consoleClock(at, seconds: seconds)
      : consoleExactTime(at);
}

/// Formats the status, with an ended state taking precedence over open history.
IncidentStatusText incidentExplanation(
  ConsoleIncidentView row,
  List<ConsoleIncidentRelation> related,
  DateTime now,
) {
  IncidentStatusText plain(String text) =>
      (before: text, incidentId: null, capitalized: false, after: '');
  String time(DateTime at) => incidentDetailTime(at, now);
  String actionTime(DateTime at) {
    final short = consoleShortTime(at, now);
    final clock = consoleClock(at);
    final length = short.lastIndexOf(' ');
    return length < 0
        ? 'at $clock'
        : 'on ${short.substring(0, length)} at $clock';
  }

  if (row.mergedInto case final target?) {
    final actor = row.closedBy;
    final at = row.closedAt;
    final moved = switch (row.mergedMembers) {
      null => 'The alerts that were firing moved there.',
      0 => 'No alert was firing.',
      1 => 'The alert that was firing moved there.',
      final count =>
        'The ${consoleCount(count)} alerts that were firing moved there.',
    };
    return (
      before: 'Merged into ',
      incidentId: target,
      capitalized: false,
      after:
          '${actor == null ? '' : ' by ${actorName(actor, removed: row.closedByRemoved)}'}${at == null ? '' : ' ${actionTime(at)}'}. $moved',
    );
  }
  if (row.status == 'closed') {
    final when = row.closedAt;
    final closed = when == null ? '' : ' ${actionTime(when)}';
    // A name here would read as a close by hand.
    if (row.firingAtClose == null) return plain('Closed$closed.');
    final who = row.closedBy;
    final firing = switch (row.firingAtClose!) {
      0 => ' No alert was firing.',
      1 =>
        ' 1 alert was still firing. It stays here, and new alerts do not join it.',
      final count =>
        ' ${consoleCount(count)} alerts were still firing. They stay here, and new alerts do not join it.',
    };
    return plain(
      'Closed${who == null ? ' by hand' : ' by ${actorName(who, removed: row.closedByRemoved)}'}$closed.$firing',
    );
  }
  if (row.status == 'resolved') {
    final at = row.resolvedAt;
    final event = at == null
        ? 'Resolved.'
        : 'Resolved at ${time(at)}, when its last alert cleared.';
    if (!row.canReopen || at == null) {
      return plain('$event It does not reopen.');
    }
    final cutoff = time(at.add(Duration(seconds: row.reopenSeconds)));
    final condition = switch (row.ruleState) {
      'edited' => ' and still grouped by the same values',
      'removed' =>
        ' that was already being processed when its rule was removed',
      _ => '',
    };
    return plain(
      '$event It reopens only for a matching alert observed before $cutoff$condition.',
    );
  }
  if (row.splitFrom case final predecessor?) {
    final who = row.splitBy;
    final at = related
        .where(
          (r) =>
              r.kind == 'split' && !r.outgoing && r.incidentId == predecessor,
        )
        .firstOrNull
        ?.occurredAt;
    return (
      before: 'Open. Split off from ',
      incidentId: predecessor,
      capitalized: false,
      after:
          '${who == null ? '' : ' by ${actorName(who, removed: row.splitByRemoved)}'}${at == null ? '' : ' ${actionTime(at)}'}. New alerts do not join it automatically.',
    );
  }
  if (row.admissionEnd == 'split') {
    return plain('Open. New alerts do not join it automatically.');
  }
  final history = !row.wasReopened
      ? ''
      : switch ((row.previousResolveAt, row.reopenedAt)) {
          (final resolved?, final reopened?) =>
            ' It had resolved at ${time(resolved)} and reopened for an alert observed at ${time(reopened)}.',
          (final resolved?, null) =>
            ' It had resolved at ${time(resolved)} and reopened.',
          (null, final reopened?) =>
            ' It reopened for an alert observed at ${time(reopened)}.',
          _ => ' It had resolved and reopened.',
        };
  if (row.admissionEnd == 'cap') {
    final successor = related
        .where((r) => r.kind == 'cap' && r.outgoing)
        .firstOrNull;
    final condition =
        'Open.$history It reached the age limit in its rule, so new alerts no longer join it automatically.';
    return successor == null
        ? plain(condition)
        : (
            before: '$condition ',
            incidentId: successor.incidentId,
            capitalized: true,
            after: ' opened for them at ${time(successor.openedAt)}.',
          );
  }
  final limit = row.capSeconds;
  final cutoff = limit == null
      ? null
      : time(row.openedAt.add(Duration(seconds: limit)));
  final scope = switch (row.namespace) {
    null => '',
    final String namespace when isSourceNamespace(namespace) =>
      ' from this source',
    _ => ' from sources in this namespace',
  };
  final condition = switch ((row.ruleState, cutoff)) {
    ('removed', _) =>
      'Its rule was removed. Only alerts already being processed at that moment can still join automatically.',
    ('edited', final at) =>
      'Its rule was edited, so a new alert joins automatically only if it is still grouped by the same values${at == null ? '' : ' and was observed before $at'}.',
    (_, final at?) =>
      'New matching alerts$scope observed before $at still join it.',
    _ => 'New matching alerts$scope still join it.',
  };
  return plain('Open.$history $condition');
}

/// The current severity and recorded peak in the expanded facts.
String severityExplanation(ConsoleIncidentView row) {
  final peak = row.peakSeverity;
  final current = row.currentSeverity;
  final text = switch (current) {
    null => 'No alert is firing.',
    'unknown' =>
      'Unknown. No firing alert has a known severity in this incident.',
    _ => '${current[0].toUpperCase()}${current.substring(1)} now.',
  };
  return '$text${peak == null
      ? ''
      : peak != current
      ? ' The peak was $peak.'
      : current == 'unknown'
      ? ''
      : ' It has not been higher.'}';
}

/// Singular and plural member totals, including a cleared membership.
String incidentAlerts(int total, int firing) => switch ((total, firing)) {
  (1, 1) => '1 alert, firing',
  (1, _) => '1 alert, not firing',
  (_, 0) => '${consoleCount(total)} alerts, none firing',
  _ when total == firing => '${consoleCount(total)} alerts, all firing',
  _ => '${consoleCount(total)} alerts, ${consoleCount(firing)} firing',
};

/// A plain line for one of the two uncrossed counts.
String hiddenGroups(int count, {required bool open, required bool hasRows}) {
  if (count == 0) {
    return open
        ? "No more groups are below their rule's threshold."
        : "No more groups resolved below their rule's threshold.";
  }
  final label =
      '${consoleCount(count)}${hasRows ? ' more' : ''} ${count == 1 ? 'group' : 'groups'}';
  final verb = count == 1 ? 'is' : 'are';
  return open
      ? "$label $verb below ${count == 1 ? 'its' : 'their'} rule's threshold and not listed."
      : "$label resolved below ${count == 1 ? 'its' : 'their'} rule's threshold and $verb not listed.";
}

/// Names the open and ended incidents that the limit leaves out of the list.
///
/// A count never ends a line without its word.
String missingIncidents(int open, int ended) => switch ((open, ended)) {
  (1, 0) => '1\u00a0open incident is missing.',
  (_, 0) => '${consoleCount(open)}\u00a0open ones are missing.',
  (0, 1) => '1\u00a0older resolved or closed incident is missing.',
  (0, _) =>
    '${consoleCount(ended)}\u00a0older resolved and closed incidents are missing.',
  (_, 1) =>
    '${consoleCount(open)}\u00a0open and 1\u00a0resolved or closed incident are missing.',
  _ =>
    '${consoleCount(open)}\u00a0open and ${consoleCount(ended)}\u00a0resolved and closed incidents are missing.',
};

/// The last line of a list that leaves out [open] and [ended] incidents.
String omittedIncidents(int open, int ended, {required bool filtered}) {
  final one = filtered ? ' that matches' : '';
  final several = filtered ? ' that match' : '';
  return switch ((open, ended)) {
    (1, 0) => '1 open incident$one is not shown.',
    (_, 0) => '${consoleCount(open)} open incidents$several are not shown.',
    (0, 1) => '1 older resolved or closed incident$one is not shown.',
    (0, _) =>
      '${consoleCount(ended)} older resolved and closed incidents$several are not shown.',
    (_, 1) =>
      '${consoleCount(open)} open and 1 resolved or closed incident$several are not shown.',
    _ =>
      '${consoleCount(open)} open and ${consoleCount(ended)} resolved and closed incidents$several are not shown.',
  };
}
