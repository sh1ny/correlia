import 'package:serverpod/serverpod.dart';

import '../access/first_admin_setup.dart';
import '../access/sign_in_address.dart';
import '../generated/protocol.dart';

/// The first administrator's sign-in with a setup token.
class FirstAdminEndpoint extends Endpoint {
  @override
  bool get logSessions => false;

  /// Asks for a first-admin code for [address] with the setup [token].
  Future<void> requestCode(
    Session session,
    String token,
    String address,
  ) async {
    _checkShape(token, address);
    throw AccessInputException(code: 'token_refused');
  }

  /// Exchanges [code] for the first administrator's session.
  Future<SignedInPerson> enterCode(
    Session session,
    String token,
    String address,
    String code,
  ) async {
    _checkShape(token, address);
    throw AccessInputException(code: 'token_refused');
  }

  /// Refuses an out-of-shape [token] or [address] with `invalid_input`,
  /// before any database work and without a charge (SI8g).
  static void _checkShape(String token, String address) {
    if (parseFirstAdminToken(token) == null || parseAddress(address) == null) {
      throw AccessInputException(code: 'invalid_input');
    }
  }
}
