import 'package:correlia_client/correlia_client.dart';

/// The snapshot, durable feed and wake-up boundary of the console.
abstract interface class ConsoleApi {
  Future<AlertSnapshot> snapshot();
  Future<FeedPage> feed(String cursor, int limit);
  Stream<FeedWakeUp> wakeUps();
}

/// Adapts the generated HTTP and WebSocket client to the console controller.
final class ServerConsoleApi implements ConsoleApi {
  const ServerConsoleApi(this.client);
  final Client client;

  @override
  Future<AlertSnapshot> snapshot() => client.alertConsole.snapshot();
  @override
  Future<FeedPage> feed(String cursor, int limit) =>
      client.alertConsole.feed(cursor, limit);
  @override
  Stream<FeedWakeUp> wakeUps() => client.alertConsole.wakeUps();
}

/// The incident list, member pages and wake-up boundary.
abstract interface class IncidentConsoleApi {
  Future<ConsoleIncidentSnapshot> snapshot(ConsoleIncidentQuery query);
  Future<ConsoleIncidentFeed> feed(
    String cursor,
    int limit,
    ConsoleIncidentQuery query,
  );
  Future<ConsoleNameResult> choices(ConsoleChoiceKind kind, String prefix);
  Future<void> saveView(String name, String description);
  Future<void> removeView(String id);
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
  const ServerIncidentConsoleApi(this.client);

  final Client client;

  @override
  Future<ConsoleIncidentSnapshot> snapshot(ConsoleIncidentQuery query) =>
      client.incidentConsole.snapshot(query: query);

  @override
  Future<ConsoleIncidentFeed> feed(
    String cursor,
    int limit,
    ConsoleIncidentQuery query,
  ) => client.incidentConsole.feed(cursor, limit, query: query);

  @override
  Future<ConsoleNameResult> choices(ConsoleChoiceKind kind, String prefix) =>
      client.incidentConsole.choices(kind, prefix);

  @override
  Future<void> saveView(String name, String description) =>
      client.incidentConsole.saveView(name, description);

  @override
  Future<void> removeView(String id) => client.incidentConsole.removeView(id);

  @override
  Future<ConsoleIncidentMembers> members(
    String id, {
    String? cursor,
    String? afterPlacement,
    String? throughPlacement,
    List<String>? excludedIds,
  }) => client.incidentConsole.members(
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
  }) => client.incidentConsole.refresh(id, ids, includeRelated: includeRelated);

  @override
  Stream<FeedWakeUp> wakeUps() => client.alertConsole.wakeUps();
}
