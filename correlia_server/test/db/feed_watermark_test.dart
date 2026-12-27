@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:correlia_client/correlia_client.dart' as rpc;
import 'package:correlia_server/src/feed/feed_reader.dart';
import 'package:correlia_server/src/feed/feed_runtime.dart';
import 'package:correlia_server/src/feed/feed_watermark_subsystem.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/ingest_schema.dart';
import '../support/sign_in_fixture.dart';
import '../support/team_fixture.dart';
import '../support/test_people.dart';

void main() {
  withServerpod(
    'feed watermark',
    (builder, _) {
      test('ui_3b_blocker_without_activity', () async {
        final blocker = builder.build();
        final writer = builder.build();
        await initializeIngestSchema(writer);
        await writer.db.unsafeExecute('DELETE FROM activity');
        final reader = FeedReader(builder.build());
        final caller = teamReader(await addReader(reader.session));
        final cursor = (await reader.snapshot(caller)).cursor;
        final started = Completer<void>();
        final release = Completer<void>();
        final firstPoll = Completer<void>();
        final wake = Completer<void>();
        final poller = FeedWatermarkSubsystem(
          openSession: () async => builder.build(),
          pollInterval: const Duration(milliseconds: 20),
          log: (_) {},
          onPoll: () {
            if (!firstPoll.isCompleted) firstPoll.complete();
          },
        );
        await poller.start();
        final pending = blocker.db.transaction((tx) async {
          await blocker.db.unsafeQuery(
            'SELECT pg_current_xact_id()',
            transaction: tx,
          );
          started.complete();
          await release.future;
        });
        StreamSubscription<FeedWakeUp>? subscription;
        try {
          await started.future;
          await writer.db.unsafeExecute('''
INSERT INTO activity (occurred_at, entity_kind, entity_id, entity_version, change_kind, actor_kind)
VALUES (now(), 'alert', 1, 1, 'created', 'pipeline')
''');
          subscription = poller.wakeUps(check: () async {}).listen((_) {
            if (!wake.isCompleted) wake.complete();
          });
          await firstPoll.future;
          expect(wake.isCompleted, isFalse);
          release.complete();
          await pending;
          await wake.future;
          expect((await reader.feed(caller, cursor, 10)).entries, hasLength(1));
        } finally {
          if (!release.isCompleted) release.complete();
          await pending;
          await subscription?.cancel();
          await poller.stop();
        }
      });
      test('subscription_before_start_receives_readable_activity', () async {
        final writer = builder.build();
        await initializeIngestSchema(writer);
        await writer.db.unsafeExecute('DELETE FROM activity');
        final reader = FeedReader(builder.build());
        final caller = teamReader(await addReader(reader.session));
        final cursor = (await reader.snapshot(caller)).cursor;
        final wake = Completer<void>();
        final poller = FeedWatermarkSubsystem(
          openSession: () async => builder.build(),
          pollInterval: const Duration(milliseconds: 20),
          log: (_) {},
        );
        final subscription = poller.wakeUps(check: () async {}).listen((_) {
          if (!wake.isCompleted) wake.complete();
        });
        try {
          await writer.db.unsafeExecute('''
INSERT INTO activity (occurred_at, entity_kind, entity_id, entity_version, change_kind, actor_kind)
VALUES (now(), 'alert', 42, 1, 'created', 'pipeline')
''');
          await poller.start();
          await wake.future;
          final page = await reader.feed(caller, cursor, 10);
          expect(page.entries.single.entityId, 42);
        } finally {
          await subscription.cancel();
          await poller.stop();
        }
      });
      for (final (name, end) in <(String, Future<void> Function(rpc.Client))>[
        (
          'signing out',
          (caller) => caller.modules.serverpod_auth_core.status.signOutDevice(),
        ),
        (
          'removal',
          (caller) async {
            final email = (await caller.me.get()).email;
            final admin = rpc.Client(caller.host)
              ..authKeyProvider = SessionBearer(
                await signedInPerson(builder.build(), PersonRole.admin),
              );
            addTearDown(admin.close);
            await admin.people.remove(email);
          },
        ),
      ]) {
        test('$name ends a live list without a timed check', () async {
          final session = builder.build();
          await initializeIngestSchema(session);
          Future<void> record() => session.db.unsafeExecute('''
INSERT INTO activity (occurred_at, entity_kind, entity_id, entity_version, change_kind, actor_kind)
VALUES (now(), 'alert', 1, 1, 'created', 'pipeline')
''');
          final (:client, token: _, mail: _) = await signedInCaller(
            session,
            PersonRole.viewer,
          );
          final before = FeedRuntime.watermark;
          // A client cannot tell the timed check from the prompt end, so the
          // clock stands still and the timed check never comes due.
          final feed = FeedRuntime.watermark = FeedWatermarkSubsystem(
            openSession: () async => builder.build(),
            log: (_) {},
            elapsed: () => Duration.zero,
          );
          addTearDown(() async {
            FeedRuntime.watermark = before;
            await feed.stop();
          });
          await feed.start();
          await session.db.unsafeExecute('DELETE FROM activity');
          await record();
          final wakes = StreamIterator(client.alertConsole.wakeUps());
          expect(await wakes.moveNext(), isTrue);

          await end(client);
          // A list that is still open would report this.
          await record();
          await expectLater(
            wakes.moveNext(),
            throwsA(isA<rpc.ConnectionClosedException>()),
          );
        });
      }
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
