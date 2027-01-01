import 'package:serverpod/serverpod.dart';
import 'package:serverpod_auth_idp_server/core.dart';
import 'package:serverpod_auth_idp_server/providers/email.dart';

import '../generated/protocol.dart';
import 'sign_in_runtime.dart';
import 'teams.dart';

/// The invited people and their roles.
///
/// Roles live only here. A session says who is calling, never what they may do.
abstract final class People {
  /// The active person behind the session, or null.
  static Future<PersonRow?> current(
    Session session, {
    Transaction? transaction,
  }) async {
    final caller = session.authenticated;
    if (caller == null) return null;
    return PersonRow.db.findFirstRow(
      session,
      where: (t) =>
          t.authUserId.equals(caller.authUserId) & t.active.equals(true),
      transaction: transaction,
    );
  }

  /// The active person behind the session. Anyone else is answered as if they
  /// were not signed in.
  static Future<PersonRow> require(Session session) async =>
      await current(session) ?? (throw notSignedIn);

  /// The refusal of a caller who is not an active person.
  static final notSignedIn = NotAuthorizedException(
    reason: AuthenticationFailureReason.unauthenticated,
  );

  /// The active person who makes this call to a ready local server.
  ///
  /// Await it before anything else in a call. It reads the person again every
  /// time, so a change counts from their next call.
  static Future<PersonRow> admit(Session session) async {
    SignInRuntime.check(session);
    return require(session);
  }

  /// Like [admit], for a person whose role allows operating. Throws [denied]
  /// for anyone else who is signed in.
  static Future<PersonRow> admitOperator(
    Session session, {
    required SerializableException denied,
  }) async {
    final person = await admit(session);
    return switch (person.role) {
      PersonRole.incidentOperator || PersonRole.admin => person,
      PersonRole.viewer => throw denied,
    };
  }

  /// The active admin behind the session. Anyone else is refused.
  ///
  /// Await it before the call looks at any input, so the answer to others
  /// never depends on what they sent.
  static Future<PersonRow> requireAdmin(
    Session session, {
    Transaction? transaction,
  }) async {
    final actor = await current(session, transaction: transaction);
    return actor != null && actor.role == PersonRole.admin
        ? actor
        : throw PeopleException(reason: PeopleRefusal.notAdmin);
  }

  /// Throws unless the person behind the session is still active and the very
  /// session that opened this call has neither ended nor expired.
  ///
  /// Unlike a new call, this does not count as use of the session.
  static Future<void> requireLive(Session session) async {
    final caller = session.authenticated!;
    // Both start now, so a caller who gives up meanwhile causes no later query.
    final sessions =
        AuthServices.getTokenManager<ServerSideSessionsTokenManager>()
            .serverSideSessions
            .listSessions(
              session,
              authUserId: caller.authUserId,
              expired: false,
            );
    await Future.wait([require(session), sessions]);
    if (!(await sessions).any(
      (live) => live.id == caller.serverSideSessionId,
    )) {
      throw notSignedIn;
    }
  }

  /// Lets [email] sign in with [role].
  ///
  /// Inviting a removed person again gives them the new role, never the old
  /// one.
  static Future<void> invite(
    Session session,
    String email,
    PersonRole role,
  ) async {
    try {
      await _asAdmin(session, email, (tx, address, person, _) async {
        if (person == null) {
          await create(session, tx, address, role);
        } else if (person.active) {
          throw PeopleException(reason: PeopleRefusal.alreadyInvited);
        } else {
          await PersonRow.db.updateRow(
            session,
            person.copyWith(role: role, active: true),
            transaction: tx,
          );
        }
      });
    } on DatabaseQueryException catch (error) {
      // Another admin invited the same address at the same time.
      if (error.code != '23505') rethrow;
      throw PeopleException(reason: PeopleRefusal.alreadyInvited);
    }
  }

  /// Gives the active person with [email] another [role], from their next call.
  static Future<void> changeRole(
    Session session,
    String email,
    PersonRole role,
  ) => _asAdmin(session, email, (tx, _, person, admins) async {
    final target = _activePerson(person);
    if (role != PersonRole.admin) _keepAnAdmin(target, admins);
    await PersonRow.db.updateRow(
      session,
      target.copyWith(role: role),
      transaction: tx,
    );
  });

