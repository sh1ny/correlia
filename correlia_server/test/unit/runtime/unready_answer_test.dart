import 'package:correlia_server/src/runtime/unready_answer.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

Future<(int, String)?> _call(
  ({UnmetChecks startup, UnmetChecks readiness}) probes,
  Method method,
  String path,
) async {
  final response = await unreadyResponse(
    method,
    Uri.parse(path).pathSegments,
    startup: probes.startup,
    readiness: probes.readiness,
  );
  return response == null
      ? null
      : (response.statusCode, await response.readAsString());
}

final class _Fixed extends HealthIndicator<bool> {
  const _Fixed(this.name, this.passes);

  @override
  final String name;
  final bool passes;

  @override
  Future<HealthCheckResult> check() async =>
      passes ? pass(observedValue: true) : this.fail(observedValue: false);
}

Future<HealthResponse> _response(Map<String, bool> checks) async =>
    HealthResponse.fromResults([
      for (final MapEntry(key: name, value: passes) in checks.entries)
        await _Fixed(name, passes).check(),
    ]);

void main() {
  ({UnmetChecks startup, UnmetChecks readiness}) probes({
    List<String>? startup,
    List<String>? readiness,
  }) => (startup: () async => startup, readiness: () async => readiness);

  test('an unready probe names only its unmet checks', () async {
    final p = probes(
      startup: ['console_origin_port'],
      readiness: ['console_origin_port', 'correlia:storage'],
    );
    expect(await _call(p, Method.get, '/startupz'), (
      503,
      'not ready: console_origin_port',
    ));
    expect(await _call(p, Method.head, '/startupz'), isNotNull);
    expect(await _call(p, Method.get, '/readyz'), (
      503,
      'not ready: console_origin_port, correlia:storage',
    ));
  });

  test('a passing probe and other paths keep the inner answer', () async {
    final p = probes(startup: ['access_key']);
    expect(await _call(p, Method.get, '/readyz'), isNull);
    expect(await _call(p, Method.get, '/livez'), isNull);
    expect(await _call(p, Method.post, '/startupz'), isNull);
    expect(await _call(p, Method.get, '/startupz/x'), isNull);
  });

  test('failing indicators are named, the startup one by its check', () async {
    final response = await _response({
      'correlia:startup': false,
      'correlia:storage': false,
      'serverpod:database': true,
    });
    expect(unmetChecks(response, blockedBy: 'console_origin_port'), [
      'console_origin_port',
      'correlia:storage',
    ]);
    expect(unmetChecks(response), ['correlia:startup', 'correlia:storage']);
    final access = await _response({
      'correlia:access': false,
      'serverpod:database': true,
    });
    expect(unmetChecks(access, access: 'first_admin_setup'), [
      'first_admin_setup',
    ]);
    expect(
      unmetChecks(await _response({'serverpod:database': true})),
      isNull,
    );
  });

  test('the access check is left out while the startup one fails', () async {
    final response = await _response({
      'correlia:startup': false,
      'correlia:access': false,
    });
    expect(
      unmetChecks(
        response,
        blockedBy: 'console_origin_port',
        access: 'access_key',
      ),
      ['console_origin_port'],
    );
    expect(unmetChecks(response, access: 'access_key'), ['correlia:startup']);
  });
}
