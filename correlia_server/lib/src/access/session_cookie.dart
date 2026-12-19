/// The session cookie of an installation (D2, D30).
library;

import 'package:serverpod/serverpod.dart' show WebAuthCookieConfig;
import 'package:serverpod_shared/serverpod_shared.dart' show CookieSameSite;

import 'session_secret.dart';

/// The session cookie of the installation whose service secret is
/// [serviceSecret]: HttpOnly, `SameSite=Strict`, `Path=/`, and named from
/// the secret, so two installations on one host keep apart.
///
/// The session cookie is not `Secure` because Correlia serves plain HTTP on
/// loopback; M10 must mark it `Secure`.
WebAuthCookieConfig sessionCookie(String serviceSecret) => WebAuthCookieConfig(
  name: sessionCookieName(serviceSecret),
  secure: false,
  sameSite: CookieSameSite.strict,
);
