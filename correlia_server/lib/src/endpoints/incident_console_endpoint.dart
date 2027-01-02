import 'package:serverpod/serverpod.dart';

import '../console/incident_console_reader.dart';
import '../console/incident_member_reader.dart';
import '../console/incident_read_budget.dart';
import '../console/incident_search.dart';
import '../console/saved_views.dart';
import '../feed/feed_cursor.dart';
import '../generated/protocol.dart';
import '../people/people.dart';
import '../pipeline/operator_runtime.dart';

/// The incident list, its activity and its members for signed-in people.
class IncidentConsoleEndpoint extends Endpoint {
  static final _budget = IncidentReadBudget();

  @override
  bool get requireLogin => true;

  /// Returns the incidents the person may read, exact counts and a cursor.
  ///
  /// With a [query] the window holds only its matches, in its order. A wrong
  /// text or opening time is refused before the read takes a place.
  Future<ConsoleIncidentSnapshot> snapshot(
    Session session, {
    ConsoleIncidentQuery? query,
  }) async {
    await People.admit(session);
    IncidentSearch.of(query);
    final reader = OperatorRuntime.readerOf(session);
    return _budget.run(
      session,
      (sql) => IncidentConsoleReader(sql, reader).snapshot(query),
    );
  }

  /// Returns the next activity page with the current incident list and counts.
  ///
  /// A [query] changes the window only, never the activity or its updates.
  Future<ConsoleIncidentFeed> feed(
    Session session,
    String cursor,
    int limit, {
    ConsoleIncidentQuery? query,
  }) async {
    await People.admit(session);
    IncidentSearch.of(query);
    final FeedCursor position;
    try {
      if (cursor.length > 256) throw const FormatException();
      position = FeedCursor.parse(cursor);
    } on FormatException {
      throw InvalidCursorException(message: 'Invalid feed cursor');
    }
    final reader = OperatorRuntime.readerOf(session);
    return _budget.run(
      session,
      (sql) => IncidentConsoleReader(sql, reader).feed(position, limit, query),
    );
  }

  /// Returns the first 50 names of [kind] that start with [prefix].
  ///
  /// Only names that the person may read take part. A wrong prefix is refused
  /// before the read takes a place.
  Future<ConsoleNameResult> choices(
    Session session,
    ConsoleChoiceKind kind,
    String prefix,
  ) async {
    await People.admit(session);
    IncidentSearch.checkPrefix(prefix);
    final reader = OperatorRuntime.readerOf(session);
    return _budget.run(
      session,
      (sql) => IncidentConsoleReader(sql, reader).choices(kind, prefix),
    );
  }

  /// Returns a page through one incident's accepted membership interval.
  Future<ConsoleIncidentMembers> members(
    Session session,
    String incidentId, {
    String? cursor,
    String? afterPlacement,
    String? throughPlacement,
    List<String>? excludedIds,
    int? limit,
  }) async {
    await People.admit(session);
    final request = IncidentMemberRequest.parse(
      incidentId,
      cursor: cursor,
      afterPlacement: afterPlacement,
      throughPlacement: throughPlacement,
      excludedIds: excludedIds,
      limit: limit,
    );
    final reader = OperatorRuntime.readerOf(session);
    return _budget.run(
      session,
      (sql) => IncidentMemberReader(sql, reader).page(request),
    );
  }

  /// Refreshes already loaded alerts and, optionally, the incident's links.
  Future<ConsoleIncidentMemberRefresh> refresh(
    Session session,
    String incidentId,
    List<String> alertIds, {
    required bool includeRelated,
  }) async {
    await People.admit(session);
    final id = incidentMemberId(incidentId);
    final ids = incidentRefreshIds(alertIds);
    final reader = OperatorRuntime.readerOf(session);
    return _budget.run(
      session,
      (sql) => IncidentMemberReader(
        sql,
        reader,
      ).refresh(id, ids, includeRelated: includeRelated),
    );
  }

  /// Saves the incident list at the address [description] as [name] for the
  /// caller, who may have ten.
  ///
  /// The address is kept as it is. It is never opened or checked here, so a
  /// caller learns nothing about what it names.
  Future<void> saveView(
    Session session,
    String name,
    String description,
  ) async {
    await People.admit(session);
    await SavedViews.save(session, name, description);
  }

  /// Removes the caller's own saved view [id].
  ///
  /// An ID means something only together with the signed-in person. Anyone
  /// else's ID, a wrong one and one that is already gone get the same success.
  Future<void> removeView(Session session, String id) async {
    await People.admit(session);
    await SavedViews.remove(session, id);
  }
}
