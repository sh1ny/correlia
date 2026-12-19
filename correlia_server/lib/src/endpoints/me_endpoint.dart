import 'package:serverpod/serverpod.dart';

import '../access/access_check.dart';
import '../access/access_grant.dart';
import '../generated/protocol.dart';

/// The signed-in person's own account.
class MeEndpoint extends Endpoint {
  /// Who the cookie's session belongs to.
  Future<SignedInPerson> whoAmI(Session session) async {
    final caller = AccessGrant.of(session)?.caller;
    if (caller is! PersonCaller) {
      throw AccessRefused(reason: AccessRefusedReason.signedOut);
    }
    final rows = await session.db.unsafeQuery(
      'SELECT p.email, k."installationId" FROM person p '
      'LEFT JOIN access_key_check k ON k.slot = 1 WHERE p.id = @id',
      parameters: QueryParameters.named({'id': caller.personId}),
    );
    return SignedInPerson(
      personId: caller.personId,
      email: rows.single[0]! as String,
      role: caller.role.name,
      sessionHandle: caller.handle,
      installationId: rows.single[1] as String? ?? '',
    );
  }
}
