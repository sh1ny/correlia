import 'dart:async';

import 'package:correlia_client/correlia_client.dart';

import 'console_api.dart';
import 'console_session.dart';

/// Holds every list request of one session generation to the session.
///
/// A request goes out only while the session permits its generation, which
/// reads the pending sign-out key first (D21). A reply is dropped once the
/// generation is over. A signed-out answer resets the session; a stream
/// that ends because the server is starting makes its identity uncertain.
/// Both reach the list as [SessionStopped], which changes nothing there.
final class SessionGate {
  SessionGate(this.session, this.generation);

  final ConsoleSession session;

  /// The generation this gate's lists belong to.
  final int generation;

  /// Sends [request] if the session permits it.
  Future<T> call<T>(Future<T> Function() request) async {
    if (!session.permits(generation)) throw const SessionStopped();
    final T value;
    try {
      value = await request();
    } on Object catch (error) {
      if (!session.current(generation)) throw const SessionStopped();
      if (signedOutAnswerFrom(error)) {
        session.signedOutAnswer(generation);
        throw const SessionStopped();
      }
      rethrow;
    }
    if (!session.current(generation)) throw const SessionStopped();
    return value;
  }

  /// Opens [open]'s stream if the session permits it.
  Stream<T> stream<T>(Stream<T> Function() open) {
    if (!session.permits(generation)) {
      return Stream.error(const SessionStopped());
    }
    final Stream<T> source;
    try {
      source = open();
    } on Object catch (error, stack) {
      return Stream.error(error, stack);
    }
    return source.transform(
      StreamTransformer.fromHandlers(
        handleData: (data, sink) {
          if (session.current(generation)) sink.add(data);
        },
        handleError: (error, stack, sink) {
          if (!session.current(generation)) return;
          if (signedOutAnswerFrom(error)) {
            session.signedOutAnswer(generation);
            sink.addError(const SessionStopped());
          } else if (error case AccessUnavailable(
            reason: AccessUnavailableReason.starting,
          )) {
            session.startingAnswer(generation);
            sink.addError(const SessionStopped());
          } else {
            sink.addError(error, stack);
          }
        },
      ),
    );
  }
}

/// The alert list's calls, held to one session generation.
final class GatedConsoleApi implements ConsoleApi {
  GatedConsoleApi(this.inner, this.gate);
  final ConsoleApi inner;
  final SessionGate gate;

  @override
  Future<AlertSnapshot> snapshot() => gate(inner.snapshot);

  @override
  Future<FeedPage> feed(String cursor, int limit) =>
      gate(() => inner.feed(cursor, limit));

  @override
  Stream<FeedWakeUp> wakeUps() => gate.stream(inner.wakeUps);
}

/// The incident list's calls, held to one session generation.
final class GatedIncidentConsoleApi implements IncidentConsoleApi {
  GatedIncidentConsoleApi(this.inner, this.gate);
  final IncidentConsoleApi inner;
  final SessionGate gate;

  @override
  Future<ConsoleIncidentSnapshot> snapshot() => gate(inner.snapshot);

  @override
  Future<ConsoleIncidentFeed> feed(String cursor, int limit) =>
      gate(() => inner.feed(cursor, limit));

  @override
  Future<ConsoleIncidentMembers> members(
    String id, {
    String? cursor,
    String? afterPlacement,
    String? throughPlacement,
    List<String>? excludedIds,
  }) => gate(
    () => inner.members(
      id,
      cursor: cursor,
      afterPlacement: afterPlacement,
      throughPlacement: throughPlacement,
      excludedIds: excludedIds,
    ),
  );

  @override
  Future<ConsoleIncidentMemberRefresh> refresh(
    String id,
    List<String> ids, {
    required bool includeRelated,
  }) => gate(() => inner.refresh(id, ids, includeRelated: includeRelated));

  @override
  Stream<FeedWakeUp> wakeUps() => gate.stream(inner.wakeUps);
}
