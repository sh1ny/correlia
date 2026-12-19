@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';
import '../support/queue_operator.dart';

const _foreignOrigin = 'http://evil.example';

Future<StreamOpen> _wakeUps(
  ChildServer child,
  SeededPerson person, {
  String? origin,
}) => openAccessStream(
  child,
  'alertConsole',
  'wakeUps',
  {'expectedSession': person.handle},
  cookie: sessionCookie(person),
  origin: origin ?? consoleOrigin(child),
);

/// Calls an Insights method with the service secret [secret].
Future<int> _insights(
  ChildServer child, {
  required String secret,
  String? cookie,
}) async {
  final http = HttpClient();
  try {
    final request = await http.postUrl(
      Uri.parse(
        'http://127.0.0.1:${child.insightsPort}/insights/getRuntimeSettings',
      ),
    );
    request.headers
      ..contentType = ContentType.json
      ..host = 'evil.example'
      ..set('authorization', 'Bearer insights:$secret');
    if (cookie != null) request.headers.set('cookie', cookie);
    request.write('{}');
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  } finally {
    http.close(force: true);
  }
}

void main() {
  test(
    'MA4b calls before startup finishes',
    () => withOperatorProcess((p) async {
      // The worker turns the posted alert into the activity that wakes the
      // feed; api processes do not process alerts.
      await p.startAccess(role: 'worker');
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final viewer = await seedPerson(pg, 'viewer');
      final incident = await operatorIncident(pg);
      final used = await lastUse(pg, viewer.sessionId);
      final path = '${p.environment['TEST_GATE_PATH']}-unready';
      final gate = File(path).openSync(mode: FileMode.write);
      await gate.lock();
      ChildServer unready;
      try {
        unready = await p.startAccess(
          wait: false,
          overrides: {'CORRELIA_TEST_SUBSYSTEM_START_GATE': path},
        );
        await unready.waitForOutput(
          RegExp('test subsystem start gate: waiting'),
          timeout: null,
        );
        final origin = consoleOrigin(unready);
        final list = await accessRpc(
          unready,
          'incidentConsole',
          'snapshot',
          const {},
          origin: origin,
          cookie: sessionCookie(viewer),
          handle: viewer.handle,
        );
        expect(list.status, 503);
        expect(list.body, isEmpty);
        final code = await accessRpc(
          unready,
          'signIn',
          'requestCode',
          {'address': viewer.email},
          origin: origin,
        );
        expect(code.status, 503);
        expect(code.body, isEmpty);
        final open = await _wakeUps(unready, viewer);
        try {
          expect(open.response, OpenMethodStreamResponseType.success);
          expect(
            await streamEnd(open),
            isA<AccessUnavailable>().having(
              (e) => e.reason,
              'reason',
              AccessUnavailableReason.starting,
            ),
          );
        } finally {
          await open.close();
        }
        final machine = await accessRpc(
          unready,
          'incidentOperator',
          'acknowledge',
          actionArgs(incident, 1, 1),
          origin: origin,
          bearer: alphaToken,
        );
        expect(accessErrorCode(machine), 'operator_access_denied');
        expect(await lastUse(pg, viewer.sessionId), used);
        expect(await countRows(pg, 'sign_in_code'), 0);
      } finally {
        await gate.unlock();
        await gate.close();
      }

      await unready.waitForReadyEvent();
      final again = await accessRpc(
        unready,
        'incidentConsole',
        'snapshot',
        const {},
        origin: consoleOrigin(unready),
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      expect(again.status, 200);
      final open = await _wakeUps(unready, viewer);
      try {
        expect(open.response, OpenMethodStreamResponseType.success);
        final wake = nextStreamMessage(open);
        await postAlert(unready, 'ma4b');
        expect(
          await wake,
          isA<MethodStreamMessage>().having(
            (m) => m.object,
            'object',
            isA<FeedWakeUp>(),
          ),
        );
      } finally {
        await open.close();
      }
    }),
  );

  test(
    'MA4c a person on a worker',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final worker = await p.startAccess(role: 'worker');
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      final used = await lastUse(pg, viewer.sessionId);

      final read = await accessRpc(
        worker,
        'alertConsole',
        'snapshot',
        const {},
        origin: _foreignOrigin,
        cookie: sessionCookie(viewer),
        handle: viewer.handle,
      );
      expect(read.status, 404);
      expect(read.body, isEmpty);
      final code = await accessRpc(
        worker,
        'signIn',
        'requestCode',
        {'address': viewer.email},
        origin: _foreignOrigin,
      );
      expect(code.status, 404);
      expect(code.body, isEmpty);
      final open = await _wakeUps(worker, viewer, origin: _foreignOrigin);
      expect(open.response, OpenMethodStreamResponseType.endpointNotFound);
      await open.close();
      expect(await lastUse(pg, viewer.sessionId), used);
      expect(await countRows(pg, 'sign_in_code'), 0);

      for (final (origin, status) in [
        (_foreignOrigin, 403),
        (consoleOrigin(api), 200),
      ]) {
        final reply = await accessRpc(
          api,
          'alertConsole',
          'snapshot',
          const {},
          origin: origin,
          cookie: sessionCookie(viewer),
          handle: viewer.handle,
        );
        expect(reply.status, status, reason: origin);
      }
    }),
  );

  test(
    "MA4e the worker's own filter",
    () => withOperatorProcess((p) async {
      await p.startAccess();
      final worker = await p.startAccess(role: 'worker');
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      final used = await lastUse(pg, viewer.sessionId);

      final twoOrigins = await accessRpc(
        worker,
        'alertConsole',
        'snapshot',
        const {},
        origins: const ['http://localhost', 'http://127.0.0.1'],
      );
      final foreignHost = await accessRpc(
        worker,
        'alertConsole',
        'snapshot',
        const {},
        hostHeader: 'evil.example',
      );
      for (final reply in [twoOrigins, foreignHost]) {
        expect(reply.status, 403);
        expect(reply.body, isEmpty);
      }
      final machine = await accessRpc(
        worker,
        'deadLetter',
        'list',
        const {
          'filter': {'kind': 'raw'},
          'limit': 1,
        },
        origin: _foreignOrigin,
        bearer: operatorToken,
      );
      expect(accessErrorCode(machine), 'operator_access_denied');

      final cookie = sessionCookie(viewer);
      final valid = await _insights(worker, secret: testServiceSecret);
      final wrong = await _insights(worker, secret: 'wrong-secret');
      expect(valid, 200);
      expect(wrong, isNot(200));
      expect(
        await _insights(worker, secret: testServiceSecret, cookie: cookie),
        valid,
      );
      expect(
        await _insights(worker, secret: 'wrong-secret', cookie: cookie),
        wrong,
      );
      expect(await lastUse(pg, viewer.sessionId), used);
      final bound = await listeningAddresses(worker.insightsPort);
      expect(bound, isNotEmpty);
      expect(bound.difference(loopbackHex), isEmpty);
    }),
  );
}
