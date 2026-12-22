/* AUTOMATICALLY GENERATED CODE DO NOT MODIFY */
/*   To generate run: "serverpod generate"    */

// ignore_for_file: implementation_imports
// ignore_for_file: library_private_types_in_public_api
// ignore_for_file: non_constant_identifier_names
// ignore_for_file: public_member_api_docs
// ignore_for_file: type_literal_in_constant_pattern
// ignore_for_file: use_super_parameters
// ignore_for_file: invalid_use_of_internal_member

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'dart:async' as _ida;
import 'package:serverpod/serverpod.dart' as _is;

/// The single record of who may claim the first admin, and whether it is done.
abstract class FirstAdminSetupRow
    implements _is.TableRow<int?>, _is.ProtocolSerialization {
  FirstAdminSetupRow._({
    this.id,
    required this.slot,
    required this.tokenDigest,
    this.pendingEmail,
    this.pendingRequestId,
    required this.claimed,
  });

  factory FirstAdminSetupRow({
    int? id,
    required int slot,
    required String tokenDigest,
    String? pendingEmail,
    _is.UuidValue? pendingRequestId,
    required bool claimed,
  }) = _FirstAdminSetupRowImpl;

  factory FirstAdminSetupRow.fromJson(Map<String, dynamic> jsonSerialization) {
    return FirstAdminSetupRow(
      id: jsonSerialization['id'] as int?,
      slot: jsonSerialization['slot'] as int,
      tokenDigest: jsonSerialization['tokenDigest'] as String,
      pendingEmail: jsonSerialization['pendingEmail'] as String?,
      pendingRequestId: jsonSerialization['pendingRequestId'] == null
          ? null
          : _is.UuidValueJsonExtension.fromJson(
              jsonSerialization['pendingRequestId'],
            ),
      claimed: _is.BoolJsonExtension.fromJson(jsonSerialization['claimed']),
    );
  }

  static final t = FirstAdminSetupRowTable();

  static const db = FirstAdminSetupRowRepository._();

  @override
  int? id;

  /// Always 0, so the table can hold only one row.
  int slot;

  /// SHA-256 of the installer token. The token itself is never stored.
  String tokenDigest;

  /// The address the token holder asked a code for.
  String? pendingEmail;

  /// The module request that sent that code.
  _is.UuidValue? pendingRequestId;

  /// Never becomes false again.
  bool claimed;

  @override
  _is.Table<int?> get table => t;

  /// Returns a shallow copy of this [FirstAdminSetupRow]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  FirstAdminSetupRow copyWith({
    int? id,
    int? slot,
    String? tokenDigest,
    String? pendingEmail,
    _is.UuidValue? pendingRequestId = const _is.$UndefinedUuidValue(),
    bool? claimed,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'FirstAdminSetupRow',
      if (id != null) 'id': id,
      'slot': slot,
      'tokenDigest': tokenDigest,
      if (pendingEmail != null) 'pendingEmail': pendingEmail,
      if (pendingRequestId != null)
        'pendingRequestId': pendingRequestId?.toJson(),
      'claimed': claimed,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {};
  }

  static FirstAdminSetupRowInclude include() {
    return FirstAdminSetupRowInclude._();
  }

  static FirstAdminSetupRowIncludeList includeList({
    _is.WhereExpressionBuilder<FirstAdminSetupRowTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<FirstAdminSetupRowTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminSetupRowTable>? orderByList,
    FirstAdminSetupRowInclude? include,
  }) {
    return FirstAdminSetupRowIncludeList._(
      where: where,
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(FirstAdminSetupRow.t),
      orderByList: orderByList?.call(FirstAdminSetupRow.t),
      include: include,
    );
  }

  @override
  String toString() {
    return _is.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _FirstAdminSetupRowImpl extends FirstAdminSetupRow {
  _FirstAdminSetupRowImpl({
    int? id,
    required int slot,
    required String tokenDigest,
    String? pendingEmail,
    _is.UuidValue? pendingRequestId,
    required bool claimed,
  }) : super._(
         id: id,
         slot: slot,
         tokenDigest: tokenDigest,
         pendingEmail: pendingEmail,
         pendingRequestId: pendingRequestId,
         claimed: claimed,
       );

  /// Returns a shallow copy of this [FirstAdminSetupRow]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  @override
  FirstAdminSetupRow copyWith({
    Object? id = _Undefined,
    int? slot,
    String? tokenDigest,
    Object? pendingEmail = _Undefined,
    _is.UuidValue? pendingRequestId = const _is.$UndefinedUuidValue(),
    bool? claimed,
  }) {
    return FirstAdminSetupRow(
      id: id is int? ? id : this.id,
      slot: slot ?? this.slot,
      tokenDigest: tokenDigest ?? this.tokenDigest,
      pendingEmail: pendingEmail is String? ? pendingEmail : this.pendingEmail,
      pendingRequestId: pendingRequestId is _is.UndefinedSentinel
          ? this.pendingRequestId
          : pendingRequestId,
      claimed: claimed ?? this.claimed,
    );
  }
}

class FirstAdminSetupRowUpdateTable
    extends _is.UpdateTable<FirstAdminSetupRowTable> {
  FirstAdminSetupRowUpdateTable(super.table);

  _is.ColumnValue<int, int> slot(int value) => _is.ColumnValue(
    table.slot,
    value,
  );

  _is.ColumnValue<String, String> tokenDigest(String value) => _is.ColumnValue(
    table.tokenDigest,
    value,
  );

  _is.ColumnValue<String, String> pendingEmail(String? value) =>
      _is.ColumnValue(
        table.pendingEmail,
        value,
      );

  _is.ColumnValue<_is.UuidValue, _is.UuidValue> pendingRequestId(
    _is.UuidValue? value,
  ) => _is.ColumnValue(
    table.pendingRequestId,
    value,
  );

  _is.ColumnValue<bool, bool> claimed(bool value) => _is.ColumnValue(
    table.claimed,
    value,
  );
}

class FirstAdminSetupRowTable extends _is.Table<int?> {
  FirstAdminSetupRowTable({super.tableRelation})
    : super(tableName: 'first_admin_setup') {
    updateTable = FirstAdminSetupRowUpdateTable(this);
    slot = _is.ColumnInt(
      'slot',
      this,
    );
    tokenDigest = _is.ColumnString(
      'tokenDigest',
      this,
    );
    pendingEmail = _is.ColumnString(
      'pendingEmail',
      this,
    );
    pendingRequestId = _is.ColumnUuid(
      'pendingRequestId',
      this,
    );
    claimed = _is.ColumnBool(
      'claimed',
      this,
    );
  }

  late final FirstAdminSetupRowUpdateTable updateTable;

  /// Always 0, so the table can hold only one row.
  late final _is.ColumnInt slot;

  /// SHA-256 of the installer token. The token itself is never stored.
  late final _is.ColumnString tokenDigest;

  /// The address the token holder asked a code for.
  late final _is.ColumnString pendingEmail;

  /// The module request that sent that code.
  late final _is.ColumnUuid pendingRequestId;

  /// Never becomes false again.
  late final _is.ColumnBool claimed;

  @override
  List<_is.Column> get columns => [
    id,
    slot,
    tokenDigest,
    pendingEmail,
    pendingRequestId,
    claimed,
  ];
}

class FirstAdminSetupRowInclude extends _is.IncludeObject {
  FirstAdminSetupRowInclude._();

  @override
  Map<String, _is.Include?> get includes => {};

  @override
  _is.Table<int?> get table => FirstAdminSetupRow.t;
}

class FirstAdminSetupRowIncludeList extends _is.IncludeList {
  FirstAdminSetupRowIncludeList._({
    _is.WhereExpressionBuilder<FirstAdminSetupRowTable>? where,
    super.limit,
    super.offset,
    super.orderBy,
    super.orderByList,
    super.include,
  }) {
    super.where = where?.call(FirstAdminSetupRow.t);
  }

  @override
  Map<String, _is.Include?> get includes => include?.includes ?? {};

  @override
  _is.Table<int?> get table => FirstAdminSetupRow.t;
}

class FirstAdminSetupRowRepository {
  const FirstAdminSetupRowRepository._();

  /// Returns a list of [FirstAdminSetupRow]s matching the given query parameters.
  ///
  /// Use [where] to specify which items to include in the return value.
  /// If none is specified, all items will be returned.
  ///
  /// To specify the order of the items use [orderBy] or [orderByList]
  /// when sorting by multiple columns.
  ///
  /// The maximum number of items can be set by [limit]. If no limit is set,
  /// all items matching the query will be returned.
  ///
  /// [offset] defines how many items to skip, after which [limit] (or all)
  /// items are read from the database.
  ///
  /// ```dart
  /// var persons = await Persons.db.find(
  ///   session,
  ///   where: (t) => t.lastName.equals('Jones'),
  ///   orderBy: (t) => t.firstName,
  ///   limit: 100,
  /// );
  /// ```
  Future<List<FirstAdminSetupRow>> find(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<FirstAdminSetupRowTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<FirstAdminSetupRowTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminSetupRowTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.find<FirstAdminSetupRow>(
      where: where?.call(FirstAdminSetupRow.t),
      orderBy: orderBy?.call(FirstAdminSetupRow.t),
      orderByList: orderByList?.call(FirstAdminSetupRow.t),
      limit: limit,
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Emits [FirstAdminSetupRow]s matching the given query parameters every time the
  /// source tables are modified.
  ///
  /// Use [where] to specify which items to include in the return value.
  /// If none is specified, all items will be returned.
  ///
  /// To specify the order of the items use [orderBy] or [orderByList]
  /// when sorting by multiple columns.
  ///
  /// The maximum number of items can be set by [limit]. If no limit is set,
  /// all items matching the query will be returned.
  ///
  /// [offset] defines how many items to skip, after which [limit] (or all)
  /// items are read from the database.
  ///
  /// Use [throttle] to specify the minimum interval between queries. It can
  /// also be set to `null`, in which case the stream will only be throttled
  /// when its subscription is paused.
  ///
  /// Source tables are collected from the queried table, [where], [orderBy],
  /// [orderByList], and the [include] graph. [alsoTriggerOnTables] is added
  /// to that set. Pass [Table] instances such as `FirstAdminSetupRow.t`.
  ///
  /// Raw [Expression] SQL is not inspected. Tables referenced only in raw
  /// SQL must be passed via [alsoTriggerOnTables].
  ///
  /// The stream always reads committed state and never joins an ambient
  /// [Transaction]. Emissions for a write fire after that write commits.
  ///
  /// Currently only supported on SQLite. Calling this method on PostgreSQL
  /// throws an [UnsupportedError].
  ///
  /// ```dart
  /// var subscription = Persons.db.watch(
  ///   session,
  ///   where: (t) => t.lastName.equals('Jones'),
  ///   orderBy: (t) => t.firstName,
  ///   limit: 100,
  /// ).listen((persons) {
  ///   // Handle the latest matching rows.
  /// });
  /// ```
  _ida.Stream<List<FirstAdminSetupRow>> watch(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<FirstAdminSetupRowTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<FirstAdminSetupRowTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminSetupRowTable>? orderByList,
    Duration? throttle = const Duration(milliseconds: 30),
    Iterable<_is.Table>? alsoTriggerOnTables,
  }) {
    return session.db.watch<FirstAdminSetupRow>(
      where: where?.call(FirstAdminSetupRow.t),
      orderBy: orderBy?.call(FirstAdminSetupRow.t),
      orderByList: orderByList?.call(FirstAdminSetupRow.t),
      limit: limit,
      offset: offset,
      throttle: throttle,
      alsoTriggerOnTables: alsoTriggerOnTables,
    );
  }

  /// Returns the first matching [FirstAdminSetupRow] matching the given query parameters.
  ///
  /// Use [where] to specify which items to include in the return value.
  /// If none is specified, all items will be returned.
  ///
  /// To specify the order use [orderBy] or [orderByList]
  /// when sorting by multiple columns.
  ///
  /// [offset] defines how many items to skip, after which the next one will be picked.
  ///
  /// ```dart
  /// var youngestPerson = await Persons.db.findFirstRow(
  ///   session,
  ///   where: (t) => t.lastName.equals('Jones'),
  ///   orderBy: (t) => t.age,
  /// );
  /// ```
  Future<FirstAdminSetupRow?> findFirstRow(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<FirstAdminSetupRowTable>? where,
    int? offset,
    _is.OrderByBuilder<FirstAdminSetupRowTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminSetupRowTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findFirstRow<FirstAdminSetupRow>(
      where: where?.call(FirstAdminSetupRow.t),
      orderBy: orderBy?.call(FirstAdminSetupRow.t),
      orderByList: orderByList?.call(FirstAdminSetupRow.t),
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Finds a single [FirstAdminSetupRow] by its [id] or null if no such row exists.
  Future<FirstAdminSetupRow?> findById(
    _is.DatabaseSession session,
    int id, {
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findById<FirstAdminSetupRow>(
      id,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Inserts all [FirstAdminSetupRow]s in the list and returns the inserted rows.
  ///
  /// The returned [FirstAdminSetupRow]s will have their `id` fields set.
  ///
  /// This is an atomic operation, meaning that if one of the rows fails to
  /// insert, none of the rows will be inserted.
  ///
  /// If [ignoreConflicts] is set to `true`, rows that conflict with existing
  /// rows are silently skipped, and only the successfully inserted rows are
  /// returned.
  ///
  /// If [noReturn] is set to `true`, the inserted rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<FirstAdminSetupRow>> insert(
    _is.DatabaseSession session,
    List<FirstAdminSetupRow> rows, {
    _is.Transaction? transaction,
    bool ignoreConflicts = false,
    bool noReturn = false,
  }) async {
    return session.db.insert<FirstAdminSetupRow>(
      rows,
      transaction: transaction,
      ignoreConflicts: ignoreConflicts,
      noReturn: noReturn,
    );
  }

  /// Inserts a single [FirstAdminSetupRow] and returns the inserted row.
  ///
  /// The returned [FirstAdminSetupRow] will have its `id` field set.
  Future<FirstAdminSetupRow> insertRow(
    _is.DatabaseSession session,
    FirstAdminSetupRow row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.insertRow<FirstAdminSetupRow>(
      row,
      transaction: transaction,
    );
  }

  /// Upserts all [FirstAdminSetupRow]s in the list and returns the resulting rows.
  ///
  /// If a row conflicts on the given [conflictColumns], the existing row is
  /// updated with the new values. Otherwise, a new row is inserted.
  ///
  /// If [updateColumns] is provided, only those columns will be updated on
  /// conflict. If null, all non-conflict, non-id columns are updated.
  ///
  /// If [updateWhere] is provided, the update only applies to rows matching the
  /// given expression. Conflicting rows that don't match are skipped and not
  /// returned, so the resulting list may be shorter than [rows].
  ///
  /// The returned [FirstAdminSetupRow]s will have their `id` fields set.
  ///
  /// This is an atomic operation, meaning that if one of the rows fails,
  /// none of the rows will be affected.
  ///
  /// If [noReturn] is set to `true`, the resulting rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<FirstAdminSetupRow>> upsert(
    _is.DatabaseSession session,
    List<FirstAdminSetupRow> rows, {
    required _is.ColumnSelections<FirstAdminSetupRowTable> conflictColumns,
    _is.ColumnSelections<FirstAdminSetupRowTable>? updateColumns,
    _is.WhereExpressionBuilder<FirstAdminSetupRowTable>? updateWhere,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.upsert<FirstAdminSetupRow>(
      rows,
      conflictColumns: conflictColumns(FirstAdminSetupRow.t),
      updateColumns: updateColumns?.call(FirstAdminSetupRow.t),
      updateWhere: updateWhere?.call(FirstAdminSetupRow.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Upserts a single [FirstAdminSetupRow] and returns the resulting row.
  ///
  /// If the row conflicts on the given [conflictColumns], the existing row is
  /// updated. Otherwise, a new row is inserted.
  ///
  /// If [updateColumns] is provided, only those columns will be updated on
  /// conflict. If null, all non-conflict, non-id columns are updated.
  ///
  /// If [updateWhere] is provided, the update only applies when the existing
  /// row matches the expression. Returns `null` if no row was affected — for
  /// example when [updateWhere] does not match the conflicting row.
  ///
  /// The returned [FirstAdminSetupRow] will have its `id` field set.
  Future<FirstAdminSetupRow?> upsertRow(
    _is.DatabaseSession session,
    FirstAdminSetupRow row, {
    required _is.ColumnSelections<FirstAdminSetupRowTable> conflictColumns,
    _is.ColumnSelections<FirstAdminSetupRowTable>? updateColumns,
    _is.WhereExpressionBuilder<FirstAdminSetupRowTable>? updateWhere,
    _is.Transaction? transaction,
  }) async {
    return session.db.upsertRow<FirstAdminSetupRow>(
      row,
      conflictColumns: conflictColumns(FirstAdminSetupRow.t),
      updateColumns: updateColumns?.call(FirstAdminSetupRow.t),
      updateWhere: updateWhere?.call(FirstAdminSetupRow.t),
      transaction: transaction,
    );
  }

  /// Updates all [FirstAdminSetupRow]s in the list and returns the updated rows. If
  /// [columns] is provided, only those columns will be updated. Defaults to
  /// all columns.
  /// This is an atomic operation, meaning that if one of the rows fails to
  /// update, none of the rows will be updated.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<FirstAdminSetupRow>> update(
    _is.DatabaseSession session,
    List<FirstAdminSetupRow> rows, {
    _is.ColumnSelections<FirstAdminSetupRowTable>? columns,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.update<FirstAdminSetupRow>(
      rows,
      columns: columns?.call(FirstAdminSetupRow.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Updates a single [FirstAdminSetupRow]. The row needs to have its id set.
  /// Optionally, a list of [columns] can be provided to only update those
  /// columns. Defaults to all columns.
  Future<FirstAdminSetupRow> updateRow(
    _is.DatabaseSession session,
    FirstAdminSetupRow row, {
    _is.ColumnSelections<FirstAdminSetupRowTable>? columns,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateRow<FirstAdminSetupRow>(
      row,
      columns: columns?.call(FirstAdminSetupRow.t),
      transaction: transaction,
    );
  }

  /// Updates a single [FirstAdminSetupRow] by its [id] with the specified [columnValues].
  /// Returns the updated row or null if no row with the given id exists.
  Future<FirstAdminSetupRow?> updateById(
    _is.DatabaseSession session,
    int id, {
    required _is.ColumnValueListBuilder<FirstAdminSetupRowUpdateTable>
    columnValues,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateById<FirstAdminSetupRow>(
      id,
      columnValues: columnValues(FirstAdminSetupRow.t.updateTable),
      transaction: transaction,
    );
  }

  /// Updates all [FirstAdminSetupRow]s matching the [where] expression with the specified [columnValues].
  /// Returns the list of updated rows.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<FirstAdminSetupRow>> updateWhere(
    _is.DatabaseSession session, {
    required _is.ColumnValueListBuilder<FirstAdminSetupRowUpdateTable>
    columnValues,
    required _is.WhereExpressionBuilder<FirstAdminSetupRowTable> where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<FirstAdminSetupRowTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminSetupRowTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.updateWhere<FirstAdminSetupRow>(
      columnValues: columnValues(FirstAdminSetupRow.t.updateTable),
      where: where(FirstAdminSetupRow.t),
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(FirstAdminSetupRow.t),
      orderByList: orderByList?.call(FirstAdminSetupRow.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes all [FirstAdminSetupRow]s in the list and returns the deleted rows.
  ///
  /// To specify the order of the returned rows use [orderBy] or [orderByList]
  /// when sorting by multiple columns.
  ///
  /// This is an atomic operation, meaning that if one of the rows fail to
  /// be deleted, none of the rows will be deleted.
  ///
  /// If [noReturn] is set to `true`, the deleted rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<FirstAdminSetupRow>> delete(
    _is.DatabaseSession session,
    List<FirstAdminSetupRow> rows, {
    _is.OrderByBuilder<FirstAdminSetupRowTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminSetupRowTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.delete<FirstAdminSetupRow>(
      rows,
      orderBy: orderBy?.call(FirstAdminSetupRow.t),
      orderByList: orderByList?.call(FirstAdminSetupRow.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes a single [FirstAdminSetupRow].
  Future<FirstAdminSetupRow> deleteRow(
    _is.DatabaseSession session,
    FirstAdminSetupRow row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.deleteRow<FirstAdminSetupRow>(
      row,
      transaction: transaction,
    );
  }

  /// Deletes all rows matching the [where] expression.
  ///
  /// To specify the order of the returned rows use [orderBy] or [orderByList]
  /// when sorting by multiple columns.
  ///
  /// If [noReturn] is set to `true`, the deleted rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<FirstAdminSetupRow>> deleteWhere(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<FirstAdminSetupRowTable> where,
    _is.OrderByBuilder<FirstAdminSetupRowTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminSetupRowTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.deleteWhere<FirstAdminSetupRow>(
      where: where(FirstAdminSetupRow.t),
      orderBy: orderBy?.call(FirstAdminSetupRow.t),
      orderByList: orderByList?.call(FirstAdminSetupRow.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Counts the number of rows matching the [where] expression. If omitted,
  /// will return the count of all rows in the table.
  Future<int> count(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<FirstAdminSetupRowTable>? where,
    int? limit,
    _is.Transaction? transaction,
  }) async {
    return session.db.count<FirstAdminSetupRow>(
      where: where?.call(FirstAdminSetupRow.t),
      limit: limit,
      transaction: transaction,
    );
  }

  /// Acquires row-level locks on [FirstAdminSetupRow] rows matching the [where] expression.
  Future<void> lockRows(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<FirstAdminSetupRowTable> where,
    required _is.LockMode lockMode,
    required _is.Transaction transaction,
    _is.LockBehavior lockBehavior = _is.LockBehavior.wait,
  }) async {
    return session.db.lockRows<FirstAdminSetupRow>(
      where: where(FirstAdminSetupRow.t),
      lockMode: lockMode,
      lockBehavior: lockBehavior,
      transaction: transaction,
    );
  }
}
