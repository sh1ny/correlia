/// Session secrets, handles and the installation's cookie name (D2, D30).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// The prefix of every session secret.
const sessionSecretPrefix = 'cs1.';

/// The key every sign-in secret is checked under, derived from the service
/// secret.
List<int> derivedAccessKey(String serviceSecret) => Hmac(
  sha256,
  utf8.encode(serviceSecret),
).convert(utf8.encode('correlia sign-in code v1')).bytes;

/// The installation's session cookie name: `correlia_` and the first eight
/// hex digits of an HMAC of a fixed label under the derived key.
String sessionCookieName(String serviceSecret) {
  final digest = Hmac(
    sha256,
    derivedAccessKey(serviceSecret),
  ).convert(utf8.encode('correlia cookie name v1'));
  return 'correlia_${digest.toString().substring(0, 8)}';
}

/// Unpadded base64url, the form of secrets and handles on the wire.
String base64UrlNoPad(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// The 32 secret bytes of a well-formed session secret, or null.
///
/// Only `cs1.` followed by exactly 43 unpadded base64url characters that
/// decode to 32 bytes is accepted.
Uint8List? parseSessionSecret(String value) {
  if (value.length != sessionSecretPrefix.length + 43 ||
      !value.startsWith(sessionSecretPrefix)) {
    return null;
  }
  final encoded = value.substring(sessionSecretPrefix.length);
  try {
    final bytes = base64Url.decode('$encoded=');
    if (bytes.length != 32 || base64UrlNoPad(bytes) != encoded) return null;
    return bytes;
  } on FormatException {
    return null;
  }
}

/// The stored digest of session secret [bytes].
Uint8List sessionDigest(List<int> bytes) =>
    Uint8List.fromList(sha256.convert(bytes).bytes);

/// The 16 handle bytes of a well-formed session handle, or null.
///
/// Only exactly 22 unpadded base64url characters that decode to 16 bytes
/// are accepted.
Uint8List? parseSessionHandle(String value) {
  if (value.length != 22) return null;
  try {
    final bytes = base64Url.decode('$value==');
    if (bytes.length != 16 || base64UrlNoPad(bytes) != value) return null;
    return bytes;
  } on FormatException {
    return null;
  }
}
