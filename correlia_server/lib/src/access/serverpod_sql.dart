/// Runs the access SQL on a Serverpod database session.
library;

import 'package:serverpod/serverpod.dart';

import '../db/sql_tx.dart';
import 'key_watch.dart';

export '../db/sql_tx.dart' show ServerpodSqlTx;

/// A [Transact] that opens a fresh session from [open] for each
/// transaction. A failure after the body returned leaves the outcome
/// unknown (D28's commit rule).
Transact serverpodTransact(Future<Session> Function() open) =>
    <T>(Future<T> Function(SqlTx tx) body) async {
      final session = await open();
      var bodyDone = false;
      try {
        late T value;
        await session.db.transaction<void>((transaction) async {
          value = await body(ServerpodSqlTx(session, transaction));
          bodyDone = true;
        });
        return TxCommitted<T>(value);
      } on Object catch (error) {
        return bodyDone ? TxUnknown<T>(error) : TxRolledBack<T>(error);
      } finally {
        await session.close();
      }
    };

/// A [Transact] on [session]'s own database connection, which it neither
/// opens nor closes. A failure after the body returned leaves the outcome
/// unknown (D28's commit rule).
Transact sessionTransact(Session session) =>
    <T>(Future<T> Function(SqlTx tx) body) async {
      var bodyDone = false;
      try {
        late T value;
        await session.db.transaction<void>((transaction) async {
          value = await body(ServerpodSqlTx(session, transaction));
          bodyDone = true;
        });
        return TxCommitted<T>(value);
      } on Object catch (error) {
        return bodyDone ? TxUnknown<T>(error) : TxRolledBack<T>(error);
      }
    };
