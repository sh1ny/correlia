/// Runs the access SQL on a Serverpod database session.
library;

import 'package:serverpod/serverpod.dart';

import 'key_check.dart';
import 'key_watch.dart';

/// [SqlTx] over one Serverpod transaction.
final class ServerpodSqlTx implements SqlTx {
  /// Statements of [transaction] on [session].
  ServerpodSqlTx(this.session, this.transaction);

  /// The database session.
  final Session session;

  /// The open transaction.
  final Transaction transaction;

  @override
  Future<List<List<Object?>>> query(
    String sql, [
    Map<String, Object?> parameters = const {},
  ]) async {
    final result = await session.db.unsafeQuery(
      sql,
      parameters: QueryParameters.named(parameters),
      transaction: transaction,
    );
    return [for (final row in result) row.toList()];
  }
}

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
