@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart'
    show AccessUnavailable, AccessUnavailableReason, Client;
import 'package:postgres/postgres.dart' show Connection;
import 'package:serverpod/serverpod.dart'
    show
        MethodStreamMessage,
        MethodStreamSerializableException,
        OpenMethodStreamResponseType;
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart' show stepKeyCheck;
import '../support/child_server.dart';
import '../support/output_process.dart';
import '../support/person_access.dart';
import '../support/shared_cluster.dart';

/// Seeds a viewer on [db] for the reads and streams of one test.
Future<SeededPerson> _viewer(SharedClusterDatabase db) async {
  final pg = await outputConnection(db);
  try {
    return await seedPerson(pg, 'viewer');
  } finally {
    await pg.close();
  }
}

/// Opens [person]'s wake-up stream with the session cookie on the upgrade
/// and the handle as its argument, as the console does.
Future<StreamOpen> _wakeUps(ChildServer child, SeededPerson person) async {
  final open = await openAccessStream(
    child,
    'alertConsole',
    'wakeUps',
    {'expectedSession': person.handle},
    origin: consoleOrigin(child),
    cookie: sessionCookie(person),
  );
  expect(open.response, OpenMethodStreamResponseType.success);
  return open;
}

/// The next wake-up of [open].
Future<void> _wake(StreamOpen open) async {
  expect(
    await open.messages.firstWhere((m) => m is MethodStreamMessage),
    isA<MethodStreamMessage>(),
  );
}

Future<void> _post(ChildServer child, String name) async {
  final http = HttpClient();
  try {
    final request = await http.postUrl(
      Uri.parse(
        'http://127.0.0.1:${child.webPort}/hooks/alertmanager/$outputSource',
      ),
    );
    request.headers.contentType = ContentType.json;
    request.headers.set('Authorization', 'Bearer $outputToken');
    request.write(
      jsonEncode({
        'version': '4',
        'status': 'firing',
        'alerts': [
          {
            'status': 'firing',
            'labels': {'alertname': name},
            'annotations': <String, String>{},
            'startsAt': DateTime.now().toUtc().toIso8601String(),
          },
        ],
      }),
    );
    final response = await request.close();
    await response.drain<void>();
    expect(response.statusCode, 202);
  } finally {
    http.close(force: true);
  }
}

/// Answers every delivery of the output receiver with 204.
void _accept(Stream<HttpRequest> receiver) => receiver.listen((request) async {
  await request.drain<void>();
  request.response.statusCode = 204;
  await request.response.close();
});

/// The number of committed activity entries.
Future<int> _activity(Connection pg) async =>
    (await pg.execute('SELECT count(*)::int FROM activity')).single[0]! as int;

