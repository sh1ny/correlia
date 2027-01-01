import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:correlia_flutter/src/console_api.dart';
import 'package:correlia_flutter/src/incident_time.dart';

import 'console_fakes.dart';

/// A clock that starts [first] minutes ahead of UTC and changes at each of
/// [changes] to that many minutes.
LocalClock clockOf(int first, [Map<String, int> changes = const {}]) => (utc) {
  var minutes = first;
  for (final MapEntry(key: at, value: next) in changes.entries) {
    if (!utc.isBefore(DateTime.parse(at))) minutes = next;
  }
  final offset = Duration(minutes: minutes);
  return (wall: utc.add(offset), offset: offset);
};

final berlin = clockOf(60, {
  '2026-03-29T01:00:00Z': 120,
  '2026-10-25T01:00:00Z': 60,
});

ConsoleIncidentView incident(
  String id, {
  String status = 'open',
  int version = 1,
  int firing = 2,
  int members = 2,
  String rule = 'service-down',
}) => ConsoleIncidentView(
  id: id,
  version: '$version',
  status: status,
  ruleId: rule,
  ruleState: 'unchanged',
  parts: [
    ConsoleIncidentPart(
      selector: 'labels.host',
      value: 'host-$id',
      shortened: false,
      hashed: false,
    ),
  ],
  currentSeverity: firing == 0 ? null : 'warning',
  peakSeverity: 'warning',
  firing: firing,
  members: members,
  openedAt: testNow,
  lastChange: testNow,
  wasReopened: false,
  reopenSeconds: 300,
  canReopen: false,
);

ConsoleIncidentSnapshot window(
  List<ConsoleIncidentView> rows, {
  int? open,
  int? ended,
  int? matchedOpen,
  int? matchedEnded,
  Map<String, bool>? reasons,
  Map<String, int>? groupCounts,
  List<ConsoleNameChoice>? names,
  List<ConsoleSavedView>? views,
  int hiddenOpen = 0,
  int hiddenResolved = 0,
  bool hasRules = true,
  String cursor = 'v1.1.0',
  String stamp = 'a',
}) => ConsoleIncidentSnapshot(
  accessStamp: stamp,
  rows: rows,
  openTotal: open ?? rows.where((r) => r.status == 'open').length,
  endedTotal: ended ?? rows.where((r) => r.status != 'open').length,
  matchedOpen: matchedOpen,
  matchedEnded: matchedEnded,
  summaryMatches: reasons,
  groupCounts: groupCounts,
  selectedNames: names,
  savedViews: views,
  hiddenOpen: hiddenOpen,
  hiddenResolved: hiddenResolved,
  hasRules: hasRules,
  cursor: cursor,
);

ConsoleIncidentFeed changes(
  ConsoleIncidentSnapshot snapshot, {
  bool more = false,
  bool held = false,
  List<ConsoleIncidentChange> entries = const [],
  List<ConsoleIncidentView> updates = const [],
}) => ConsoleIncidentFeed(
  window: snapshot,
  entries: entries,
  updates: updates,
  more: more,
  heldBack: held,
);

ConsoleIncidentMember member(
  String id, {
  bool active = true,
  String? summary = 'Alert on node',
  String severity = 'warning',
  String? departure,
  String? destination,
}) => ConsoleIncidentMember(
  alertId: id,
  active: active,
  severity: severity,
  summary: summary,
  source: summary == null ? null : testSource,
  firstJoined: testNow,
  lastJoined: testNow,
  rejoined: false,
  departure: departure,
  departureIncidentId: destination,
  alsoIn: [],
);

ConsoleIncidentMembers members(
  List<ConsoleIncidentMember> rows, {
  int? total,
  int? accepted,
  String through = '2',
  String? next,
  List<ConsoleIncidentRelation>? related,
  bool elsewhere = false,
}) => ConsoleIncidentMembers(
  rows: rows,
  throughPlacement: through,
  nextCursor: next,
  total: total ?? rows.length,
  cohortTotal: accepted ?? rows.length,
  firing: rows.where((r) => r.active).length,
  related: related,
  linkedElsewhere: elsewhere,
);

