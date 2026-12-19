/// Statements inside one database transaction, on Serverpod's pool or on a
/// connection Correlia owns.
library;

import 'dart:collection';

import 'package:serverpod/serverpod.dart';

/// Runs statements inside one database transaction.
abstract interface class SqlTx {
  /// Runs [sql] with named [parameters] (`@name`) and returns its rows,
  /// each a [SqlRow].
  Future<List<List<Object?>>> query(
    String sql, [
    Map<String, Object?> parameters,
  ]);
}

/// One result row with its column names.
final class SqlRow extends UnmodifiableListView<Object?> {
  /// A row of [values] in columns named [names].
  SqlRow(super.values, List<String> this.names) : _columns = null;

  /// A row of [values] whose by-name form is [columns].
  SqlRow.withColumns(super.values, Map<String, Object?> columns)
    : names = null,
      _columns = columns;

  /// The column names, in order, when known.
  final List<String>? names;
  final Map<String, Object?>? _columns;

  /// The row by column name; a later column wins over an earlier one of the
  /// same name.
  Map<String, Object?> toColumnMap() =>
      _columns ?? {for (var i = 0; i < length; i++) names![i]: this[i]};
}

/// The rows of one [SqlTx.query] by column name.
extension SqlRows on List<List<Object?>> {
  /// Each row as a map from column name to value.
  List<Map<String, Object?>> get columnMaps => [
    for (final row in this) (row as SqlRow).toColumnMap(),
  ];
}

/// [SqlTx] over one Serverpod transaction. Two of them are equal when they
/// share the transaction.
final class ServerpodSqlTx implements SqlTx {
  /// Statements of [transaction] on [session]; [timeoutInSeconds] is the
  /// driver's limit for each statement.
  ServerpodSqlTx(this.session, this.transaction, {this.timeoutInSeconds});

  /// The database session.
  final Session session;

  /// The open transaction.
  final Transaction transaction;

  /// The driver's limit for each statement, or Serverpod's default.
  final int? timeoutInSeconds;

  @override
  Future<List<List<Object?>>> query(
    String sql, [
    Map<String, Object?> parameters = const {},
  ]) async {
    final result = await session.db.unsafeQuery(
      sql,
      parameters: QueryParameters.named(parameters),
      transaction: transaction,
      timeoutInSeconds: timeoutInSeconds,
    );
    return [
      for (final row in result)
        SqlRow.withColumns(row.toList(), row.toColumnMap()),
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is ServerpodSqlTx && identical(other.transaction, transaction);

  @override
  int get hashCode => identityHashCode(transaction);
}
