import 'package:correlia_server/src/incident/lock_key.dart';
import 'package:test/test.dart';

void main() {
  const digest =
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

  test('a fixed group address has a fixed signed 64-bit key', () {
    final key = groupLockKey(tenant: 'ops', ruleId: 'r', groupDigest: digest);
    expect(key, groupLockKey(tenant: 'ops', ruleId: 'r', groupDigest: digest));
    expect(key, _pinned);
  });

  test('tenant, rule ID and digest each change the key', () {
    final base = groupLockKey(tenant: 'ops', ruleId: 'r', groupDigest: digest);
    expect(
      groupLockKey(tenant: 'dev', ruleId: 'r', groupDigest: digest),
      isNot(base),
    );
    expect(
      groupLockKey(tenant: 'ops', ruleId: 's', groupDigest: digest),
      isNot(base),
    );
    expect(
      groupLockKey(
        tenant: 'ops',
        ruleId: 'r',
        groupDigest: digest.replaceFirst('0', 'f'),
      ),
      isNot(base),
    );
  });

  test('field boundaries are unambiguous', () {
    expect(
      groupLockKey(tenant: 'ab', ruleId: 'c', groupDigest: digest),
      isNot(groupLockKey(tenant: 'a', ruleId: 'bc', groupDigest: digest)),
    );
  });
}

// The stored encoding of ADR 0039: changing it needs a migration.
const _pinned = -7853232919407413388;