/// An answer with [names] by ID, each with its label.
ConsoleNameResult nameResult(
  ConsoleChoiceKind kind,
  Map<String, String> names, {
  bool more = false,
  String stamp = 'a',
}) => ConsoleNameResult(
  items: [
    for (final MapEntry(key: id, value: label) in names.entries)
      ConsoleNameChoice(kind: kind, id: id, label: label),
  ],
  more: more,
  accessStamp: stamp,
);

/// The saved view [name] of the list at [address].
ConsoleSavedView view(String name, String address) =>
    ConsoleSavedView(id: 'id-$name', name: name, description: address);

final class FakeIncidentApi implements IncidentConsoleApi {
  ConsoleIncidentSnapshot initial = window([]);
  final feeds = <String>[];

  /// The query of every list call, in order.
  final queries = <ConsoleIncidentQuery>[];
  final pages = <Future<ConsoleIncidentFeed> Function()>[];

  /// The kind and the text of every menu request, in order.
  final lookups = <(ConsoleChoiceKind, String)>[];

  /// Answers a menu request. Without it every menu is empty.
  Future<ConsoleNameResult> Function(ConsoleChoiceKind kind, String prefix)?
  names;

  /// The arguments of every change of the saved views, in order.
  final viewChanges = <List<String>>[];

  /// Answers a change of the saved views. Without it each one succeeds.
  Future<void> Function()? onViewChange;
  final requests =
      <
        ({
          String incident,
          String? cursor,
          String? after,
          String? through,
          List<String>? excluded,
        })
      >[];
  final details = <Future<ConsoleIncidentMembers> Function()>[];
  final refreshes = <({String incident, List<String> ids, bool related})>[];
  final pendingRefreshes = <Future<ConsoleIncidentMemberRefresh> Function()>[];
  final streams = <StreamController<FeedWakeUp>>[];
  Future<ConsoleIncidentSnapshot> Function()? nextSnapshot;
  ConsoleIncidentMemberRefresh refreshResult = ConsoleIncidentMemberRefresh(
    rows: [],
  );
  int snapshots = 0;

  @override
  Future<ConsoleIncidentSnapshot> snapshot(ConsoleIncidentQuery query) async {
    queries.add(query);
    snapshots++;
    return nextSnapshot?.call() ?? initial;
  }

  @override
  Future<ConsoleIncidentFeed> feed(
    String cursor,
    int limit,
    ConsoleIncidentQuery query,
  ) async {
    queries.add(query);
    feeds.add(cursor);
    return pages.isEmpty ? changes(initial) : pages.removeAt(0)();
  }

  @override
  Future<ConsoleNameResult> choices(
    ConsoleChoiceKind kind,
    String prefix,
  ) async {
    lookups.add((kind, prefix));
    return names?.call(kind, prefix) ??
        ConsoleNameResult(items: [], more: false, accessStamp: 'a');
  }

  Future<void> _change(List<String> arguments) async {
    viewChanges.add(arguments);
    await onViewChange?.call();
  }

  @override
  Future<void> saveView(String name, String description) =>
      _change([name, description]);

  @override
  Future<void> removeView(String id) => _change([id]);

  @override
  Future<ConsoleIncidentMembers> members(
    String id, {
    String? cursor,
    String? afterPlacement,
    String? throughPlacement,
    List<String>? excludedIds,
  }) async {
    requests.add((
      incident: id,
      cursor: cursor,
      after: afterPlacement,
      through: throughPlacement,
      excluded: excludedIds,
    ));
    return details.isEmpty
        ? ConsoleIncidentMembers(
            rows: [],
            throughPlacement: '2',
            total: 0,
            firing: 0,
            cohortTotal: 0,
          )
        : details.removeAt(0)();
  }

  @override
  Future<ConsoleIncidentMemberRefresh> refresh(
    String id,
    List<String> ids, {
    required bool includeRelated,
  }) async {
    refreshes.add((incident: id, ids: ids, related: includeRelated));
    return pendingRefreshes.isEmpty
        ? refreshResult
        : pendingRefreshes.removeAt(0)();
  }

  @override
  Stream<FeedWakeUp> wakeUps() {
    final stream = StreamController<FeedWakeUp>();
    streams.add(stream);
    return stream.stream;
  }

  Future<void> close() async {
    for (final stream in streams) {
      await stream.close();
    }
  }
}
