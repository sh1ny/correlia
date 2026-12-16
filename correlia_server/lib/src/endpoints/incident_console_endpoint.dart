import 'package:serverpod/serverpod.dart';

import '../console/console_access_policy.dart';
import '../console/incident_console_reader.dart';
import '../console/incident_member_reader.dart';
import '../console/incident_read_budget.dart';
import '../feed/feed_cursor.dart';
import '../feed/feed_runtime.dart';
import '../generated/protocol.dart';

/// Local, read-only incident list and activity.
class IncidentConsoleEndpoint extends Endpoint {
  static final _budget = IncidentReadBudget();

  void _check(Session session) {
    ConsoleAccessPolicy.check(
      session.serverpod.runMode,
      FeedRuntime.role,
      session.request,
    );
  }

  /// Returns the current incident list, exact counts and durable cursor.
  Future<ConsoleIncidentSnapshot> snapshot(Session session) async {
    _check(session);
    return _budget.run(session, (sql) => IncidentConsoleReader(sql).snapshot());
  }

  /// Returns the next activity page with the current incident list and counts.
  Future<ConsoleIncidentFeed> feed(
    Session session,
    String cursor,
    int limit,
  ) async {
    _check(session);
    final FeedCursor position;
    try {
      if (cursor.length > 256) throw const FormatException();
      position = FeedCursor.parse(cursor);
    } on FormatException {
      throw InvalidCursorException(message: 'Invalid feed cursor');
    }
    return _budget.run(
      session,
      (sql) => IncidentConsoleReader(sql).feed(position, limit.clamp(1, 1000)),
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
    _check(session);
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
      (sql) => IncidentMemberReader(sql).page(request),
    );
  }

  /// Refreshes already loaded alerts and, optionally, the incident's links.
  Future<ConsoleIncidentMemberRefresh> refresh(
    Session session,
    String incidentId,
    List<String> alertIds, {
    required bool includeRelated,
  }) async {
    _check(session);
    final id = incidentMemberId(incidentId);
    final ids = incidentRefreshIds(alertIds);
    return _budget.run(
      session,
      (sql) => IncidentMemberReader(
        sql,
      ).refresh(id, ids, includeRelated: includeRelated),
    );
  }
}
