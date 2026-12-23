import 'package:correlia_client/correlia_client.dart';

/// Reads the alert feed after [cursor] until nothing committed is held back.
///
/// An open write transaction in any database on the PostgreSQL server hides
/// newer feed entries. One read after an event therefore proves nothing until
/// [FeedPage.heldBack] is false. Only the test's own timeout ends the wait.
Future<FeedPage> readableFeed(Client client, String cursor) async {
  while (true) {
    final page = await client.alertConsole.feed(cursor, 100);
    if (!page.heldBack) return page;
  }
}
