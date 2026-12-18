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
import 'dart:typed_data' as _idt;
import 'package:serverpod/serverpod.dart' as _is;

abstract class AccessKeyCheck
    implements _is.TableRow<int?>, _is.ProtocolSerialization {
  AccessKeyCheck._({
    this.id,
    required this.slot,
    required this.checkHmac,
    required this.rotation,
    required this.consoleOrigin,
    required this.installationId,
  });

  factory AccessKeyCheck({
    int? id,
    required int slot,
    required _idt.ByteData checkHmac,
    required int rotation,
    required String consoleOrigin,
    required String installationId,
  }) = _AccessKeyCheckImpl;

  factory AccessKeyCheck.fromJson(Map<String, dynamic> jsonSerialization) {
    return AccessKeyCheck(
      id: jsonSerialization['id'] as int?,
      slot: jsonSerialization['slot'] as int,
      checkHmac: _is.ByteDataJsonExtension.fromJson(
        jsonSerialization['checkHmac'],
      ),
      rotation: jsonSerialization['rotation'] as int,
      consoleOrigin: jsonSerialization['consoleOrigin'] as String,
      installationId: jsonSerialization['installationId'] as String,
    );
  }

  static final t = AccessKeyCheckTable();

  static const db = AccessKeyCheckRepository._();

  @override
  int? id;

  int slot;

  _idt.ByteData checkHmac;

  int rotation;

  String consoleOrigin;

  String installationId;

  @override
  _is.Table<int?> get table => t;

  /// Returns a shallow copy of this [AccessKeyCheck]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  AccessKeyCheck copyWith({
    int? id,
    int? slot,
    _idt.ByteData? checkHmac,
    int? rotation,
    String? consoleOrigin,
    String? installationId,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'AccessKeyCheck',
      if (id != null) 'id': id,
      'slot': slot,
      'checkHmac': checkHmac.toJson(),
      'rotation': rotation,
      'consoleOrigin': consoleOrigin,
      'installationId': installationId,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {};
  }

  static AccessKeyCheckInclude include() {
    return AccessKeyCheckInclude._();
  }

  static AccessKeyCheckIncludeList includeList({
    _is.WhereExpressionBuilder<AccessKeyCheckTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessKeyCheckTable>? orderBy,
    _is.OrderByListBuilder<AccessKeyCheckTable>? orderByList,
    AccessKeyCheckInclude? include,
  }) {
    return AccessKeyCheckIncludeList._(
      where: where,
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(AccessKeyCheck.t),
      orderByList: orderByList?.call(AccessKeyCheck.t),
      include: include,
    );
  }

  @override
  String toString() {
    return _is.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _AccessKeyCheckImpl extends AccessKeyCheck {
  _AccessKeyCheckImpl({
    int? id,
    required int slot,
    required _idt.ByteData checkHmac,
    required int rotation,
    required String consoleOrigin,
    required String installationId,
  }) : super._(
         id: id,
         slot: slot,
         checkHmac: checkHmac,
         rotation: rotation,
         consoleOrigin: consoleOrigin,
         installationId: installationId,
       );

  /// Returns a shallow copy of this [AccessKeyCheck]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  @override
  AccessKeyCheck copyWith({
    Object? id = _Undefined,
    int? slot,
    _idt.ByteData? checkHmac,
    int? rotation,
    String? consoleOrigin,
    String? installationId,
  }) {
    return AccessKeyCheck(
      id: id is int? ? id : this.id,
      slot: slot ?? this.slot,
      checkHmac: checkHmac ?? this.checkHmac.clone(),
      rotation: rotation ?? this.rotation,
      consoleOrigin: consoleOrigin ?? this.consoleOrigin,
      installationId: installationId ?? this.installationId,
    );
  }
}

class AccessKeyCheckUpdateTable extends _is.UpdateTable<AccessKeyCheckTable> {
  AccessKeyCheckUpdateTable(super.table);

  _is.ColumnValue<int, int> slot(int value) => _is.ColumnValue(
    table.slot,
    value,
  );

  _is.ColumnValue<_idt.ByteData, _idt.ByteData> checkHmac(
    _idt.ByteData value,
  ) => _is.ColumnValue(
    table.checkHmac,
    value,
  );

  _is.ColumnValue<int, int> rotation(int value) => _is.ColumnValue(
    table.rotation,
    value,
  );

  _is.ColumnValue<String, String> consoleOrigin(String value) =>
      _is.ColumnValue(
        table.consoleOrigin,
        value,
      );

  _is.ColumnValue<String, String> installationId(String value) =>
      _is.ColumnValue(
        table.installationId,
        value,
      );
}

class AccessKeyCheckTable extends _is.Table<int?> {
  AccessKeyCheckTable({super.tableRelation})
    : super(tableName: 'access_key_check') {
    updateTable = AccessKeyCheckUpdateTable(this);
    slot = _is.ColumnInt(
      'slot',
      this,
    );
    checkHmac = _is.ColumnByteData(
      'checkHmac',
      this,
    );
    rotation = _is.ColumnInt(
      'rotation',
      this,
    );
    consoleOrigin = _is.ColumnString(
      'consoleOrigin',
      this,
    );
    installationId = _is.ColumnString(
      'installationId',
      this,
    );
  }

  late final AccessKeyCheckUpdateTable updateTable;

  late final _is.ColumnInt slot;

  late final _is.ColumnByteData checkHmac;

  late final _is.ColumnInt rotation;

  late final _is.ColumnString consoleOrigin;

  late final _is.ColumnString installationId;

  @override
  List<_is.Column> get columns => [
    id,
    slot,
    checkHmac,
    rotation,
    consoleOrigin,
    installationId,
  ];
}

class AccessKeyCheckInclude extends _is.IncludeObject {
  AccessKeyCheckInclude._();

  @override
  Map<String, _is.Include?> get includes => {};

  @override
  _is.Table<int?> get table => AccessKeyCheck.t;
}

class AccessKeyCheckIncludeList extends _is.IncludeList {
  AccessKeyCheckIncludeList._({
    _is.WhereExpressionBuilder<AccessKeyCheckTable>? where,
    super.limit,
    super.offset,
    super.orderBy,
    super.orderByList,
    super.include,
  }) {
    super.where = where?.call(AccessKeyCheck.t);
  }

  @override
  Map<String, _is.Include?> get includes => include?.includes ?? {};

  @override
  _is.Table<int?> get table => AccessKeyCheck.t;
}

class AccessKeyCheckRepository {
  const AccessKeyCheckRepository._();

  /// Returns a list of [AccessKeyCheck]s matching the given query parameters.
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
  Future<List<AccessKeyCheck>> find(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessKeyCheckTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessKeyCheckTable>? orderBy,
    _is.OrderByListBuilder<AccessKeyCheckTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.find<AccessKeyCheck>(
      where: where?.call(AccessKeyCheck.t),
      orderBy: orderBy?.call(AccessKeyCheck.t),
      orderByList: orderByList?.call(AccessKeyCheck.t),
      limit: limit,
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Emits [AccessKeyCheck]s matching the given query parameters every time the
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
  /// to that set. Pass [Table] instances such as `AccessKeyCheck.t`.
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
  _ida.Stream<List<AccessKeyCheck>> watch(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessKeyCheckTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessKeyCheckTable>? orderBy,
    _is.OrderByListBuilder<AccessKeyCheckTable>? orderByList,
    Duration? throttle = const Duration(milliseconds: 30),
    Iterable<_is.Table>? alsoTriggerOnTables,
  }) {
    return session.db.watch<AccessKeyCheck>(
      where: where?.call(AccessKeyCheck.t),
      orderBy: orderBy?.call(AccessKeyCheck.t),
      orderByList: orderByList?.call(AccessKeyCheck.t),
      limit: limit,
      offset: offset,
      throttle: throttle,
      alsoTriggerOnTables: alsoTriggerOnTables,
    );
  }

  /// Returns the first matching [AccessKeyCheck] matching the given query parameters.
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
  Future<AccessKeyCheck?> findFirstRow(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessKeyCheckTable>? where,
    int? offset,
    _is.OrderByBuilder<AccessKeyCheckTable>? orderBy,
    _is.OrderByListBuilder<AccessKeyCheckTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findFirstRow<AccessKeyCheck>(
      where: where?.call(AccessKeyCheck.t),
      orderBy: orderBy?.call(AccessKeyCheck.t),
      orderByList: orderByList?.call(AccessKeyCheck.t),
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Finds a single [AccessKeyCheck] by its [id] or null if no such row exists.
  Future<AccessKeyCheck?> findById(
    _is.DatabaseSession session,
    int id, {
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findById<AccessKeyCheck>(
      id,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Inserts all [AccessKeyCheck]s in the list and returns the inserted rows.
  ///
  /// The returned [AccessKeyCheck]s will have their `id` fields set.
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
  Future<List<AccessKeyCheck>> insert(
    _is.DatabaseSession session,
    List<AccessKeyCheck> rows, {
    _is.Transaction? transaction,
    bool ignoreConflicts = false,
    bool noReturn = false,
  }) async {
    return session.db.insert<AccessKeyCheck>(
      rows,
      transaction: transaction,
      ignoreConflicts: ignoreConflicts,
      noReturn: noReturn,
    );
  }

  /// Inserts a single [AccessKeyCheck] and returns the inserted row.
  ///
  /// The returned [AccessKeyCheck] will have its `id` field set.
  Future<AccessKeyCheck> insertRow(
    _is.DatabaseSession session,
    AccessKeyCheck row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.insertRow<AccessKeyCheck>(
      row,
      transaction: transaction,
    );
  }

  /// Upserts all [AccessKeyCheck]s in the list and returns the resulting rows.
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
  /// The returned [AccessKeyCheck]s will have their `id` fields set.
  ///
  /// This is an atomic operation, meaning that if one of the rows fails,
  /// none of the rows will be affected.
  ///
  /// If [noReturn] is set to `true`, the resulting rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<AccessKeyCheck>> upsert(
    _is.DatabaseSession session,
    List<AccessKeyCheck> rows, {
    required _is.ColumnSelections<AccessKeyCheckTable> conflictColumns,
    _is.ColumnSelections<AccessKeyCheckTable>? updateColumns,
    _is.WhereExpressionBuilder<AccessKeyCheckTable>? updateWhere,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.upsert<AccessKeyCheck>(
      rows,
      conflictColumns: conflictColumns(AccessKeyCheck.t),
      updateColumns: updateColumns?.call(AccessKeyCheck.t),
      updateWhere: updateWhere?.call(AccessKeyCheck.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Upserts a single [AccessKeyCheck] and returns the resulting row.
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
  /// The returned [AccessKeyCheck] will have its `id` field set.
  Future<AccessKeyCheck?> upsertRow(
    _is.DatabaseSession session,
    AccessKeyCheck row, {
    required _is.ColumnSelections<AccessKeyCheckTable> conflictColumns,
    _is.ColumnSelections<AccessKeyCheckTable>? updateColumns,
    _is.WhereExpressionBuilder<AccessKeyCheckTable>? updateWhere,
    _is.Transaction? transaction,
  }) async {
    return session.db.upsertRow<AccessKeyCheck>(
      row,
      conflictColumns: conflictColumns(AccessKeyCheck.t),
      updateColumns: updateColumns?.call(AccessKeyCheck.t),
      updateWhere: updateWhere?.call(AccessKeyCheck.t),
      transaction: transaction,
    );
  }

  /// Updates all [AccessKeyCheck]s in the list and returns the updated rows. If
  /// [columns] is provided, only those columns will be updated. Defaults to
  /// all columns.
  /// This is an atomic operation, meaning that if one of the rows fails to
  /// update, none of the rows will be updated.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<AccessKeyCheck>> update(
    _is.DatabaseSession session,
    List<AccessKeyCheck> rows, {
    _is.ColumnSelections<AccessKeyCheckTable>? columns,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.update<AccessKeyCheck>(
      rows,
      columns: columns?.call(AccessKeyCheck.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Updates a single [AccessKeyCheck]. The row needs to have its id set.
  /// Optionally, a list of [columns] can be provided to only update those
  /// columns. Defaults to all columns.
  Future<AccessKeyCheck> updateRow(
    _is.DatabaseSession session,
    AccessKeyCheck row, {
    _is.ColumnSelections<AccessKeyCheckTable>? columns,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateRow<AccessKeyCheck>(
      row,
      columns: columns?.call(AccessKeyCheck.t),
      transaction: transaction,
    );
  }

  /// Updates a single [AccessKeyCheck] by its [id] with the specified [columnValues].
  /// Returns the updated row or null if no row with the given id exists.
  Future<AccessKeyCheck?> updateById(
    _is.DatabaseSession session,
    int id, {
    required _is.ColumnValueListBuilder<AccessKeyCheckUpdateTable> columnValues,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateById<AccessKeyCheck>(
      id,
      columnValues: columnValues(AccessKeyCheck.t.updateTable),
      transaction: transaction,
    );
  }

  /// Updates all [AccessKeyCheck]s matching the [where] expression with the specified [columnValues].
  /// Returns the list of updated rows.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<AccessKeyCheck>> updateWhere(
    _is.DatabaseSession session, {
    required _is.ColumnValueListBuilder<AccessKeyCheckUpdateTable> columnValues,
    required _is.WhereExpressionBuilder<AccessKeyCheckTable> where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessKeyCheckTable>? orderBy,
    _is.OrderByListBuilder<AccessKeyCheckTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.updateWhere<AccessKeyCheck>(
      columnValues: columnValues(AccessKeyCheck.t.updateTable),
      where: where(AccessKeyCheck.t),
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(AccessKeyCheck.t),
      orderByList: orderByList?.call(AccessKeyCheck.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes all [AccessKeyCheck]s in the list and returns the deleted rows.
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
  Future<List<AccessKeyCheck>> delete(
    _is.DatabaseSession session,
    List<AccessKeyCheck> rows, {
    _is.OrderByBuilder<AccessKeyCheckTable>? orderBy,
    _is.OrderByListBuilder<AccessKeyCheckTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.delete<AccessKeyCheck>(
      rows,
      orderBy: orderBy?.call(AccessKeyCheck.t),
      orderByList: orderByList?.call(AccessKeyCheck.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes a single [AccessKeyCheck].
  Future<AccessKeyCheck> deleteRow(
    _is.DatabaseSession session,
    AccessKeyCheck row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.deleteRow<AccessKeyCheck>(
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
  Future<List<AccessKeyCheck>> deleteWhere(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<AccessKeyCheckTable> where,
    _is.OrderByBuilder<AccessKeyCheckTable>? orderBy,
    _is.OrderByListBuilder<AccessKeyCheckTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.deleteWhere<AccessKeyCheck>(
      where: where(AccessKeyCheck.t),
      orderBy: orderBy?.call(AccessKeyCheck.t),
      orderByList: orderByList?.call(AccessKeyCheck.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Counts the number of rows matching the [where] expression. If omitted,
  /// will return the count of all rows in the table.
  Future<int> count(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessKeyCheckTable>? where,
    int? limit,
    _is.Transaction? transaction,
  }) async {
    return session.db.count<AccessKeyCheck>(
      where: where?.call(AccessKeyCheck.t),
      limit: limit,
      transaction: transaction,
    );
  }

  /// Acquires row-level locks on [AccessKeyCheck] rows matching the [where] expression.
  Future<void> lockRows(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<AccessKeyCheckTable> where,
    required _is.LockMode lockMode,
    required _is.Transaction transaction,
    _is.LockBehavior lockBehavior = _is.LockBehavior.wait,
  }) async {
    return session.db.lockRows<AccessKeyCheck>(
      where: where(AccessKeyCheck.t),
      lockMode: lockMode,
      lockBehavior: lockBehavior,
      transaction: transaction,
    );
  }
}
