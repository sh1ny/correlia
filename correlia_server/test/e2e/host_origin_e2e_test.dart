@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';

const _foreignOrigin = 'http://evil.example';

Future<int> _version(Connection pg, int incident) async =>
    (await pg.execute(
          Sql.named('SELECT version FROM incidents WHERE id=@id'),
          parameters: {'id': incident},
        )).single[0]!
        as int;

/// A GET of [path] on [child]'s web server, as a browser reload sends it:
/// no `Origin`, the session [cookie].
Future<(int, String)> _page(
  ChildServer child,
  String path, {
  String? cookie,
}) async {
  final http = HttpClient();
  try {
    final request = await http.get('127.0.0.1', child.webPort, path);
    if (cookie != null) request.headers.set('cookie', cookie);
    final response = await request.close();
    return (
      response.statusCode,
      await response.transform(const SystemEncoding().decoder).join(),
    );
  } finally {
    http.close(force: true);
  }
}

/// A CORS preflight for [endpoint]/[method] from [origin].
Future<HttpClientResponse> _preflight(
  ChildServer child,
  String endpoint,
  String method,
  String origin,
) async {
  final http = HttpClient();
  try {
    final request = await http.openUrl(
      'OPTIONS',
      Uri.parse('http://127.0.0.1:${child.apiPort}/$endpoint/$method'),
    );
    request.headers
      ..set('origin', origin)
      ..set('access-control-request-method', 'POST')
      ..set('access-control-request-headers', 'content-type,correlia-session');
    final response = await request.close();
    await response.drain<void>();
    return response;
  } finally {
    http.close(force: true);
  }
}

