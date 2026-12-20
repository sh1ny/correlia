import 'dart:convert';
import 'dart:typed_data';

import 'package:correlia_server/src/access/access_pipeline.dart';
import 'package:correlia_server/src/access/session_cookie.dart';
import 'package:correlia_server/src/access/session_secret.dart';
import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/generated/protocol.dart';
import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/person_access.dart' show testServiceSecret;
import '../support/session_bench.dart';
import '../support/sign_in_bench.dart';

const _ana = 'ana@example.test';

Uint8List _bytes(Object? value) => switch (value) {
  final ByteData data => data.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  ),
  final Uint8List bytes => bytes,
  _ => throw StateError('expected bytes, got ${value.runtimeType}'),
};

const _alphabet =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

/// The 32 bytes a secret's 43 characters spell, ignoring the last
/// character's two unused bits, as a lenient decoder would.
List<int> _secretBytes(String secret) {
  var bits = BigInt.zero;
  for (final char in secret.substring(4).split('')) {
    bits = (bits << 6) | BigInt.from(_alphabet.indexOf(char));
  }
  bits >>= 2;
  return [
    for (var i = 31; i >= 0; i--)
      ((bits >> (8 * i)) & BigInt.from(255)).toInt(),
  ];
}

void main() {
  withServerpod(
    'sessions',
    (builder, _) {
      late SignInBench bench;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
      });

      test('SI13 the session is not readable by the page', () async {
        final ana = await bench.person(_ana);
        await bench.seedCode(ana, '424242');
        final answer = await bench.service().enterCode(_ana, '424242');
        final signedIn = answer as EntrySignedIn;
        final secret = signedIn.secret;

        final header = sessionCookie(
          testServiceSecret,
        ).buildSetCookieHeader(secret).encode();
        expect(header, startsWith('${sessionCookieName(testServiceSecret)}='));
        expect(header, contains('HttpOnly'));
        expect(header, contains('SameSite=Strict'));
        expect(header, contains('Path=/'));
        expect(header, isNot(contains('Secure')));

        // The reply body is the endpoint's typed person: no secret in it.
        final body = jsonEncode(
          SignedInPerson(
            personId: signedIn.personId,
            email: signedIn.email,
            role: signedIn.role,
            sessionHandle: signedIn.handle,
            installationId: signedIn.installationId,
          ).toJson(),
        );
        final spelled = secret.substring(4);
        expect(body, isNot(contains(spelled)));

        final rows = await bench.session.db.unsafeQuery(
          'SELECT "tokenDigest", handle, browser FROM person_session '
          'WHERE "personId" = @id',
          parameters: QueryParameters.named({'id': ana}),
        );
        final [digest, handle, browser] = rows.single.toList();
        final raw = _secretBytes(secret);
        expect(_bytes(digest), sha256.convert(raw).bytes);
        expect(_bytes(handle), isNot(raw));
        expect(browser, isNot(contains(spelled)));
        final events = await bench.events(
          (await bench.session.db.unsafeQuery(
                'SELECT id FROM person_session WHERE "personId" = @id',
                parameters: QueryParameters.named({'id': ana}),
              )).single[0]!
              as int,
        );
        expect(events.map((e) => (e.kind, e.actor)), [
          ('sign_in', 'person:$ana'),
        ]);
      });

      test('SI14 the 21st session ends the oldest', () async {
        final ana = await bench.person(_ana);
        final sessions = <BenchSession>[];
        for (var i = 0; i < 20; i++) {
          sessions.add(await bench.signIn(ana, _ana));
          await bench.advance(const Duration(minutes: 1));
        }
        // The fifth session's recorded last use is the oldest, not the
        // first's: last use decides, not sign-in order.
        for (final (i, s) in sessions.indexed) {
          if (i == 4) continue;
          await bench.setLastUse(s.sessionId, bench.now);
        }
        await bench.advance(const Duration(minutes: 1));
        final newest = await bench.signIn(ana, _ana);

        final oldest = await bench.sessionRow(sessions[4].sessionId);
        expect(oldest.reason, 'limit');
        expect(oldest.ended, bench.now);
        expect(
          (await bench.events(
            sessions[4].sessionId,
          )).map((e) => (e.kind, e.actor, e.detail)),
          [
            ('sign_in', 'person:$ana', null),
            ('session_ended', 'person:$ana', 'limit'),
          ],
        );
        expect(await bench.liveSessions(ana), 20);

        final lookup = bench.lookup();
        expect(
          await bench.call(lookup, sessions[4].secret),
          isA<Refusal>().having(
            (r) => r.answer,
            'answer',
            AccessAnswer.unauthorized,
          ),
        );
        for (final s in [...sessions..removeAt(4), newest]) {
          expect(await bench.call(lookup, s.secret), isA<Proceed>());
        }
      });

      test('SI14b a session past its deadline, not yet swept, does not '
          'count toward the 20', () async {
        final ana = await bench.person(_ana);
        final sessions = <BenchSession>[];
        for (var i = 0; i < 20; i++) {
          sessions.add(await bench.signIn(ana, _ana));
          await bench.advance(const Duration(minutes: 1));
        }
        // Every session was used just now, except the fifth, used least
        // recently. The first one started more than seven days ago: past its
        // limit, though nothing has recorded that yet.
        await bench.session.db.unsafeExecute(
          'UPDATE person_session SET "createdAt" = "createdAt" - '
          'make_interval(days => 8) WHERE id = @id',
          parameters: QueryParameters.named({'id': sessions[0].sessionId}),
        );
        for (final (i, s) in sessions.indexed) {
          if (i == 4) continue;
          await bench.setLastUse(s.sessionId, bench.now);
        }
        await bench.setLastUse(
          sessions[4].sessionId,
          bench.now.subtract(const Duration(hours: 1)),
        );
        await bench.advance(const Duration(minutes: 1));
        expect(await bench.liveSessions(ana), 20, reason: 'not swept yet');
        final newest = await bench.signIn(ana, _ana);

        // 19 sessions were within their limits: the 20th live one needs no
        // other to end.
        final limited = await bench.session.db.unsafeQuery(
          "SELECT id FROM person_session WHERE \"endReason\" = 'limit'",
        );
        expect(limited, isEmpty);
        final lookup = bench.lookup();
        expect(
          await bench.call(lookup, sessions[0].secret),
          isA<Refusal>().having(
            (r) => r.answer,
            'answer',
            AccessAnswer.unauthorized,
          ),
        );
        for (final s in [...sessions.skip(1), newest]) {
          expect(await bench.call(lookup, s.secret), isA<Proceed>());
        }
      });

      test('SI15 a forged or altered secret', () async {
        final ana = await bench.person(_ana);
        final live = await bench.signIn(ana, _ana);
        final body = live.secret.substring(4);
        final first = _alphabet[(_alphabet.indexOf(body[0]) + 1) % 64];
        final lastValue = _alphabet.indexOf(body[body.length - 1]);
        // 32 bytes leave the last character's two low bits unused.
        final nonCanonical = _alphabet[lastValue ^ 1];
        final cases = {
          'one character changed': 'cs1.$first${body.substring(1)}',
          'not the session format': 'cs2.$body',
          'padded': '${live.secret}=',
          'non-canonical': 'cs1.${body.substring(0, 42)}$nonCanonical',
        };
        expect(
          _secretBytes(cases['non-canonical']!),
          _secretBytes(live.secret),
          reason: 'the spelling decodes to the live bytes',
        );
        for (final MapEntry(key: name, value: cookie) in cases.entries) {
          final lookup = bench.lookup();
          expect(
            await bench.call(lookup, cookie),
            isA<Refusal>().having(
              (r) => r.answer,
              'answer',
              AccessAnswer.unauthorized,
            ),
            reason: name,
          );
          expect(
            lookup.read,
            name == 'one character changed' ? 'session' : 'none',
            reason: name,
          );
        }
        final row = await bench.sessionRow(live.sessionId);
        expect(row.ended, isNull);
        expect(row.lastUsed, benchStart);
        expect(await bench.call(bench.lookup(), live.secret), isA<Proceed>());
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
