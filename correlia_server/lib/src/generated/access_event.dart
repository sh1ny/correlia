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

abstract class AccessEvent
    implements _is.TableRow<int?>, _is.ProtocolSerialization {
  AccessEvent._({
    this.id,
    required this.occurredAt,
    required this.kind,
    required this.actorRef,
    this.subjectPersonId,
    this.subjectSessionId,
    required this.eventCount,
    this.detail,
  });

  factory AccessEvent({
    int? id,
    required DateTime occurredAt,
    required String kind,
    required String actorRef,
    int? subjectPersonId,
    int? subjectSessionId,
    required int eventCount,
    String? detail,
  }) = _AccessEventImpl;

  factory AccessEvent.fromJson(Map<String, dynamic> jsonSerialization) {
    return AccessEvent(
      id: jsonSerialization['id'] as int?,
      occurredAt: _is.DateTimeJsonExtension.fromJson(
        jsonSerialization['occurredAt'],
      ),
      kind: jsonSerialization['kind'] as String,
      actorRef: jsonSerialization['actorRef'] as String,
      subjectPersonId: jsonSerialization['subjectPersonId'] as int?,
      subjectSessionId: jsonSerialization['subjectSessionId'] as int?,
      eventCount: jsonSerialization['eventCount'] as int,
      detail: jsonSerialization['detail'] as String?,
    );
  }

  static final t = AccessEventTable();

  static const db = AccessEventRepository._();

  @override
  int? id;

  DateTime occurredAt;

  String kind;

  String actorRef;

  int? subjectPersonId;

  int? subjectSessionId;

  int eventCount;

  String? detail;

  @override
  _is.Table<int?> get table => t;

  /// Returns a shallow copy of this [AccessEvent]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  AccessEvent copyWith({
    int? id,
    DateTime? occurredAt,
    String? kind,
    String? actorRef,
    int? subjectPersonId,
    int? subjectSessionId,
    int? eventCount,
    String? detail,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'AccessEvent',
      if (id != null) 'id': id,
      'occurredAt': occurredAt.toJson(),
      'kind': kind,
      'actorRef': actorRef,
      if (subjectPersonId != null) 'subjectPersonId': subjectPersonId,
      if (subjectSessionId != null) 'subjectSessionId': subjectSessionId,
      'eventCount': eventCount,
      if (detail != null) 'detail': detail,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {};
  }

  static AccessEventInclude include() {
    return AccessEventInclude._();
  }

  static AccessEventIncludeList includeList({
    _is.WhereExpressionBuilder<AccessEventTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessEventTable>? orderBy,
    _is.OrderByListBuilder<AccessEventTable>? orderByList,
    AccessEventInclude? include,
  }) {
    return AccessEventIncludeList._(
      where: where,
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(AccessEvent.t),
      orderByList: orderByList?.call(AccessEvent.t),
      include: include,
    );
  }

  @override
  String toString() {
    return _is.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _AccessEventImpl extends AccessEvent {
  _AccessEventImpl({
    int? id,
    required DateTime occurredAt,
    required String kind,
    required String actorRef,
    int? subjectPersonId,
    int? subjectSessionId,
    required int eventCount,
    String? detail,
  }) : super._(
         id: id,
         occurredAt: occurredAt,
         kind: kind,
         actorRef: actorRef,
         subjectPersonId: subjectPersonId,
         subjectSessionId: subjectSessionId,
         eventCount: eventCount,
         detail: detail,
       );

  /// Returns a shallow copy of this [AccessEvent]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  @override
  AccessEvent copyWith({
    Object? id = _Undefined,
    DateTime? occurredAt,
    String? kind,
    String? actorRef,
    Object? subjectPersonId = _Undefined,
    Object? subjectSessionId = _Undefined,
    int? eventCount,
    Object? detail = _Undefined,
  }) {
    return AccessEvent(
      id: id is int? ? id : this.id,
      occurredAt: occurredAt ?? this.occurredAt,
      kind: kind ?? this.kind,
      actorRef: actorRef ?? this.actorRef,
      subjectPersonId: subjectPersonId is int?
          ? subjectPersonId
          : this.subjectPersonId,
      subjectSessionId: subjectSessionId is int?
          ? subjectSessionId
          : this.subjectSessionId,
      eventCount: eventCount ?? this.eventCount,
      detail: detail is String? ? detail : this.detail,
    );
  }
}

class AccessEventUpdateTable extends _is.UpdateTable<AccessEventTable> {
  AccessEventUpdateTable(super.table);

  _is.ColumnValue<DateTime, DateTime> occurredAt(DateTime value) =>
      _is.ColumnValue(
        table.occurredAt,
        value,
      );

  _is.ColumnValue<String, String> kind(String value) => _is.ColumnValue(
    table.kind,
    value,
  );

  _is.ColumnValue<String, String> actorRef(String value) => _is.ColumnValue(
    table.actorRef,
    value,
  );

  _is.ColumnValue<int, int> subjectPersonId(int? value) => _is.ColumnValue(
    table.subjectPersonId,
    value,
  );

  _is.ColumnValue<int, int> subjectSessionId(int? value) => _is.ColumnValue(
    table.subjectSessionId,
    value,
  );

  _is.ColumnValue<int, int> eventCount(int value) => _is.ColumnValue(
    table.eventCount,
    value,
  );

  _is.ColumnValue<String, String> detail(String? value) => _is.ColumnValue(
    table.detail,
    value,
  );
}

class AccessEventTable extends _is.Table<int?> {
  AccessEventTable({super.tableRelation}) : super(tableName: 'access_event') {
    updateTable = AccessEventUpdateTable(this);
    occurredAt = _is.ColumnDateTime(
      'occurredAt',
      this,
    );
    kind = _is.ColumnString(
      'kind',
      this,
    );
    actorRef = _is.ColumnString(
      'actorRef',
      this,
    );
    subjectPersonId = _is.ColumnInt(
      'subjectPersonId',
      this,
    );
    subjectSessionId = _is.ColumnInt(
      'subjectSessionId',
      this,
    );
    eventCount = _is.ColumnInt(
      'eventCount',
      this,
    );
    detail = _is.ColumnString(
      'detail',
      this,
    );
  }

  late final AccessEventUpdateTable updateTable;

  late final _is.ColumnDateTime occurredAt;

  late final _is.ColumnString kind;

  late final _is.ColumnString actorRef;

  late final _is.ColumnInt subjectPersonId;

  late final _is.ColumnInt subjectSessionId;

  late final _is.ColumnInt eventCount;

  late final _is.ColumnString detail;

  @override
  List<_is.Column> get columns => [
    id,
    occurredAt,
    kind,
    actorRef,
    subjectPersonId,
    subjectSessionId,
    eventCount,
    detail,
  ];
}

class AccessEventInclude extends _is.IncludeObject {
  AccessEventInclude._();

  @override
  Map<String, _is.Include?> get includes => {};

  @override
  _is.Table<int?> get table => AccessEvent.t;
}

class AccessEventIncludeList extends _is.IncludeList {
  AccessEventIncludeList._({
    _is.WhereExpressionBuilder<AccessEventTable>? where,
    super.limit,
    super.offset,
    super.orderBy,
    super.orderByList,
    super.include,
  }) {
    super.where = where?.call(AccessEvent.t);
  }

  @override
  Map<String, _is.Include?> get includes => include?.includes ?? {};

  @override
  _is.Table<int?> get table => AccessEvent.t;
}

class AccessEventRepository {
  const AccessEventRepository._();

  /// Returns a list of [AccessEvent]s matching the given query parameters.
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
  Future<List<AccessEvent>> find(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessEventTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessEventTable>? orderBy,
    _is.OrderByListBuilder<AccessEventTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.find<AccessEvent>(
      where: where?.call(AccessEvent.t),
      orderBy: orderBy?.call(AccessEvent.t),
      orderByList: orderByList?.call(AccessEvent.t),
      limit: limit,
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Emits [AccessEvent]s matching the given query parameters every time the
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
  /// to that set. Pass [Table] instances such as `AccessEvent.t`.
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
  _ida.Stream<List<AccessEvent>> watch(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessEventTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessEventTable>? orderBy,
    _is.OrderByListBuilder<AccessEventTable>? orderByList,
    Duration? throttle = const Duration(milliseconds: 30),
    Iterable<_is.Table>? alsoTriggerOnTables,
  }) {
    return session.db.watch<AccessEvent>(
      where: where?.call(AccessEvent.t),
      orderBy: orderBy?.call(AccessEvent.t),
      orderByList: orderByList?.call(AccessEvent.t),
      limit: limit,
      offset: offset,
      throttle: throttle,
      alsoTriggerOnTables: alsoTriggerOnTables,
    );
  }

  /// Returns the first matching [AccessEvent] matching the given query parameters.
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
  Future<AccessEvent?> findFirstRow(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessEventTable>? where,
    int? offset,
    _is.OrderByBuilder<AccessEventTable>? orderBy,
    _is.OrderByListBuilder<AccessEventTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findFirstRow<AccessEvent>(
      where: where?.call(AccessEvent.t),
      orderBy: orderBy?.call(AccessEvent.t),
      orderByList: orderByList?.call(AccessEvent.t),
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Finds a single [AccessEvent] by its [id] or null if no such row exists.
  Future<AccessEvent?> findById(
    _is.DatabaseSession session,
    int id, {
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findById<AccessEvent>(
      id,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Inserts all [AccessEvent]s in the list and returns the inserted rows.
  ///
  /// The returned [AccessEvent]s will have their `id` fields set.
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
  Future<List<AccessEvent>> insert(
    _is.DatabaseSession session,
    List<AccessEvent> rows, {
    _is.Transaction? transaction,
    bool ignoreConflicts = false,
    bool noReturn = false,
  }) async {
    return session.db.insert<AccessEvent>(
      rows,
      transaction: transaction,
      ignoreConflicts: ignoreConflicts,
      noReturn: noReturn,
    );
  }

  /// Inserts a single [AccessEvent] and returns the inserted row.
  ///
  /// The returned [AccessEvent] will have its `id` field set.
  Future<AccessEvent> insertRow(
    _is.DatabaseSession session,
    AccessEvent row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.insertRow<AccessEvent>(
      row,
      transaction: transaction,
    );
  }

  /// Upserts all [AccessEvent]s in the list and returns the resulting rows.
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
  /// The returned [AccessEvent]s will have their `id` fields set.
  ///
  /// This is an atomic operation, meaning that if one of the rows fails,
  /// none of the rows will be affected.
  ///
  /// If [noReturn] is set to `true`, the resulting rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<AccessEvent>> upsert(
    _is.DatabaseSession session,
    List<AccessEvent> rows, {
    required _is.ColumnSelections<AccessEventTable> conflictColumns,
    _is.ColumnSelections<AccessEventTable>? updateColumns,
    _is.WhereExpressionBuilder<AccessEventTable>? updateWhere,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.upsert<AccessEvent>(
      rows,
      conflictColumns: conflictColumns(AccessEvent.t),
      updateColumns: updateColumns?.call(AccessEvent.t),
      updateWhere: updateWhere?.call(AccessEvent.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Upserts a single [AccessEvent] and returns the resulting row.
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
  /// The returned [AccessEvent] will have its `id` field set.
  Future<AccessEvent?> upsertRow(
    _is.DatabaseSession session,
    AccessEvent row, {
    required _is.ColumnSelections<AccessEventTable> conflictColumns,
    _is.ColumnSelections<AccessEventTable>? updateColumns,
    _is.WhereExpressionBuilder<AccessEventTable>? updateWhere,
    _is.Transaction? transaction,
  }) async {
    return session.db.upsertRow<AccessEvent>(
      row,
      conflictColumns: conflictColumns(AccessEvent.t),
      updateColumns: updateColumns?.call(AccessEvent.t),
      updateWhere: updateWhere?.call(AccessEvent.t),
      transaction: transaction,
    );
  }

  /// Updates all [AccessEvent]s in the list and returns the updated rows. If
  /// [columns] is provided, only those columns will be updated. Defaults to
  /// all columns.
  /// This is an atomic operation, meaning that if one of the rows fails to
  /// update, none of the rows will be updated.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<AccessEvent>> update(
    _is.DatabaseSession session,
    List<AccessEvent> rows, {
    _is.ColumnSelections<AccessEventTable>? columns,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.update<AccessEvent>(
      rows,
      columns: columns?.call(AccessEvent.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Updates a single [AccessEvent]. The row needs to have its id set.
  /// Optionally, a list of [columns] can be provided to only update those
  /// columns. Defaults to all columns.
  Future<AccessEvent> updateRow(
    _is.DatabaseSession session,
    AccessEvent row, {
    _is.ColumnSelections<AccessEventTable>? columns,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateRow<AccessEvent>(
      row,
      columns: columns?.call(AccessEvent.t),
      transaction: transaction,
    );
  }

  /// Updates a single [AccessEvent] by its [id] with the specified [columnValues].
  /// Returns the updated row or null if no row with the given id exists.
  Future<AccessEvent?> updateById(
    _is.DatabaseSession session,
    int id, {
    required _is.ColumnValueListBuilder<AccessEventUpdateTable> columnValues,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateById<AccessEvent>(
      id,
      columnValues: columnValues(AccessEvent.t.updateTable),
      transaction: transaction,
    );
  }

  /// Updates all [AccessEvent]s matching the [where] expression with the specified [columnValues].
  /// Returns the list of updated rows.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<AccessEvent>> updateWhere(
    _is.DatabaseSession session, {
    required _is.ColumnValueListBuilder<AccessEventUpdateTable> columnValues,
    required _is.WhereExpressionBuilder<AccessEventTable> where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<AccessEventTable>? orderBy,
    _is.OrderByListBuilder<AccessEventTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.updateWhere<AccessEvent>(
      columnValues: columnValues(AccessEvent.t.updateTable),
      where: where(AccessEvent.t),
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(AccessEvent.t),
      orderByList: orderByList?.call(AccessEvent.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes all [AccessEvent]s in the list and returns the deleted rows.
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
  Future<List<AccessEvent>> delete(
    _is.DatabaseSession session,
    List<AccessEvent> rows, {
    _is.OrderByBuilder<AccessEventTable>? orderBy,
    _is.OrderByListBuilder<AccessEventTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.delete<AccessEvent>(
      rows,
      orderBy: orderBy?.call(AccessEvent.t),
      orderByList: orderByList?.call(AccessEvent.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes a single [AccessEvent].
  Future<AccessEvent> deleteRow(
    _is.DatabaseSession session,
    AccessEvent row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.deleteRow<AccessEvent>(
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
  Future<List<AccessEvent>> deleteWhere(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<AccessEventTable> where,
    _is.OrderByBuilder<AccessEventTable>? orderBy,
    _is.OrderByListBuilder<AccessEventTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.deleteWhere<AccessEvent>(
      where: where(AccessEvent.t),
      orderBy: orderBy?.call(AccessEvent.t),
      orderByList: orderByList?.call(AccessEvent.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Counts the number of rows matching the [where] expression. If omitted,
  /// will return the count of all rows in the table.
  Future<int> count(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<AccessEventTable>? where,
    int? limit,
    _is.Transaction? transaction,
  }) async {
    return session.db.count<AccessEvent>(
      where: where?.call(AccessEvent.t),
      limit: limit,
      transaction: transaction,
    );
  }

  /// Acquires row-level locks on [AccessEvent] rows matching the [where] expression.
  Future<void> lockRows(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<AccessEventTable> where,
    required _is.LockMode lockMode,
    required _is.Transaction transaction,
    _is.LockBehavior lockBehavior = _is.LockBehavior.wait,
  }) async {
    return session.db.lockRows<AccessEvent>(
      where: where(AccessEvent.t),
      lockMode: lockMode,
      lockBehavior: lockBehavior,
      transaction: transaction,
    );
  }
}
