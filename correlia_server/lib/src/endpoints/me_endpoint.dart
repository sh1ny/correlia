import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import '../people/people.dart';

/// Tells signed-in people who they are.
class MeEndpoint extends Endpoint {
  @override
  bool get requireLogin => true;

  @override
  bool get logSessions => false;

  /// Returns the caller's own address and current role.
  Future<CurrentPerson> get(Session session) async {
    final person = await People.admit(session);
    return CurrentPerson(
      id: person.id!,
      email: person.email,
      role: person.role,
    );
  }
}
