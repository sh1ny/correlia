@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:test/test.dart';

import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/output_process.dart';
import '../support/readable_feed.dart';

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

/// Starts one server in every role that sends its codes to [p]'s mailbox.
Future<ChildServer> _all(
  OperatorProcess p, {
  Duration readyTimeout = const Duration(seconds: 60),
}) => startOutputChild(
  p.database,
  {...p.environment, ...p.smtp},
  p.children,
  readyTimeout: readyTimeout,
);

void main() {
  test(
    'local_development_access',
    () => withOperatorProcess((p) async {
      p.receiver.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = 204;
        await request.response.close();
      });
      final child = await _all(p);
      final client = await p.reader(child);
      final snapshot = await client.alertConsole.snapshot();
      final wake = client.alertConsole.wakeUps().first;
      await _post(child, 'live');
      await wake;
      final page = await readableFeed(client, snapshot.cursor);
      expect(page.alerts.single.summary, 'live');
      expect(page.alerts.single.status, 'firing');
      expect(page.entries.single.entityId, page.alerts.single.id);
      expect(page.entries.single.changeKind, 'created');
    }),
    timeout: const Timeout(Duration(minutes: 8)),
  );

  test(
    'stream_dropped_and_resumed',
    () => withOperatorProcess((p) async {
      final delivered = Completer<void>();
      var count = 0;
      p.receiver.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = 204;
        await request.response.close();
        if (++count == 3) delivered.complete();
      });
      final child = await _all(p, readyTimeout: const Duration(minutes: 5));
      final client = await p.reader(child);
      final initialCursor = (await client.alertConsole.snapshot()).cursor;
      final firstWake = Completer<void>();
      final subscription = client.alertConsole.wakeUps().listen((_) {
        if (!firstWake.isCompleted) firstWake.complete();
      });
      await _post(child, 'initial');
      await firstWake.future;
      final initialPage = await readableFeed(client, initialCursor);
      expect(initialPage.entries, hasLength(1));
      final cursor = initialPage.nextCursor;
      await subscription.cancel();
      await _post(child, 'one');
      await _post(child, 'two');
      await delivered.future;
      final resumed = client.alertConsole.wakeUps().listen((_) {});
      try {
        final page = await readableFeed(client, cursor);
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
        await resumed.cancel();
      }
    }, stopDeadline: const Duration(minutes: 2)),
    timeout: const Timeout(Duration(minutes: 8)),
  );

  test(
    'server_restart',
    () => withOperatorProcess((p) async {
      final accepted = Completer<void>();
      p.receiver.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = 204;
        await request.response.close();
        if (!accepted.isCompleted) accepted.complete();
      });
      final writer = await _all(p);
      Future<ChildServer> startApi({Future<int> Function()? selectPort}) async {
        final child = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: p.database,
          args: [
            '--mode',
            'test',
            '--apply-migrations',
            '--process-role',
            'api',
          ],
          environment: {...p.environment, ...p.smtp},
          readyTimeout: const Duration(minutes: 2),
          portPicker: selectPort,
        );
        p.children.add(child);
        await child.waitForReadyEvent();
        return child;
      }

      final first = await startApi();
      final client = await p.reader(first);
      final lost = Completer<void>();
      void disconnected() {
        if (!lost.isCompleted) lost.complete();
      }

      final subscription = client.alertConsole.wakeUps().listen(
        (_) {},
        onDone: disconnected,
        onError: (Object _) => disconnected(),
      );
      try {
        final cursor = (await client.alertConsole.snapshot()).cursor;
        await first.stop();
        await lost.future;
        await _post(writer, 'while-api-down');
        await accepted.future;
        final ports = [first.apiPort, first.webPort];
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
        final recovered = await readableFeed(client, cursor);
        expect(recovered.alerts.map((row) => row.summary), ['while-api-down']);
        expect(recovered.entries.single.entityId, recovered.alerts.single.id);
      } finally {
        await subscription.cancel();
      }
    }),
    timeout: const Timeout(Duration(minutes: 8)),
  );

  test(
    'worker_role_refuses',
    () => withOperatorProcess((p) async {
      final api = await p.start();
      final reader = await p.join(api, 'reader', PersonRole.viewer);
      await p.client(api, reader.token).alertConsole.snapshot();
      final worker = p.client(await p.start(role: 'worker'), reader.token);
      await expectLater(
        worker.alertConsole.snapshot(),
        throwsA(isA<ConsoleAccessDeniedException>()),
      );
      await expectLater(
        worker.alertConsole.wakeUps(),
        emitsError(isA<ConsoleAccessDeniedException>()),
      );
    }),
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
