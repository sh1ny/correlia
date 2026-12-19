import 'package:correlia_server/src/access/console_origin.dart';
import 'package:test/test.dart';

String? _refusal(List<String>? origins) => switch (checkAllowedOrigins(
  origins,
)) {
  ConsoleOriginRefused(:final message) => message,
  ConsoleOrigin() => null,
};

void main() {
  test('one canonical loopback origin is the console origin', () {
    for (final (origin, host, port) in [
      ('http://localhost:8082', 'localhost', 8082),
      ('http://127.0.0.1:18082', '127.0.0.1', 18082),
      ('http://[::1]:8082', '[::1]', 8082),
    ]) {
      expect(
        checkAllowedOrigins([origin]),
        isA<ConsoleOrigin>()
            .having((o) => o.origin, 'origin', origin)
            .having((o) => o.host, 'host', host)
            .having((o) => o.port, 'port', port),
      );
    }
  });

  test('a list that is not one loopback http origin names the key', () {
    for (final origins in <List<String>?>[
      null,
      [],
      ['http://localhost:8082', 'http://localhost:9082'],
      ['*'],
      ['https://localhost:8082'],
      ['http://example.com:8082'],
      ['http://10.0.0.1:8082'],
      ['http://localhost:8082/console'],
      ['http://localhost:8082?x=1'],
      ['http://user@localhost:8082'],
      ['http://localhost:99999'],
      ['http://localhost:0'],
      [''],
    ]) {
      final message = _refusal(origins);
      expect(message, contains('allowedOrigins'), reason: '$origins');
      expect(
        message,
        isNot(contains('allowed_origin_not_canonical')),
        reason: '$origins',
      );
    }
  });

  test('a noncanonical entry names the form a browser sends', () {
    for (final (origin, canonical) in [
      ('http://LOCALHOST:8082', 'http://localhost:8082'),
      ('HTTP://localhost:8082', 'http://localhost:8082'),
      ('http://localhost:8082/', 'http://localhost:8082'),
      ('http://localhost:08082', 'http://localhost:8082'),
      ('http://[::1]:8082/', 'http://[::1]:8082'),
    ]) {
      expect(
        _refusal([origin]),
        allOf(
          contains('allowedOrigins'),
          contains('allowed_origin_not_canonical'),
          contains(canonical),
        ),
        reason: origin,
      );
    }
    for (final origin in ['http://localhost', 'http://localhost:80']) {
      expect(
        _refusal([origin]),
        allOf(
          contains('allowed_origin_not_canonical'),
          contains('port-80 origin cannot be configured'),
        ),
        reason: origin,
      );
    }
  });

  test('the API host must be the origin host', () {
    expect(apiHostMatches('localhost', 'localhost'), isTrue);
    expect(apiHostMatches('LocalHost', 'localhost'), isTrue);
    expect(apiHostMatches('::1', '[::1]'), isTrue);
    expect(apiHostMatches('[::1]', '[::1]'), isTrue);
    expect(apiHostMatches('localhost', '127.0.0.1'), isFalse);
    expect(apiHostMatches('127.0.0.1', '[::1]'), isFalse);
  });
}
