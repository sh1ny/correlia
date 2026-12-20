import 'package:serverpod/serverpod.dart';

import '../access/access_grant.dart';
import '../console/incident_console_reader.dart';
import '../console/incident_member_reader.dart';
import '../console/incident_read_budget.dart';
import '../feed/feed_cursor.dart';
import '../generated/protocol.dart';

/// The read-only incident list and activity, for signed-in viewers.
class IncidentConsoleEndpoint extends Endpoint {
  static final _budget = IncidentReadBudget();

  /// Returns the current incident list, exact counts and durable cursor.
  Future<ConsoleIncidentSnapshot> snapshot(Session session) async {
    return _budget.run(
      session,
      (sql) => IncidentConsoleReader(sql, scopeOf(session)).snapshot(),
    );
  }

  /// Returns the next activity page with the current incident list and counts.
  Future<ConsoleIncidentFeed> feed(
    Session session,
    String cursor,
    int limit,
  ) async {
    final FeedCursor position;
    try {
      if (cursor.length > 256) throw const FormatException();
      position = FeedCursor.parse(cursor);
    } on FormatException {
      throw InvalidCursorException(message: 'Invalid feed cursor');
    }
    return _budget.run(
      session,
      (sql) => IncidentConsoleReader(
        sql,
        scopeOf(session),
      ).feed(position, limit.clamp(1, 1000)),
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
    final request = IncidentMemberRequest.parse(
      incidentId,
      cursor: cursor,
      afterPlacement: afterPlacement,
      throughPlacement: throughPlacement,
      excludedIds: excludedIds,
      limit: limit,
    );
    return _budget.run(
      session,
      (sql) => IncidentMemberReader(sql, scopeOf(session)).page(request),
    );
  }

  /// Refreshes already loaded alerts and, optionally, the incident's links.
  Future<ConsoleIncidentMemberRefresh> refresh(
    Session session,
    String incidentId,
    List<String> alertIds, {
    required bool includeRelated,
  }) async {
    final id = incidentMemberId(incidentId);
    final ids = incidentRefreshIds(alertIds);
    return _budget.run(
      session,
      (sql) => IncidentMemberReader(
        sql,
        scopeOf(session),
      ).refresh(id, ids, includeRelated: includeRelated),
    );
  }
}
