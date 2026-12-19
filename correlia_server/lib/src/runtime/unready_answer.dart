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
/// by [blockedBy] when a start check holds the process.
List<String>? unmetChecks(HealthResponse response, {String? blockedBy}) {
  if (response.isHealthy) return null;
  return [
    for (final MapEntry(key: name, value: results) in response.checks.entries)
      if (results.any((r) => r.status == HealthStatus.fail))
        name == 'correlia:startup' && blockedBy != null ? blockedBy : name,
  ];
}