/// Waits until more than [before] activity entries are committed.
Future<void> _activityAfter(Connection pg, int before) async {
  final since = Stopwatch()..start();
  while (await _activity(pg) <= before) {
    expect(since.elapsed, lessThan(const Duration(seconds: 30)));
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  test(
    'UI-3b blocker without activity',
    () => withOutputProcess((db, env, receiver, children) async {
      _accept(receiver);
      final child = await startOutputChild(db, env, children);
      final viewer = await _viewer(db);
      final client = personClient(child, viewer);
      final pg = await outputConnection(db);
      final blocker = await outputConnection(db);
      final stream = await _wakeUps(child, viewer);
      final woke = Completer<void>();
      final messages = stream.messages.listen((m) {
        if (m is MethodStreamMessage && !woke.isCompleted) woke.complete();
      });
      final holding = Completer<void>();
      final release = Completer<void>();
      Future<void>? held;
      try {
        final cursor = (await client.alertConsole.snapshot()).cursor;
        // A transaction with an id and no activity holds the watermark.
        held = blocker.runTx((tx) async {
          await tx.execute('SELECT pg_current_xact_id()');
          holding.complete();
          await release.future;
        });
        await holding.future;
        final before = await _activity(pg);
        await _post(child, 'behind');
        await _activityAfter(pg, before);
        final heldBack = await client.alertConsole.feed(cursor, 100);
        expect(heldBack.entries, isEmpty);
        expect(heldBack.heldBack, isTrue);
        expect(woke.isCompleted, isFalse);
        final ends = Stopwatch()..start();
        release.complete();
        await held;
        await woke.future.timeout(const Duration(seconds: 30));
        // One watermark poll is 500 ms; the bound leaves room for a busy
        // machine and is far below the 10-second stream check.
        expect(ends.elapsed, lessThan(const Duration(seconds: 5)));
        expect(await _activity(pg), before + 1);
        final page = await client.alertConsole.feed(cursor, 100);
        expect(page.alerts.map((alert) => alert.summary), ['behind']);
        expect(page.entries.single.entityId, page.alerts.single.id);
        expect(
          (await client.alertConsole.feed(page.nextCursor, 100)).entries,
          isEmpty,
        );
      } finally {
        if (!release.isCompleted) release.complete();
        await held;
        await messages.cancel();
        await stream.close();
        client.close();
        await blocker.close();
        await pg.close();
      }
    }),
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'CF30 a wake-up withheld by the access gate',
    () => withOutputProcess((db, env, receiver, children) async {
      _accept(receiver);
      final gate = '${env['TEST_GATE_PATH']!}-tick';
      // The test holds every periodic stream check after its key read, so
      // no batch renews the stream's verdict. The process clock is frozen
      // and moves one 10-second interval per step, so each step's key read
      // keeps the key valid while the verdict ages.
      final lock = File(gate).openSync(mode: FileMode.write);
      lock.lockSync(FileLock.blockingExclusive);
      addTearDown(() {
        lock.closeSync();
        if (File(gate).existsSync()) File(gate).deleteSync();
      });
      final child = await startOutputChild(
        db,
        env,
        children,
        hooks: {
          'CORRELIA_TEST_KEY_CHECK_STEPS': 'frozen',
          'CORRELIA_TEST_KEY_CHECK_TRACE': '1',
          'CORRELIA_TEST_STREAM_TICK_GATE': gate,
          'CORRELIA_TEST_STREAM_TRACE': '1',
        },
      );
      final viewer = await _viewer(db);
      final client = personClient(child, viewer);
      final pg = await outputConnection(db);
      final old = await _wakeUps(child, viewer);
      final seen = <String>[];
      final firstWake = Completer<void>();
      final ended = Completer<Object?>();
      final messages = old.messages.listen(
        (m) {
          seen.add(m.runtimeType.toString());
          if (m is MethodStreamMessage && !firstWake.isCompleted) {
            firstWake.complete();
          }
          if (m is! MethodStreamMessage && !ended.isCompleted) {
            ended.complete(switch (m) {
              MethodStreamSerializableException(:final exception) => exception,
              _ => m,
            });
          }
        },
        onDone: () {
          if (!ended.isCompleted) ended.complete(null);
        },
      );
      Client? again;
      StreamOpen? fresh;
      try {
        final start = (await client.alertConsole.snapshot()).cursor;
        // The control: a fresh verdict delivers a wake-up.
        await _post(child, 'allowed');
        await firstWake.future.timeout(const Duration(seconds: 30));
        final first = await client.alertConsole.feed(start, 100);
        expect(first.alerts.map((alert) => alert.summary), ['allowed']);
        final cursor = first.nextCursor;
        // Two steps: the last allowing check started 20 seconds ago by the
        // process clock, and each step's key read keeps the key valid.
        for (var step = 0; step < 2; step++) {
          stepKeyCheck(child);
          await child.waitForOutput(
            RegExp('key check read \\d+ started \\d+ match'),
            onlyNew: true,
            timeout: const Duration(seconds: 15),
          );
        }
        final before = await _activity(pg);
        await _post(child, 'withheld');
        await _activityAfter(pg, before);
        // The old stream ends when its verdict is 25 seconds old by the
        // real timer; it delivered nothing after the control.
        final end = await ended.future.timeout(const Duration(seconds: 60));
        expect(
          end,
          isA<AccessUnavailable>().having(
            (e) => e.reason,
            'reason',
            AccessUnavailableReason.busy,
          ),
          reason: child.output,
        );
        expect(
          seen.where((m) => m == '$MethodStreamMessage'),
          hasLength(1),
        );
        // The viewer signs in again and reads from the last cursor.
        final session = await seedSession(pg, viewer.personId);
        final signedIn = (
          personId: viewer.personId,
          sessionId: session.sessionId,
          email: viewer.email,
          role: viewer.role,
          secret: session.secret,
          handle: session.handle,
        );
        fresh = await _wakeUps(child, signedIn);
        final next = personClient(child, signedIn);
        again = next;
        final page = await next.alertConsole.feed(cursor, 100);
        expect(page.alerts.map((alert) => alert.summary), ['withheld']);
        expect(page.entries, hasLength(1));
        expect(
          (await next.alertConsole.feed(page.nextCursor, 100)).entries,
          isEmpty,
        );
      } finally {
        await messages.cancel();
        await old.close();
        await fresh?.close();
        again?.close();
        client.close();
        await pg.close();
        // Let the held tick go before the child stops.
        lock.unlockSync();
      }
    }),
    timeout: const Timeout(Duration(minutes: 4)),
  );

  test(
    'local_development_access',
    () => withOutputProcess((db, env, receiver, children) async {
      receiver.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = 204;
        await request.response.close();
      });
      final child = await startOutputChild(db, env, children);
      final viewer = await _viewer(db);
      final client = personClient(child, viewer);
      final stream = await _wakeUps(child, viewer);
      try {
        final snapshot = await client.alertConsole.snapshot();
        final wake = _wake(stream);
        await _post(child, 'live');
        await wake.timeout(const Duration(seconds: 30));
        final page = await client.alertConsole.feed(snapshot.cursor, 100);
        expect(page.alerts.single.summary, 'live');
        expect(page.alerts.single.status, 'firing');
        expect(page.entries.single.entityId, page.alerts.single.id);
        expect(page.entries.single.changeKind, 'created');
        // Without a session the same read is signed out, with no body.
        final anonymous = await accessRpc(
          child,
          'alertConsole',
          'snapshot',
          const {},
          origin: consoleOrigin(child),
        );
        expect(anonymous.status, 401);
        expect(anonymous.body, isEmpty);
      } finally {
        await stream.close();
        client.close();
      }
    }),
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'stream_dropped_and_resumed',
    () => withOutputProcess((db, env, receiver, children) async {
      final delivered = Completer<void>();
      var count = 0;
      receiver.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = 204;
        await request.response.close();
        if (++count == 3) delivered.complete();
      });
      final child = await startOutputChild(db, env, children);
      final viewer = await _viewer(db);
      final client = personClient(child, viewer);
      final initialCursor = (await client.alertConsole.snapshot()).cursor;
      final first = await _wakeUps(child, viewer);
      final firstWake = _wake(first);
      await _post(child, 'initial');
      await firstWake.timeout(const Duration(seconds: 30));
      final initialPage = await client.alertConsole.feed(initialCursor, 100);
      expect(initialPage.entries, hasLength(1));
      final cursor = initialPage.nextCursor;
      await first.close();
      await _post(child, 'one');
      await _post(child, 'two');
      await delivered.future.timeout(const Duration(seconds: 30));
      final resumed = await _wakeUps(child, viewer);
      try {
        final page = await client.alertConsole.feed(cursor, 100);
        expect(page.entries, hasLength(2));
        expect(
          page.alerts.map((alert) => alert.summary),
          unorderedEquals(['one', 'two']),
        );
        expect(
          (await client.alertConsole.feed(page.nextCursor, 100)).entries,
          isEmpty,
        );
      } finally {
        await resumed.close();
        client.close();
      }
    }),
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'server_restart',
    () => withOutputProcess((db, env, receiver, children) async {
      final accepted = Completer<void>();
      receiver.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = 204;
        await request.response.close();
        if (!accepted.isCompleted) accepted.complete();
      });
      final writer = await startOutputChild(db, env, children);
      Future<ChildServer> startApi({Future<int> Function()? selectPort}) async {
        final child = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: db,
          args: [
            '--mode',
            'test',
            '--apply-migrations',
            '--process-role',
            'api',
          ],
          // The writer serves the database's web port; this api process
          // runs beside it with its web server off.
          environment: {...env, 'CORRELIA_TEST_WEB_SERVER': 'off'},
          vmArgs: const ['-Dcorrelia.testHooks=true'],
          readyTimeout: const Duration(minutes: 2),
          portPicker: selectPort,
        );
        children.add(child);
        await child.waitForReadyEvent();
        return child;
      }

      final first = await startApi();
      final viewer = await _viewer(db);
      final client = personClient(first, viewer);
      final stream = await _wakeUps(first, viewer);
      // The stream's socket closing ends its messages.
      final lost = stream.messages.drain<void>();
      try {
        final cursor = (await client.alertConsole.snapshot()).cursor;
        await first.stop();
        await lost;
        await _post(writer, 'while-api-down');
        await accepted.future;
        // The same API port, and the database's console origin.
        final ports = [first.apiPort, Uri.parse(first.allowedOrigin).port];
        var selected = 0;
        await startApi(
          selectPort: () async {
            if (selected < ports.length) return ports[selected++];
            final free = await ServerSocket.bind(
              InternetAddress.loopbackIPv4,
              0,
            );
            final port = free.port;
            await free.close();
            return port;
          },
        );
        final recovered = await client.alertConsole.feed(cursor, 100);
        expect(recovered.alerts.map((row) => row.summary), ['while-api-down']);
        expect(recovered.entries.single.entityId, recovered.alerts.single.id);
      } finally {
        await stream.close();
        client.close();
      }
    }),
    timeout: const Timeout(Duration(minutes: 8)),
  );

  test(
    'worker_role_refuses',
    () => withOutputProcess((db, env, receiver, children) async {
      final child = await ChildServer.startOnSharedCluster(
        serverDir: Directory.current,
        database: db,
        args: [
          '--mode',
          'test',
          '--apply-migrations',
          '--process-role',
          'worker',
        ],
        environment: {
          'CORRELIA_INGEST_CONFIG': env['CORRELIA_INGEST_CONFIG']!,
          'CORRELIA_INGEST_SECRETS': env['CORRELIA_INGEST_SECRETS']!,
        },
      );
      children.add(child);
      await child.waitUntilReady();
      final viewer = await _viewer(db);
      // A worker serves no console: a signed-in read gets 404 and a stream
      // open `endpointNotFound` (D31).
      final read = await accessRpc(
        child,
        'alertConsole',
        'snapshot',
        const {},
        origin: consoleOrigin(child),
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      expect(read.status, 404, reason: child.output);
      final open = await openAccessStream(
        child,
        'alertConsole',
        'wakeUps',
        {'expectedSession': viewer.handle},
        origin: consoleOrigin(child),
        cookie: sessionCookie(viewer),
      );
      try {
        expect(open.response, OpenMethodStreamResponseType.endpointNotFound);
      } finally {
        await open.close();
      }
    }),
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
