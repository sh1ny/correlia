import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';

/// The first administrator's sign-in with a setup token.
class FirstAdminEndpoint extends Endpoint {
  /// Asks for a first-admin code for [address] with the setup [token].
  Future<void> requestCode(Session session, String token, String address) =>
      throw AccessInputException(code: 'token_refused');

  /// Exchanges [code] for the first administrator's session.
  Future<SignedInPerson> enterCode(
    Session session,
    String token,
    String address,
    String code,
  ) => throw AccessInputException(code: 'token_refused');
}
