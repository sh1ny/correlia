import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';

import 'person_access.dart';

/// Seeds an invited person at [address] holding the live sign-in [code],
/// stored the way the service stores it: challenge 1 and the digest under
/// the key derived from [secret]. Returns the person id.
Future<int> seedInvitedWithCode(
  Connection pg,
  String address,
  String code, {
  String secret = testServiceSecret,
}) async {
  final rows = await pg.execute(
    Sql.named('''
      INSERT INTO person ("email","emailKey","emailSort","displayName",
        "nameSort","role","state","invitedAt","codeChallenge","codeHourCount")
      VALUES (@email, @email, @sort, NULL, '\\x'::bytea, 'viewer', 'invited',
        correlia_now(), 1, 0)
      RETURNING id
    '''),
    parameters: {
      'email': address,
      'sort': Uint8List.fromList(utf8.encode(address)),
    },
  );
  final personId = rows.single[0]! as int;
  final digest = Hmac(
    sha256,
    derivedAccessKey(secret),
  ).convert(utf8.encode('sign-in:$personId:1:$code')).bytes;
  await pg.execute(
    Sql.named('''
      INSERT INTO sign_in_code ("personId", challenge, "codeHmac",
        "expiresAt", "wrongTries")
      VALUES (@id, 1, @digest,
        (correlia_now() AT TIME ZONE 'UTC') + interval '10 minutes', 0)
    '''),
    parameters: {'id': personId, 'digest': Uint8List.fromList(digest)},
  );
  return personId;
}

/// The live code [personId] holds now, found from its stored digest by
/// trying every six-digit code under the key derived from [secret]: how a
/// test learns a code that was never mailed.
Future<String> storedCode(
  Connection pg,
  int personId, {
  String secret = testServiceSecret,
}) async {
  final row = (await pg.execute(
    Sql.named(
      'SELECT challenge, "codeHmac" FROM sign_in_code WHERE "personId" = @id',
    ),
    parameters: {'id': personId},
  )).single;
  final challenge = row[0]! as int;
  final stored = Digest(row[1]! as List<int>);
  final hmac = Hmac(sha256, derivedAccessKey(secret));
  for (var n = 0; n < 1000000; n++) {
    final code = n.toString().padLeft(6, '0');
    if (hmac.convert(utf8.encode('sign-in:$personId:$challenge:$code')) ==
        stored) {
      return code;
    }
  }
  throw StateError('no six-digit code matches the stored digest');
}
