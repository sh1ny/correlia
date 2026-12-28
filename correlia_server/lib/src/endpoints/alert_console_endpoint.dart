import 'package:serverpod/serverpod.dart';

import '../feed/feed_reader.dart';
import '../feed/feed_runtime.dart';
import '../generated/protocol.dart';
import '../people/people.dart';
import '../people/sign_in_runtime.dart';
import '../pipeline/operator_runtime.dart';

/// The alert list, its activity and its wake-ups for signed-in people.
class AlertConsoleEndpoint extends Endpoint {
  @override
  bool get requireLogin => true;

  /// Returns the firing alerts the person may read, bounded, and a handover cursor.
  Future<AlertSnapshot> snapshot(Session session) async {
    await People.admit(session);
    return FeedReader(
      session,
    ).snapshot(OperatorRuntime.readerOf(session));
  }

  /// Reads a page of durable activity and its current alert views.
  Future<FeedPage> feed(Session session, String cursor, int limit) async {
    await People.admit(session);
    return FeedReader(
      session,
    ).feed(OperatorRuntime.readerOf(session), cursor, limit);
  }

  /// Emits wake-ups while this client is subscribed and its session lasts.
  ///
  /// Listening is not activity: an open stream never keeps an idle session
  /// alive. The checks behind it look for the exact session that opened it, so
  /// another session of the same person cannot stand in for that one.
  Stream<FeedWakeUp> wakeUps(Session session) async* {
    SignInRuntime.check(session);
    yield* FeedRuntime.watermark!.wakeUps(
      check: () => People.requireLive(session),
    );
  }
}
