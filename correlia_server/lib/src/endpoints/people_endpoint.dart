import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import '../people/people.dart';
import '../people/sign_in_runtime.dart';

/// Lets admins manage who can sign in and with which role.
class PeopleEndpoint extends Endpoint {
  @override
  bool get requireLogin => true;

  @override
  bool get logSessions => false;

  /// Lets [email] sign in as [role].
  Future<void> invite(Session session, String email, PersonRole role) {
    SignInRuntime.check(session);
    return People.invite(session, email, role);
  }

  /// Gives the person with [email] another [role].
  Future<void> changeRole(Session session, String email, PersonRole role) {
    SignInRuntime.check(session);
    return People.changeRole(session, email, role);
  }

  /// Ends the access of the person with [email].
  Future<void> remove(Session session, String email) {
    SignInRuntime.check(session);
    return People.remove(session, email);
  }
}
