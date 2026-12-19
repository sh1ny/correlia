@Tags(['e2e'])
@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../support/access_calls.dart';
import '../support/access_process.dart';
import '../support/child_server.dart';
import '../support/incident_operator_process.dart';
import '../support/person_access.dart';
import '../support/sign_in_seed.dart';

const _address = 'ana@example.test';
const _code = '482913';

/// A token of the first-admin shape that no setup wrote.
const _token = 'fa1.TOKENMARKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';

/// The stored wrong tries of [personId]'s code.
Future<int> _tries(Connection pg, int personId) async =>
    (await pg.execute(
          Sql.named(
            'SELECT "wrongTries" FROM sign_in_code WHERE "personId" = @id',
          ),
          parameters: {'id': personId},
        )).single[0]!
        as int;

/// The browser's CORS preflight for `signIn/enterCode` from [origin].
Future<HttpClientResponse> _preflight(ChildServer child, String origin) async {
  final http = HttpClient();
  try {
    final request = await http.openUrl(
      'OPTIONS',
      Uri.parse('http://127.0.0.1:${child.apiPort}/signIn/enterCode'),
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
    'SI8d secrets only in a POST body',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      final ana = await seedInvitedWithCode(pg, _address, _code);
      final origin = consoleOrigin(api);

      final replies = {
        'GET with query': await accessRpc(
          api,
          'signIn',
          'enterCode',
          const {},
          origin: origin,
          httpMethod: 'GET',
          query: const {'address': _address, 'code': _code},
        ),
        'PUT with body': await accessRpc(
          api,
          'signIn',
          'enterCode',
          const {
            'address': _address,
            'code': _code,
          },
          origin: origin,
          httpMethod: 'PUT',
        ),
        'POST with query': await accessRpc(
          api,
          'signIn',
          'enterCode',
          const {},
          origin: origin,
          query: const {'address': _address, 'code': _code},
        ),
        'POST with query and body': await accessRpc(
          api,
          'signIn',
          'enterCode',
          const {'address': _address, 'code': _code},
          origin: origin,
          query: const {'code': _code},
        ),
        'request with query': await accessRpc(
          api,
          'signIn',
          'requestCode',
          const {'address': _address},
          origin: origin,
          query: const {'address': _address},
        ),
        'token with query': await accessRpc(
          api,
          'firstAdmin',
          'enterCode',
          const {'token': _token, 'address': _address, 'code': _code},
          origin: origin,
          query: const {'token': _token},
        ),
        'token with PATCH': await accessRpc(
          api,
          'firstAdmin',
          'enterCode',
          const {
            'token': _token,
            'address': _address,
            'code': _code,
          },
          origin: origin,
          httpMethod: 'PATCH',
        ),
      };
      expect(
        {for (final e in replies.entries) e.key: e.value.status},
        {
          'GET with query': 405,
          'PUT with body': 405,
          'POST with query': 400,
          'POST with query and body': 400,
          'request with query': 400,
          'token with query': 400,
          'token with PATCH': 405,
        },
      );
      for (final MapEntry(key: label, value: reply) in replies.entries) {
        expect(reply.body, isEmpty, reason: label);
        expect(reply.stage, 'filter', reason: label);
        expect(reply.lookup, 'none', reason: label);
        expect(reply.setCookie, isNull, reason: label);
      }

      expect(await _tries(pg, ana), 0);
      expect(await countRows(pg, 'access_budget'), 0);
      expect(await countRows(pg, 'person_session'), 0);
      await api.waitForOutput(RegExp('access refused: filter reason=query'));
      expect(api.output, isNot(contains(_code)));
      expect(api.output, isNot(contains('TOKENMARK')));
      expect(api.output, isNot(contains(_address)));
    }),
  );

  test(
    'SI8h a POST from the console',
    () => withOperatorProcess((p) async {
      final api = await p.startAccess();
      final pg = await p.connect();
      final ana = await seedInvitedWithCode(pg, _address, _code);
      final origin = consoleOrigin(api);

      final preflight = await _preflight(api, origin);
      expect(preflight.statusCode, 200);
      expect(preflight.headers.value('access-control-allow-origin'), origin);
      expect(
        preflight.headers.value('access-control-allow-credentials'),
        'true',
      );
      expect(
        preflight.headers.value('access-control-allow-methods'),
        contains('POST'),
      );
      expect(
        preflight.headers
            .value('access-control-allow-headers')!
            .toLowerCase()
            .split(',')
            .map((h) => h.trim()),
        containsAll(['content-type', 'correlia-session']),
      );
      expect(preflight.headers[HttpHeaders.setCookieHeader], isNull);
      expect(await _tries(pg, ana), 0);
      expect(await countRows(pg, 'access_budget'), 0);
      expect(api.output, isNot(contains('access:')));

      final signedIn = await accessRpc(api, 'signIn', 'enterCode', const {
        'address': _address,
        'code': _code,
      }, origin: origin);
      expect(signedIn.status, 200, reason: signedIn.body);
      final person = jsonDecode(signedIn.body) as Map<String, Object?>;
      expect(person['email'], _address);
      expect(person['personId'], ana);
      final cookie = signedIn.setCookie!;
      expect(cookie, startsWith('${sessionCookieName()}=cs1.'));
      expect(cookie, contains('HttpOnly'));
      expect(cookie, contains('SameSite=Strict'));
      expect(cookie, contains('Path=/'));
      final pair = cookie.split(';').first;

      final me = await accessRpc(
        api,
        'me',
        'whoAmI',
        const {},
        cookie: pair,
        origin: origin,
      );
      expect(me.status, 200, reason: me.body);
      expect((jsonDecode(me.body) as Map<String, Object?>)['email'], _address);
      expect(await countRows(pg, 'sign_in_code'), 0);
      expect(api.output, isNot(contains(_code)));
      expect(api.output, isNot(contains(pair.split('=').last)));
    }),
  );
}
