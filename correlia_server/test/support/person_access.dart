import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';

/// The service secret every test child server runs with.
///
/// Tests compute cookie names and digests from it on their own, so a server
/// that derives them differently fails the tests that sign people in.
const testServiceSecret = 'correlia-test-service-secret-0123456789abcdef';

/// The key every sign-in secret is checked under, derived as the design says.
List<int> derivedAccessKey([String secret = testServiceSecret]) => Hmac(
  sha256,
  utf8.encode(secret),
).convert(utf8.encode('correlia sign-in code v1')).bytes;

/// The installation's cookie name for [secret].
String sessionCookieName([String secret = testServiceSecret]) {
  final digest = Hmac(
    sha256,
    derivedAccessKey(secret),
  ).convert(utf8.encode('correlia cookie name v1'));
  return 'correlia_${digest.toString().substring(0, 8)}';
}

String _base64Url(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// A person the test seeded, with one live session.
typedef SeededPerson = ({
  int personId,
  int sessionId,
  String email,
  String role,
  String secret,
  String handle,
});

/// The cookie header value that carries [person]'s session.
String sessionCookie(SeededPerson person, [String? name]) =>
    '${name ?? sessionCookieName()}=${person.secret}';

final _random = Random.secure();
var _serial = 0;

/// Inserts an active person with [role] and one live session.
///
/// The stored role is written as given, so a test can store one that is not
/// a role. The session's secret and handle are fresh random values.
Future<SeededPerson> seedPerson(
  Connection pg,
  String role, {
  String? email,
  String state = 'active',
}) async {
  final address =
      email ?? 'person${_serial++}-${_random.nextInt(1 << 30)}@example.test';
  final lower = utf8.encode(address.toLowerCase());
  final person = await pg.execute(
    Sql.named('''
      INSERT INTO person ("email","emailKey","emailSort","displayName","nameSort",
        "role","state","invitedAt","codeChallenge","codeHourCount")
      VALUES (@email, @key, @sort, NULL, '\\x'::bytea, @role, @state,
        correlia_now(), 0, 0)
      RETURNING id
    '''),
    parameters: {
      'email': address,
      'key': state == 'removed' ? null : address.toLowerCase(),
      'sort': Uint8List.fromList(lower),
      'role': role,
      'state': state,
    },
  );
  final personId = person.single[0]! as int;
  final session = await seedSession(pg, personId);
  return (
    personId: personId,
    sessionId: session.sessionId,
    email: address,
    role: role,
    secret: session.secret,
    handle: session.handle,
  );
}

/// Inserts a live session for [personId] and returns its secret and handle.
Future<({int sessionId, String secret, String handle})> seedSession(
  Connection pg,
  int personId,
) async {
  final secretBytes = List<int>.generate(32, (_) => _random.nextInt(256));
  final handleBytes = List<int>.generate(16, (_) => _random.nextInt(256));
  final rows = await pg.execute(
    Sql.named('''
      INSERT INTO person_session ("personId","tokenDigest","handle","createdAt",
        "lastUsedAt","browser")
      VALUES (@person, @digest, @handle, correlia_now(), correlia_now(),
        'Other on Other')
      RETURNING id
    '''),
    parameters: {
      'person': personId,
      'digest': Uint8List.fromList(sha256.convert(secretBytes).bytes),
      'handle': Uint8List.fromList(handleBytes),
    },
  );
  return (
    sessionId: rows.single[0]! as int,
    secret: 'cs1.${_base64Url(secretBytes)}',
    handle: _base64Url(handleBytes),
  );
}

/// A well-formed handle that names no session.
String get unknownHandle =>
    _base64Url(List<int>.generate(16, (_) => _random.nextInt(256)));

/// A well-formed session secret that names no session.
String unknownSecret() =>
    'cs1.${_base64Url(List<int>.generate(32, (_) => _random.nextInt(256)))}';
