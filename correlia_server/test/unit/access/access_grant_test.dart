import 'package:correlia_server/src/access/access_check.dart';
import 'package:correlia_server/src/access/access_grant.dart';
import 'package:test/test.dart';

void main() {
  group('a call without a grant', () {
    test('MA1 gets no scope outside the test run mode', () {
      for (final mode in ['production', 'staging', 'development']) {
        expect(
          scopeWithoutGrant(mode, fallbackForTest: ResourceScope.all),
          same(ResourceScope.none),
          reason: mode,
        );
      }
    });

    test('MA1 takes the test fallback in the test run mode', () {
      expect(
        scopeWithoutGrant('test', fallbackForTest: ResourceScope.none),
        same(ResourceScope.none),
      );
      expect(scopeWithoutGrant('test'), same(ResourceScope.all));
    });
  });
}
