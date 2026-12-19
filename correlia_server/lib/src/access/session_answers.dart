/// How a session change is answered over RPC.
library;

import 'dart:async';

import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import 'access_pipeline.dart';
import 'access_pools.dart';
import 'key_watch.dart';
import 'guarded_endpoints.dart';
import 'session_manager.dart';
import 'session_watch.dart';
import 'sign_in_runtime.dart';

/// The committed change of [result], or the exception that answers it.
/// A committed change that ended sessions has the session watch recheck
/// open streams.
SessionChange settleSessionChange(Session session, SessionChange result) {
  switch (result) {
    case SessionsEnded(:final ended):
      if (ended.isNotEmpty) {
        unawaited(SessionWatch.of(session.serverpod)?.recheck());
      }
      return result;
    case PersonInvited():
      return result;
    case SessionChangeRefused(refusal: SessionRefusal.signedOut):
      throw answerRefused(session, AccessAnswer.unauthorized);
    case SessionChangeRefused(refusal: SessionRefusal.forbidden):
      throw answerRefused(session, AccessAnswer.forbidden);
    case SessionChangeRefused(refusal: SessionRefusal.notFound):
      throw AccessInputException(code: 'not_found');
    case SessionChangeRefused(refusal: SessionRefusal.ownAccount):
      throw AccessInputException(code: 'own_account');
    case SessionChangeRefused(refusal: SessionRefusal.ownRole):
      throw AccessInputException(code: 'own_role');
    case SessionChangeRefused(refusal: SessionRefusal.personExists):
      throw AccessInputException(code: 'person_exists');
    case SessionChangeUnavailable():
      throw answerUnavailable(session);
  }
}

/// Runs one account read, the body of `people.list`, `sessions.listMine`
/// or `me.whoAmI`, on the account-read places: two at once and no queue, a
/// third refused at once with HTTP 503 and no body (D28). Without the
/// places (a test that builds the endpoints directly) it reads through
/// [session].
Future<List<List<Object?>>> accountRead(
  Session session,
  String sql, [
  Map<String, Object?> parameters = const {},
]) async {
  final pools = SignInRuntime.poolsOf(session.serverpod);
  if (pools == null) {
    final rows = await session.db.unsafeQuery(
      sql,
      parameters: QueryParameters.named(parameters),
    );
    return [for (final row in rows) row.toList()];
  }
  final read = pools.transact(PlaceKind.accountRead);
  switch (await read((tx) => tx.query(sql, parameters))) {
    case TxCommitted(:final value):
      return value;
    case TxRolledBack() || TxUnknown():
      throw answerUnavailable(session);
  }
}
