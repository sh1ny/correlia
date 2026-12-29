import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import '../people/people.dart';
import '../people/sign_in_runtime.dart';
import '../people/teams.dart';

/// Lets admins create and name teams and set who is in them.
///
/// Every call needs an active installation admin. Being an operator of a team
/// is not enough. Anyone else who is signed in gets [PeopleRefusal.notAdmin],
/// whatever values they sent. Serverpod refuses a request without a required
/// parameter before that check.
class TeamsEndpoint extends Endpoint {
  @override
  bool get requireLogin => true;

  @override
  bool get logSessions => false;

  /// Registers a team with the permanent [key] and the display [name].
  ///
  /// Work that already carries the key belongs to the team from the next read.
  Future<TeamInfo> create(Session session, String key, String name) {
    SignInRuntime.check(session);
    return Teams.create(session, key, name);
  }

  /// Gives the team with [key] another display [name].
  Future<TeamInfo> rename(Session session, String key, String name) {
    SignInRuntime.check(session);
    return Teams.rename(session, key, name);
  }

  /// Returns the first 50 teams whose name starts with [prefix].
  Future<List<TeamInfo>> search(Session session, String prefix) {
    SignInRuntime.check(session);
    return Teams.search(session, prefix);
  }

  /// Returns up to 50 members of the team with [key], after the ID [after].
  Future<TeamMemberPage> listMembers(
    Session session,
    String key,
    String? after,
  ) {
    SignInRuntime.check(session);
    return Teams.listMembers(session, key, after);
  }

  /// Gives the person with [email] the team [role] `viewer` or `operator`, or
  /// takes their role in this team away when it is `remove`.
  Future<void> setMember(
    Session session,
    String key,
    String email,
    String role,
  ) {
    SignInRuntime.check(session);
    return People.setTeamRole(session, key, email, role);
  }
}
