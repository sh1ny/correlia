import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../event/identity.dart' show canonicalTuple;

/// The advisory lock key of a correlation group address.
///
/// It is the first eight bytes, as a signed 64-bit integer, of SHA-256 over
/// the canonical tuple (`correlia.group-lock.v1`, [tenant], [ruleId],
/// [groupDigest]). The key derived for a candidate group and the `lock_key`
/// stored on its incidents must agree, so a change to this encoding needs a
/// coordinated migration of the stored keys (ADR 0039).
int groupLockKey({
  required String tenant,
  required String ruleId,
  required String groupDigest,
}) {
  final digest = sha256.convert(
    canonicalTuple([
      ('domain', utf8.encode('correlia.group-lock.v1')),
      ('tenant', utf8.encode(tenant)),
      ('rule_id', utf8.encode(ruleId)),
      ('group_digest', utf8.encode(groupDigest)),
    ]),
  );
  return ByteData.sublistView(
    Uint8List.fromList(digest.bytes),
  ).getInt64(0, Endian.big);
}