void main() {
  test(
    'MA10 a page on another origin or host',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      final used = await lastUse(pg, viewer.sessionId);
      final cookie = sessionCookie(viewer);
      final origin = consoleOrigin(api);

      final replies = {
        'foreign origin': await accessRpc(
          api,
          'alertConsole',
          'snapshot',
          const {},
          origin: _foreignOrigin,
          cookie: cookie,
          handle: viewer.handle,
        ),
        'no origin': await accessRpc(
          api,
          'alertConsole',
          'snapshot',
          const {},
          cookie: cookie,
          handle: viewer.handle,
        ),
        'two origins': await accessRpc(
          api,
          'alertConsole',
          'snapshot',
          const {},
          origins: [origin, origin],
          cookie: cookie,
          handle: viewer.handle,
        ),
        'code request from another origin': await accessRpc(
          api,
          'signIn',
          'requestCode',
          {'address': viewer.email},
          origin: _foreignOrigin,
        ),
        'foreign host': await accessRpc(
          api,
          'alertConsole',
          'snapshot',
          const {},
          origin: origin,
          cookie: cookie,
          handle: viewer.handle,
          hostHeader: 'evil.example:${api.apiPort}',
        ),
      };
      for (final MapEntry(key: label, value: reply) in replies.entries) {
        expect(reply.status, 403, reason: label);
        expect(reply.body, isEmpty, reason: label);
        expect(reply.stage, 'filter', reason: label);
        expect(reply.lookup, 'none', reason: label);
      }

      final open = await openAccessStream(
        api,
        'alertConsole',
        'wakeUps',
        {'expectedSession': viewer.handle},
        cookie: cookie,
        origin: _foreignOrigin,
      );
      expect(open.upgradeStatus, 403);

      // The web server checks the Host too; a page needs no Origin.
      final http = HttpClient();
      try {
        final request = await http.get('127.0.0.1', api.webPort, '/');
        request.headers.set('host', 'evil.example:${api.webPort}');
        final response = await request.close();
        expect(response.statusCode, 403);
        expect(response.headers.value(accessStageHeader), 'filter');
        expect(await response.expand((chunk) => chunk).toList(), isEmpty);
      } finally {
        http.close(force: true);
      }
      expect(open.response, isNull);

      expect(await lastUse(pg, viewer.sessionId), used);
      expect(await countRows(pg, 'sign_in_code'), 0);
      expect(api.output, isNot(contains('evil.example')));
    }),
  );

  test(
    'MA10b reloading a console page',
    () => withOperatorProcess((p) async {
      final console = Directory.systemTemp.createTempSync('correlia-console-');
      addTearDown(() => console.deleteSync(recursive: true));
      File('${console.path}/index.html').writeAsStringSync(
        '<!DOCTYPE html><title>console</title><p>console page</p>',
      );
      final api = await p.startAccess(
        overrides: {'CORRELIA_TEST_CONSOLE_DIR': console.path},
      );
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      final cookie = sessionCookie(viewer);

      for (final path in ['/incidents', '/sign-in']) {
        final (status, body) = await _page(api, path, cookie: cookie);
        expect(status, 200, reason: path);
        expect(body, contains('console page'), reason: path);
      }

      // The generated Dart client sends no Origin and, here, no cookie: its
      // call is judged by its credential, of which it has none.
      final client = Client('http://127.0.0.1:${api.apiPort}/');
      try {
        await expectLater(
          client.me.whoAmI(),
          throwsA(isA<ServerpodClientUnauthorized>()),
        );
      } finally {
        client.close();
      }
    }),
  );

  test(
    'MA10c a machine header with a cookie and no Origin',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      await fixOperatorClock(pg);
      final viewer = await seedPerson(pg, 'viewer');
      final incident = await operatorIncident(pg);

      final machine = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        actionArgs(incident, 1, 1),
        cookie: sessionCookie(viewer),
        bearer: alphaToken,
      );
      expect(machine.status, 200, reason: machine.body);
      expect(machine.lookup, 'none');
      expect(await _version(pg, incident), 2);

      final foreign = await accessRpc(
        api,
        'incidentOperator',
        'acknowledge',
        actionArgs(incident, 2, 2),
        cookie: sessionCookie(viewer),
        bearer: alphaToken,
        origin: _foreignOrigin,
      );
      expect(foreign.status, 403);
      expect(foreign.body, isEmpty);
      expect(foreign.stage, 'filter');
      expect(await _version(pg, incident), 2);

      // A stream takes its credential in-band, so a header on the upgrade
      // authenticates nothing and the cookie still needs an Origin.
      final stream = await openAccessStream(
        api,
        'alertConsole',
        'wakeUps',
        {'expectedSession': viewer.handle},
        cookie: sessionCookie(viewer),
        upgradeAuthorization: 'Bearer $alphaToken',
      );
      expect(stream.upgradeStatus, 403);
      expect(stream.response, isNull);
    }),
  );

  test(
    'MA10e a preflight',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      final viewer = await seedPerson(pg, 'viewer');
      final used = await lastUse(pg, viewer.sessionId);
      final origin = consoleOrigin(api);

      final console = await _preflight(api, 'signIn', 'enterCode', origin);
      expect(console.statusCode, 200);
      expect(console.headers.value('access-control-allow-origin'), origin);
      expect(
        console.headers.value('access-control-allow-credentials'),
        'true',
      );
      expect(
        console.headers.value('access-control-allow-methods'),
        contains('POST'),
      );
      final allowed = console.headers
          .value('access-control-allow-headers')!
          .toLowerCase()
          .split(',')
          .map((h) => h.trim());
      expect(allowed, containsAll(['content-type', 'correlia-session']));

      final foreign = await _preflight(
        api,
        'signIn',
        'enterCode',
        _foreignOrigin,
      );
      expect(foreign.statusCode, 200);
      expect(foreign.headers.value('access-control-allow-origin'), isNull);

      expect(await lastUse(pg, viewer.sessionId), used);
      expect(await countRows(pg, 'sign_in_code'), 0);
      expect(api.output, isNot(contains('access refused')));
      expect(api.output, isNot(contains('access:')));
    }),
  );
}
