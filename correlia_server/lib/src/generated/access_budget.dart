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

abstract class AccessBudget
    implements _is.TableRow<int?>, _is.ProtocolSerialization {
  AccessBudget._({
    this.id,
    required this.name,
    required this.windowStart,
    required this.used,
  });

  factory AccessBudget({
    int? id,
    required String name,
    required DateTime windowStart,
    required int used,
  }) = _AccessBudgetImpl;

  factory AccessBudget.fromJson(Map<String, dynamic> jsonSerialization) {
    return AccessBudget(
      id: jsonSerialization['id'] as int?,
      name: jsonSerialization['name'] as String,
      windowStart: _is.DateTimeJsonExtension.fromJson(
        jsonSerialization['windowStart'],
      ),
      used: jsonSerialization['used'] as int,
    );
  }

  static final t = AccessBudgetTable();

  static const db = AccessBudgetRepository._();

  @override
  int? id;

  String name;

  DateTime windowStart;

  int used;

  @override
  _is.Table<int?> get table => t;

  /// Returns a shallow copy of this [AccessBudget]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  AccessBudget copyWith({
    int? id,
    String? name,
    DateTime? windowStart,
    int? used,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'AccessBudget',
      if (id != null) 'id': id,
      'name': name,
      'windowStart': windowStart.toJson(),
      'used': used,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {};
  }

  static AccessBudgetInclude include() {
    return AccessBudgetInclude._();
  }

  static AccessBudgetIncludeList includeList({
    _is.WhereExpressionBuilder<AccessBudgetTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessBudgetTable>? orderBy,
    _is.OrderByListBuilder<AccessBudgetTable>? orderByList,
    AccessBudgetInclude? include,
  }) {
    return AccessBudgetIncludeList._(
      where: where,
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(AccessBudget.t),
      orderByList: orderByList?.call(AccessBudget.t),
      include: include,
    );
  }

  @override
  String toString() {
    return _is.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _AccessBudgetImpl extends AccessBudget {
  _AccessBudgetImpl({
    int? id,
    required String name,
    required DateTime windowStart,
    required int used,
  }) : super._(
         id: id,
         name: name,
         windowStart: windowStart,
         used: used,
       );

  /// Returns a shallow copy of this [AccessBudget]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  @override
  AccessBudget copyWith({
    Object? id = _Undefined,
    String? name,
    DateTime? windowStart,
    int? used,
  }) {
    return AccessBudget(
      id: id is int? ? id : this.id,
      name: name ?? this.name,
      windowStart: windowStart ?? this.windowStart,
      used: used ?? this.used,
    );
  }
}

class AccessBudgetUpdateTable extends _is.UpdateTable<AccessBudgetTable> {
  AccessBudgetUpdateTable(super.table);

  _is.ColumnValue<String, String> name(String value) => _is.ColumnValue(
    table.name,
    value,
  );

  _is.ColumnValue<DateTime, DateTime> windowStart(DateTime value) =>
      _is.ColumnValue(
        table.windowStart,
        value,
      );

  _is.ColumnValue<int, int> used(int value) => _is.ColumnValue(
    table.used,
    value,
  );
}

class AccessBudgetTable extends _is.Table<int?> {
  AccessBudgetTable({super.tableRelation}) : super(tableName: 'access_budget') {
    updateTable = AccessBudgetUpdateTable(this);
    name = _is.ColumnString(
      'name',
      this,
    );
    windowStart = _is.ColumnDateTime(
      'windowStart',
      this,
    );
    used = _is.ColumnInt(
      'used',
      this,
    );
  }

  late final AccessBudgetUpdateTable updateTable;

  late final _is.ColumnString name;

  late final _is.ColumnDateTime windowStart;

  late final _is.ColumnInt used;

  @override
  List<_is.Column> get columns => [
    id,
    name,
    windowStart,
    used,
  ];
}

class AccessBudgetInclude extends _is.IncludeObject {
  AccessBudgetInclude._();

  @override
  Map<String, _is.Include?> get includes => {};

  @override
  _is.Table<int?> get table => AccessBudget.t;
}

class AccessBudgetIncludeList extends _is.IncludeList {
  AccessBudgetIncludeList._({
    _is.WhereExpressionBuilder<AccessBudgetTable>? where,
    super.limit,
    super.offset,
    super.orderBy,
    super.orderByList,
    super.include,
  }) {
    super.where = where?.call(AccessBudget.t);
  }

  @override
  Map<String, _is.Include?> get includes => include?.includes ?? {};

  @override
  _is.Table<int?> get table => AccessBudget.t;
}

class AccessBudgetRepository {
  const AccessBudgetRepository._();

  /// Returns a list of [AccessBudget]s matching the given query parameters.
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
  Future<List<AccessBudget>> find(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessBudgetTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessBudgetTable>? orderBy,
    _is.OrderByListBuilder<AccessBudgetTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.find<AccessBudget>(
      where: where?.call(AccessBudget.t),
      orderBy: orderBy?.call(AccessBudget.t),
      orderByList: orderByList?.call(AccessBudget.t),
      limit: limit,
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Emits [AccessBudget]s matching the given query parameters every time the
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
  /// to that set. Pass [Table] instances such as `AccessBudget.t`.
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
  _ida.Stream<List<AccessBudget>> watch(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessBudgetTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessBudgetTable>? orderBy,
    _is.OrderByListBuilder<AccessBudgetTable>? orderByList,
    Duration? throttle = const Duration(milliseconds: 30),
    Iterable<_is.Table>? alsoTriggerOnTables,
  }) {
    return session.db.watch<AccessBudget>(
      where: where?.call(AccessBudget.t),
      orderBy: orderBy?.call(AccessBudget.t),
      orderByList: orderByList?.call(AccessBudget.t),
      limit: limit,
      offset: offset,
      throttle: throttle,
      alsoTriggerOnTables: alsoTriggerOnTables,
    );
  }

  /// Returns the first matching [AccessBudget] matching the given query parameters.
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
  Future<AccessBudget?> findFirstRow(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessBudgetTable>? where,
    int? offset,
    _is.OrderByBuilder<AccessBudgetTable>? orderBy,
    _is.OrderByListBuilder<AccessBudgetTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findFirstRow<AccessBudget>(
      where: where?.call(AccessBudget.t),
      orderBy: orderBy?.call(AccessBudget.t),
      orderByList: orderByList?.call(AccessBudget.t),
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Finds a single [AccessBudget] by its [id] or null if no such row exists.
  Future<AccessBudget?> findById(
    _is.DatabaseSession session,
    int id, {
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findById<AccessBudget>(
      id,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Inserts all [AccessBudget]s in the list and returns the inserted rows.
  ///
  /// The returned [AccessBudget]s will have their `id` fields set.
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
  Future<List<AccessBudget>> insert(
    _is.DatabaseSession session,
    List<AccessBudget> rows, {
    _is.Transaction? transaction,
    bool ignoreConflicts = false,
    bool noReturn = false,
  }) async {
    return session.db.insert<AccessBudget>(
      rows,
      transaction: transaction,
      ignoreConflicts: ignoreConflicts,
      noReturn: noReturn,
    );
  }

  /// Inserts a single [AccessBudget] and returns the inserted row.
  ///
  /// The returned [AccessBudget] will have its `id` field set.
  Future<AccessBudget> insertRow(
    _is.DatabaseSession session,
    AccessBudget row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.insertRow<AccessBudget>(
      row,
      transaction: transaction,
    );
  }

  /// Upserts all [AccessBudget]s in the list and returns the resulting rows.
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
  /// The returned [AccessBudget]s will have their `id` fields set.
  ///
  /// This is an atomic operation, meaning that if one of the rows fails,
  /// none of the rows will be affected.
  ///
  /// If [noReturn] is set to `true`, the resulting rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<AccessBudget>> upsert(
    _is.DatabaseSession session,
    List<AccessBudget> rows, {
    required _is.ColumnSelections<AccessBudgetTable> conflictColumns,
    _is.ColumnSelections<AccessBudgetTable>? updateColumns,
    _is.WhereExpressionBuilder<AccessBudgetTable>? updateWhere,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.upsert<AccessBudget>(
      rows,
      conflictColumns: conflictColumns(AccessBudget.t),
      updateColumns: updateColumns?.call(AccessBudget.t),
      updateWhere: updateWhere?.call(AccessBudget.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Upserts a single [AccessBudget] and returns the resulting row.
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
  /// The returned [AccessBudget] will have its `id` field set.
  Future<AccessBudget?> upsertRow(
    _is.DatabaseSession session,
    AccessBudget row, {
    required _is.ColumnSelections<AccessBudgetTable> conflictColumns,
    _is.ColumnSelections<AccessBudgetTable>? updateColumns,
    _is.WhereExpressionBuilder<AccessBudgetTable>? updateWhere,
    _is.Transaction? transaction,
  }) async {
    return session.db.upsertRow<AccessBudget>(
      row,
      conflictColumns: conflictColumns(AccessBudget.t),
      updateColumns: updateColumns?.call(AccessBudget.t),
      updateWhere: updateWhere?.call(AccessBudget.t),
      transaction: transaction,
    );
  }

  /// Updates all [AccessBudget]s in the list and returns the updated rows. If
  /// [columns] is provided, only those columns will be updated. Defaults to
  /// all columns.
  /// This is an atomic operation, meaning that if one of the rows fails to
  /// update, none of the rows will be updated.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<AccessBudget>> update(
    _is.DatabaseSession session,
    List<AccessBudget> rows, {
    _is.ColumnSelections<AccessBudgetTable>? columns,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.update<AccessBudget>(
      rows,
      columns: columns?.call(AccessBudget.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Updates a single [AccessBudget]. The row needs to have its id set.
  /// Optionally, a list of [columns] can be provided to only update those
  /// columns. Defaults to all columns.
  Future<AccessBudget> updateRow(
    _is.DatabaseSession session,
    AccessBudget row, {
    _is.ColumnSelections<AccessBudgetTable>? columns,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateRow<AccessBudget>(
      row,
      columns: columns?.call(AccessBudget.t),
      transaction: transaction,
    );
  }

  /// Updates a single [AccessBudget] by its [id] with the specified [columnValues].
  /// Returns the updated row or null if no row with the given id exists.
  Future<AccessBudget?> updateById(
    _is.DatabaseSession session,
    int id, {
    required _is.ColumnValueListBuilder<AccessBudgetUpdateTable> columnValues,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateById<AccessBudget>(
      id,
      columnValues: columnValues(AccessBudget.t.updateTable),
      transaction: transaction,
    );
  }

  /// Updates all [AccessBudget]s matching the [where] expression with the specified [columnValues].
  /// Returns the list of updated rows.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<AccessBudget>> updateWhere(
    _is.DatabaseSession session, {
    required _is.ColumnValueListBuilder<AccessBudgetUpdateTable> columnValues,
    required _is.WhereExpressionBuilder<AccessBudgetTable> where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessBudgetTable>? orderBy,
    _is.OrderByListBuilder<AccessBudgetTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.updateWhere<AccessBudget>(
      columnValues: columnValues(AccessBudget.t.updateTable),
      where: where(AccessBudget.t),
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(AccessBudget.t),
      orderByList: orderByList?.call(AccessBudget.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes all [AccessBudget]s in the list and returns the deleted rows.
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
  Future<List<AccessBudget>> delete(
    _is.DatabaseSession session,
    List<AccessBudget> rows, {
    _is.OrderByBuilder<AccessBudgetTable>? orderBy,
    _is.OrderByListBuilder<AccessBudgetTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.delete<AccessBudget>(
      rows,
      orderBy: orderBy?.call(AccessBudget.t),
      orderByList: orderByList?.call(AccessBudget.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes a single [AccessBudget].
  Future<AccessBudget> deleteRow(
    _is.DatabaseSession session,
    AccessBudget row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.deleteRow<AccessBudget>(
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
  Future<List<AccessBudget>> deleteWhere(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<AccessBudgetTable> where,
    _is.OrderByBuilder<AccessBudgetTable>? orderBy,
    _is.OrderByListBuilder<AccessBudgetTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.deleteWhere<AccessBudget>(
      where: where(AccessBudget.t),
      orderBy: orderBy?.call(AccessBudget.t),
      orderByList: orderByList?.call(AccessBudget.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Counts the number of rows matching the [where] expression. If omitted,
  /// will return the count of all rows in the table.
  Future<int> count(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessBudgetTable>? where,
    int? limit,
    _is.Transaction? transaction,
  }) async {
    return session.db.count<AccessBudget>(
      where: where?.call(AccessBudget.t),
      limit: limit,
      transaction: transaction,
    );
  }

  /// Acquires row-level locks on [AccessBudget] rows matching the [where] expression.
  Future<void> lockRows(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<AccessBudgetTable> where,
    required _is.LockMode lockMode,
    required _is.Transaction transaction,
    _is.LockBehavior lockBehavior = _is.LockBehavior.wait,
  }) async {
    return session.db.lockRows<AccessBudget>(
      where: where(AccessBudget.t),
      lockMode: lockMode,
      lockBehavior: lockBehavior,
      transaction: transaction,
    );
  }
}
