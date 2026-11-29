import 'dart:io';

/// Parses an HTTPS destination, or test/development HTTP on loopback only.
Uri? operatorDestinationUri(String text, {required String runMode}) {
  final uri = Uri.tryParse(text);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.port < 1 ||
      uri.port > 65535) {
    return null;
  }
  if (uri.scheme == 'https') return uri;
  if (uri.scheme == 'http' &&
      (runMode == 'development' || runMode == 'test') &&
      (uri.host == 'localhost' ||
          (InternetAddress.tryParse(uri.host)?.isLoopback ?? false))) {
    return uri;
  }
  return null;
}
