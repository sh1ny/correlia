import 'dart:io';

import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

const _passwords = {
  'database': 'test-database-password',
  'serviceSecret': 'test-service-secret-value',
};

/// Loads the shipped production settings as Serverpod does, but with only the
/// given [environment].
ServerpodConfig _load([Map<String, String> environment = const {}]) =>
    ServerpodConfig.loadFromMap(
      'production',
      null,
      _passwords,
      loadYaml(File('config/production.yaml').readAsStringSync()) as YamlMap,
      environment: environment,
    );

void main() {
  test('local production defaults and secure override', () {
    final config = _load();
    for (final (server, port) in [
      (config.apiServer, 18080),
      (config.webServer!, 18082),
    ]) {
      expect(server.port, port);
      expect(server.publicScheme, 'http');
      expect(server.publicHost, '127.0.0.1');
      expect(server.publicPort, port);
    }
    expect(config.insightsServer, isNull);
    expect(config.redis, isNull);
    expect(config.maxRequestSize, 2621440);
    expect(config.sessionLogs.persistentEnabled, isFalse);
    expect(config.sessionLogs.consoleEnabled, isFalse);
    expect(config.allowedOrigins, ['http://127.0.0.1:18082']);

    final database = config.database! as PostgresDatabaseConfig;
    expect((database.host, database.port), ('127.0.0.1', 5432));
    expect((database.name, database.user), ('correlia', 'postgres'));
    expect(database.requireSsl, isFalse);
    expect(database.dataPath, isNull);

    final cookie = config.authCookie!;
    expect(cookie.secure, isFalse);
    expect(cookie.domain, isNull);
    expect(cookie.path, '/');
    expect(cookie.sameSite.name, 'lax');
    expect(
      _load({'SERVERPOD_AUTH_COOKIE_SECURE': 'true'}).authCookie!.secure,
      isTrue,
    );
  });
}
