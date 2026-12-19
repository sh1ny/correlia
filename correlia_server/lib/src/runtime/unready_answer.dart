import 'package:serverpod/serverpod.dart';

/// The unmet check names of one probe, or null when the probe passes.
typedef UnmetChecks = Future<List<String>?> Function();

/// Answers an unready `/startupz` or `/readyz` with HTTP 503 and a plain-text
/// body that names only the unmet checks, such as
/// `not ready: console_origin_port` (owner decision, build group 4).
///
/// Serverpod shows its health body only to an authenticated request, and no
/// Correlia caller authenticates to Serverpod. A passing probe keeps
/// Serverpod's own answer; every other path passes through.
Middleware unreadyAnswer({
  required UnmetChecks startup,
  required UnmetChecks readiness,
}) =>
    (next) =>
        (request) async =>
            await unreadyResponse(
              request.method,
              request.url.pathSegments,
              startup: startup,
              readiness: readiness,
            ) ??
            await next(request);

/// The answer [unreadyAnswer] gives a [method] request for [path]: a 503
/// naming the unmet checks, or null to keep the inner answer.
Future<Response?> unreadyResponse(
  Method method,
  List<String> path, {
  required UnmetChecks startup,
  required UnmetChecks readiness,
}) async {
  final probe = switch ((method, path)) {
    (Method.get || Method.head, ['startupz']) => startup,
    (Method.get || Method.head, ['readyz']) => readiness,
    _ => null,
  };
  final unmet = await probe?.call();
  if (unmet == null) return null;
  return Response(
    503,
    body: Body.fromString('not ready: ${unmet.join(', ')}'),
  );
}

/// The unmet check names of [response], or null when it passes: each
/// failing indicator by its name, with Correlia's startup indicator replaced
/// by [blockedBy] when a start check holds the process, and the access
/// indicator's name by [access], the access check it names. While the
/// startup indicator fails, the access indicator is left out.
List<String>? unmetChecks(
  HealthResponse response, {
  String? blockedBy,
  String? access,
}) {
  if (response.isHealthy) return null;
  bool fails(List<HealthCheckResult> results) =>
      results.any((r) => r.status == HealthStatus.fail);
  // The key watch starts with the subsystems, so the access check is not
  // decided while the startup indicator still holds the process.
  final starting = fails(response.checks['correlia:startup'] ?? const []);
  return [
    for (final MapEntry(key: name, value: results) in response.checks.entries)
      if (fails(results) && !(starting && name == 'correlia:access'))
        switch (name) {
          'correlia:startup' when blockedBy != null => blockedBy,
          'correlia:access' when access != null => access,
          _ => name,
        },
  ];
}
