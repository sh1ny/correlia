import 'package:correlia_client/correlia_client.dart';

/// The snapshot, durable feed and wake-up boundary of the console.
abstract interface class ConsoleApi {
  Future<AlertSnapshot> snapshot();
  Future<FeedPage> feed(String cursor, int limit);
  Stream<FeedWakeUp> wakeUps();
}

/// Adapts the generated HTTP and WebSocket client to the console controller.
final class ServerConsoleApi implements ConsoleApi {
  const ServerConsoleApi(this.client, {this.sessionHandle = _noSession});

  /// The client for the current API address.
  final Client Function() client;

  /// The handle of the browser's signed-in session, which every stream open
  /// names (D21); the console's session start supplies it.
  final String Function() sessionHandle;

  @override
  Future<AlertSnapshot> snapshot() => client().alertConsole.snapshot();
  @override
  Future<FeedPage> feed(String cursor, int limit) =>
      client().alertConsole.feed(cursor, limit);
  @override
  Stream<FeedWakeUp> wakeUps() =>
      client().alertConsole.wakeUps(sessionHandle());
}

/// No signed-in session yet: the server refuses the stream open.
String _noSession() => '';

/// The incident list, member pages and wake-up boundary.
abstract interface class IncidentConsoleApi {
  Future<ConsoleIncidentSnapshot> snapshot();
  Future<ConsoleIncidentFeed> feed(String cursor, int limit);
  Future<ConsoleIncidentMembers> members(
    String id, {
    String? cursor,
    String? afterPlacement,
    String? throughPlacement,
    List<String>? excludedIds,
  });
  Future<ConsoleIncidentMemberRefresh> refresh(
    String id,
    List<String> ids, {
    required bool includeRelated,
  });
  Stream<FeedWakeUp> wakeUps();
}

/// Adapts the generated client without sharing any mutable view state.
final class ServerIncidentConsoleApi implements IncidentConsoleApi {
  const ServerIncidentConsoleApi(
    this.client, {
    this.sessionHandle = _noSession,
  });

  /// The client for the current API address.
  final Client Function() client;

  /// The handle of the browser's signed-in session, as
  /// [ServerConsoleApi.sessionHandle].
  final String Function() sessionHandle;

  @override
  Future<ConsoleIncidentSnapshot> snapshot() =>
      client().incidentConsole.snapshot();

  @override
  Future<ConsoleIncidentFeed> feed(String cursor, int limit) =>
      client().incidentConsole.feed(cursor, limit);

  @override
  Future<ConsoleIncidentMembers> members(
    String id, {
    String? cursor,
    String? afterPlacement,
    String? throughPlacement,
    List<String>? excludedIds,
  }) => client().incidentConsole.members(
    id,
    cursor: cursor,
    afterPlacement: afterPlacement,
    throughPlacement: throughPlacement,
    excludedIds: excludedIds,
  );

  @override
  Future<ConsoleIncidentMemberRefresh> refresh(
    String id,
    List<String> ids, {
    required bool includeRelated,
  }) =>
      client().incidentConsole.refresh(id, ids, includeRelated: includeRelated);

  @override
  Stream<FeedWakeUp> wakeUps() =>
      client().alertConsole.wakeUps(sessionHandle());
}
