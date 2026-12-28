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

/// SQL that adds the feed entry of a new alert [id] that everyone may read.
///
/// The feed skips an entry without its alert, so this adds that too.
String alertEntry(int id) =>
    '''
WITH alert AS (
  INSERT INTO alerts(id,tenant,fingerprint,status,severity,summary,"sourceInstance",
    "fenceEffectiveSeconds","fenceEffectiveNanos","fenceObservedSeconds",
    "fenceObservedNanos","fenceEventId","lastObservedAt",version,"createdAt","updatedAt")
  VALUES ($id,'default','entry-$id','firing','warning','entry','test',0,0,0,0,
    '00000000-0000-4000-8000-000000000001',now(),1,now(),now())
  ON CONFLICT DO NOTHING
)
INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
VALUES (now(),'alert',$id,1,'created','pipeline')''';
