import 'package:relic_core/relic_core.dart';

import '../generated/protocol.dart';
import '../runtime/process_options.dart';

/// Restricts which calls reach the console and the sign-in endpoints.
///
/// It checks where a call comes from, never who makes it. A call that passes
/// still needs a signed-in person, except to sign in.
abstract final class ConsoleAccessPolicy {
  /// Throws [ConsoleAccessDeniedException] unless this process serves the
  /// console and may answer [request].
  ///
  /// In development and test the request must also be local and safe. In
  /// production the listening address decides who can reach the server.
  static void check(String runMode, ProcessRole role, Request? request) {
    if (request == null ||
        (role != ProcessRole.api && role != ProcessRole.all)) {
      _deny();
    }
    switch (runMode) {
      case 'production':
        return;
      case 'development' || 'test'
          when _loopback(request.connectionInfo.remote.address) &&
              _allowedHost(request.headers['host']) &&
              _allowedOrigin(request.headers['origin']):
        return;
      default:
        _deny();
    }
  }

  /// Throws [ConsoleAccessDeniedException] unless [request] may ask for or use
  /// a sign-in code.
  ///
  /// It must be a POST in every run mode, because a browser sends no Origin
  /// with a simple GET and Serverpod reads arguments from the URL. In
  /// production an Origin, when there is one, must be exactly one of
  /// [allowedOrigins]. Serverpod itself checks it only on calls that carry the
  /// cookie marker.
  static void checkCodeCall(
    String runMode,
    Request? request,
    List<String>? allowedOrigins,
  ) {
    if (request?.method != Method.post) _deny();
    if (runMode != 'production') return;
    switch (request?.headers['origin']?.toList()) {
      case null:
        return;
      case [final origin] when allowedOrigins?.contains(origin) ?? false:
        return;
      default:
        _deny();
    }
  }

  static Never _deny() =>
      throw ConsoleAccessDeniedException(message: 'Console access denied');

  static bool _loopback(IPAddress address) {
    final bytes = address.bytes;
    if (bytes.length == 4) return bytes[0] == 127;
    if (bytes.length != 16) return false;
    for (var i = 0; i < 10; i++) {
      if (bytes[i] != 0) return false;
    }
    // A dual-stack listener represents IPv4 TCP peers as ::ffff:a.b.c.d.
    if (bytes[10] == 255 && bytes[11] == 255) return bytes[12] == 127;
    for (var i = 10; i < 15; i++) {
      if (bytes[i] != 0) return false;
    }
    return bytes[15] == 1;
  }

  static bool _hostName(String host) =>
      host == 'localhost' ||
      host == '127.0.0.1' ||
      host == '[::1]' ||
      host == '::1';

  static bool _allowedHost(Iterable<String>? values) {
    if (values == null || values.length != 1) return false;
    final raw = values.single;
    try {
      final uri = Uri.parse('http://$raw');
      return uri.hasAuthority &&
          uri.userInfo.isEmpty &&
          uri.path.isEmpty &&
          !uri.hasQuery &&
          !uri.hasFragment &&
          _hostName(uri.host) &&
          (!uri.hasPort || uri.port <= 65535);
    } on FormatException {
      return false;
    }
  }

  static bool _allowedOrigin(Iterable<String>? values) {
    if (values == null) return true;
    if (values.length != 1) return false;
    try {
      final uri = Uri.parse(values.single);
      return uri.scheme == 'http' &&
          uri.hasAuthority &&
          uri.userInfo.isEmpty &&
          uri.path.isEmpty &&
          !uri.hasQuery &&
          !uri.hasFragment &&
          _hostName(uri.host) &&
          (!uri.hasPort || uri.port <= 65535);
    } on FormatException {
      return false;
    }
  }
}
