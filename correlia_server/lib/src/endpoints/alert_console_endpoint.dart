import 'package:serverpod/serverpod.dart';

import '../access/access_grant.dart';
import '../feed/feed_reader.dart';
import '../feed/feed_runtime.dart';
import '../generated/protocol.dart';

/// The alert snapshot, durable feed and wake-ups, for signed-in viewers.
class AlertConsoleEndpoint extends Endpoint {
  /// Returns a bounded firing-alert snapshot and its handover cursor.
  Future<AlertSnapshot> snapshot(Session session) async {
    return FeedReader(session, scopeOf(session)).snapshot();
  }

  /// Reads a page of durable activity and its current alert views.
  Future<FeedPage> feed(Session session, String cursor, int limit) async {
    return FeedReader(session, scopeOf(session)).feed(cursor, limit);
  }

  /// Emits wake-ups while this client is subscribed.
  ///
  /// [expectedSession] is the session handle the console expects; the
  /// guarded dispatch refuses the open when the cookie's session has
  /// another one.
  Stream<FeedWakeUp> wakeUps(Session session, String expectedSession) {
    return FeedRuntime.watermark!.wakeUps();
  }
}