  /// Ends the access of the active person with [email]: their role, every team
  /// role, every saved view, every session and any unused code.
  ///
  /// The person stays locked until all of that commits. [setTeamRole] and a
  /// change of saved views take the same lock and check that they are still
  /// active, or a role or view could outlive the removal.
  static Future<void> remove(Session session, String email) =>
      _asAdmin(session, email, (tx, address, person, admins) async {
        final target = _activePerson(person);
        _keepAnAdmin(target, admins);
        await PersonRow.db.updateRow(
          session,
          target.copyWith(active: false),
          transaction: tx,
        );
        for (final table in ['team_member', 'incident_view']) {
          await session.db.unsafeExecute(
            'DELETE FROM $table WHERE person_id=@person::uuid',
            parameters: QueryParameters.named({'person': target.id!.uuid}),
            transaction: tx,
          );
        }
        await EmailAccountOtpLoginRequest.db.deleteWhere(
          session,
          where: (t) => t.email.equals(address),
          transaction: tx,
        );
        await AuthServices.instance.tokenManager.revokeAllTokens(
          session,
          authUserId: target.authUserId,
          transaction: tx,
        );
      });

  /// Gives the active person with [email] the [role] `viewer` or `operator` in
  /// the team with [key], or takes theirs away when it is `remove`.
  ///
  /// The last edit wins, and repeating one succeeds. It takes the same locks as
  /// [remove], so it either ends with the removal or is refused after it.
  static Future<void> setTeamRole(
    Session session,
    String key,
    String email,
    String role,
  ) => _asAdmin(session, email, (tx, _, person, _) async {
    final team = {'key': Teams.checkedKey(key)};
    if (role != 'viewer' && role != 'operator' && role != 'remove') {
      throw TeamException(reason: TeamRefusal.invalidRole);
    }
    // No lock on the team: it cannot disappear, and an opening incident would
    // wait for one.
    final found = await session.db.unsafeQuery(
      'SELECT 1 FROM team WHERE key=@key',
      parameters: QueryParameters.named(team),
      transaction: tx,
    );
    if (found.isEmpty) throw Teams.unknown;
    final target = _activePerson(person);
    await session.db.unsafeExecute(
      role == 'remove'
          ? 'DELETE FROM team_member '
                'WHERE person_id=@person::uuid AND team_id=@key'
          : 'INSERT INTO team_member (person_id,team_id,role) '
                'VALUES (@person::uuid,@key,@role) '
                'ON CONFLICT (person_id,team_id) DO UPDATE '
                'SET role=excluded.role',
      parameters: QueryParameters.named({
        ...team,
        'person': target.id!.uuid,
        if (role != 'remove') 'role': role,
      }),
      transaction: tx,
    );
  });

  /// Adds a person who can sign in with [address] and has no password.
  static Future<PersonRow> create(
    Session session,
    Transaction tx,
    String address,
    PersonRole role,
  ) async {
    final user = await AuthServices.instance.authUsers.create(
      session,
      transaction: tx,
    );
    await AuthServices.instance.emailIdp.admin.createEmailAuthentication(
      session,
      authUserId: user.id,
      email: address,
      password: null,
      transaction: tx,
    );
    return PersonRow.db.insertRow(
      session,
      PersonRow(authUserId: user.id, email: address, role: role, active: true),
      transaction: tx,
    );
  }

  /// Runs [change] in one transaction for an admin caller, with the locked
  /// person who has [email], if any, and every locked active admin.
  static Future<void> _asAdmin(
    Session session,
    String email,
    Future<void> Function(
      Transaction tx,
      String address,
      PersonRow? person,
      List<PersonRow> admins,
    )
    change,
  ) => session.db.transaction((tx) async {
    // Checked before the lock, so people without authority never wait for it
    // while they hold a database connection.
    final actor = await requireAdmin(session, transaction: tx);
    final address = signInAddress(email);
    if (address == null) {
      throw PeopleException(reason: PeopleRefusal.invalidEmail);
    }
    // All admins, in one order. Two admins who each step down change different
    // rows, so locking only those rows would let both leave.
    final locked = await PersonRow.db.find(
      session,
      where: (t) =>
          (t.active.equals(true) & t.role.equals(PersonRole.admin)) |
          t.email.equals(address),
      orderBy: (t) => t.id,
      transaction: tx,
      lockMode: LockMode.forUpdate,
    );
    final admins = [
      for (final person in locked)
        if (person.active && person.role == PersonRole.admin) person,
    ];
    if (!admins.any((admin) => admin.id == actor.id)) {
      throw PeopleException(reason: PeopleRefusal.notAdmin);
    }
    final person = locked.where((person) => person.email == address);
    await change(tx, address, person.firstOrNull, admins);
  });

  static PersonRow _activePerson(PersonRow? person) =>
      person != null && person.active
      ? person
      : throw PeopleException(reason: PeopleRefusal.notFound);

  static void _keepAnAdmin(PersonRow leaving, List<PersonRow> admins) {
    if (admins.every((admin) => admin.id == leaving.id)) {
      throw PeopleException(reason: PeopleRefusal.lastAdmin);
    }
  }
}
