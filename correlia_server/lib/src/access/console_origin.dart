/// The one console origin of an installation (D14).
library;

import 'dart:convert';

import 'package:serverpod/serverpod.dart';

/// The configured console origin, or why the configuration is refused.
sealed class ConsoleOriginCheck {
  const ConsoleOriginCheck();
}

/// The single canonical console origin.
final class ConsoleOrigin extends ConsoleOriginCheck {
  /// The origin [origin], whose host is [host] and port [port].
  const ConsoleOrigin(this.origin, this.host, this.port);

  /// The origin exactly as a browser sends it, such as
  /// `http://localhost:8082`.
  final String origin;

  /// The host as it appears in a URL: `localhost`, `127.0.0.1` or `[::1]`.
  final String host;

  /// The origin's port.
  final int port;
}

/// A refused `allowedOrigins` setting; [message] is fixed text that names
/// the key and, for a noncanonical entry, the form a browser would send.
final class ConsoleOriginRefused extends ConsoleOriginCheck {
  /// A refusal with [message].
  const ConsoleOriginRefused(this.message);

  /// What the start log says.
  final String message;
}

const _general =
    'allowedOrigins must list exactly one http:// console origin on '
    'localhost, 127.0.0.1 or [::1], with a port and no path';

final _form = RegExp(
  r'^([A-Za-z][A-Za-z0-9+.-]*)://(\[[^\]]*\]|[^/:?#\[\]@]*)(?::([0-9]*))?(/.*)?$',
);

/// Checks Serverpod's `allowedOrigins` against the rule of D14.
ConsoleOriginCheck checkAllowedOrigins(List<String>? origins) {
  if (origins == null || origins.length != 1) {
    return const ConsoleOriginRefused(_general);
  }
  final raw = origins.single;
  final match = _form.firstMatch(raw);
  if (match == null) return const ConsoleOriginRefused(_general);
  final scheme = match[1]!;
  final host = match[2]!;
  final portText = match[3];
  final path = match[4];
  if (scheme.toLowerCase() != 'http') {
    return const ConsoleOriginRefused(_general);
  }
  final lowerHost = host.toLowerCase();
  if (!const {'localhost', '127.0.0.1', '[::1]'}.contains(lowerHost)) {
    return const ConsoleOriginRefused(_general);
  }
  if (path != null && path != '/') return const ConsoleOriginRefused(_general);
  final port = portText == null || portText.isEmpty
      ? 80
      : int.tryParse(portText);
  if (port == null || port < 1 || port > 65535) {
    return const ConsoleOriginRefused(_general);
  }
  if (port == 80) {
    return const ConsoleOriginRefused(
      'allowedOrigins: allowed_origin_not_canonical: a port-80 origin cannot '
      'be configured, because a browser sends it without the port',
    );
  }
  final canonical = 'http://$lowerHost:$port';
  if (raw != canonical) {
    return ConsoleOriginRefused(
      'allowedOrigins: allowed_origin_not_canonical: write it as $canonical',
    );
  }
  return ConsoleOrigin(canonical, lowerHost, port);
}

/// Whether [publicHost], the API's public host, names the console origin's
/// [host], so the console's API address shares the origin's host (D14).
bool apiHostMatches(String publicHost, String host) {
  String bare(String value) {
    final lower = value.toLowerCase();
    return lower.startsWith('[') && lower.endsWith(']')
        ? lower.substring(1, lower.length - 1)
        : lower;
  }

  return bare(publicHost) == bare(host);
}

/// Answers `/assets/assets/config.json` for the console (D14): the API
/// address on the console origin's host and this process's bound API port.
/// The console build's own `config.json` is never served.
final class ConsoleConfigRoute extends Route {
  /// The route for [origin], reading the bound API port from [apiPort].
  ConsoleConfigRoute(this.origin, this.apiPort)
    : super(methods: {Method.get, Method.head});

  /// The console origin.
  final ConsoleOrigin origin;

  /// The API listener's bound port.
  final int Function() apiPort;

  Response _answer() => Response.ok(
    body: Body.fromString(
      jsonEncode({'apiUrl': 'http://${origin.host}:${apiPort()}/'}),
      mimeType: MimeType.json,
    ),
    headers: Headers.build((headers) {
      headers.cacheControl = CacheControlHeader(noStore: true);
    }),
  );

  // The answer needs no session, so skip the session lookup of [Route.call].
  @override
  Future<Result> call(Request req) async => _answer();

  @override
  Result handleCall(Session session, Request request) => _answer();
}
