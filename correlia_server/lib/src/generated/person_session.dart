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

abstract class PersonSession
    implements _is.TableRow<int?>, _is.ProtocolSerialization {
  PersonSession._({
    this.id,
    required this.personId,
    required this.tokenDigest,
    required this.handle,
    required this.createdAt,
    required this.lastUsedAt,
    this.endedAt,
    this.endReason,
    required this.browser,
  });

  factory PersonSession({
    int? id,
    required int personId,
    required _idt.ByteData tokenDigest,
    required _idt.ByteData handle,
    required DateTime createdAt,
    required DateTime lastUsedAt,
    DateTime? endedAt,
    String? endReason,
    required String browser,
  }) = _PersonSessionImpl;

  factory PersonSession.fromJson(Map<String, dynamic> jsonSerialization) {
    return PersonSession(
      id: jsonSerialization['id'] as int?,
      personId: jsonSerialization['personId'] as int,
      tokenDigest: _is.ByteDataJsonExtension.fromJson(
        jsonSerialization['tokenDigest'],
      ),
      handle: _is.ByteDataJsonExtension.fromJson(jsonSerialization['handle']),
      createdAt: _is.DateTimeJsonExtension.fromJson(
        jsonSerialization['createdAt'],
      ),
      lastUsedAt: _is.DateTimeJsonExtension.fromJson(
        jsonSerialization['lastUsedAt'],
      ),
      endedAt: jsonSerialization['endedAt'] == null
          ? null
          : _is.DateTimeJsonExtension.fromJson(jsonSerialization['endedAt']),
      endReason: jsonSerialization['endReason'] as String?,
      browser: jsonSerialization['browser'] as String,
    );
  }

  static final t = PersonSessionTable();

  static const db = PersonSessionRepository._();

  @override
  int? id;

  int personId;

  _idt.ByteData tokenDigest;

  _idt.ByteData handle;

  DateTime createdAt;

  DateTime lastUsedAt;

  DateTime? endedAt;

  String? endReason;

  String browser;

  @override
  _is.Table<int?> get table => t;

  /// Returns a shallow copy of this [PersonSession]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  PersonSession copyWith({
    int? id,
    int? personId,
    _idt.ByteData? tokenDigest,
    _idt.ByteData? handle,
    DateTime? createdAt,
    DateTime? lastUsedAt,
    DateTime? endedAt = const _is.$UndefinedDateTime(),
    String? endReason,
    String? browser,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'PersonSession',
      if (id != null) 'id': id,
      'personId': personId,
      'tokenDigest': tokenDigest.toJson(),
      'handle': handle.toJson(),
      'createdAt': createdAt.toJson(),
      'lastUsedAt': lastUsedAt.toJson(),
      if (endedAt != null) 'endedAt': endedAt?.toJson(),
      if (endReason != null) 'endReason': endReason,
      'browser': browser,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {};
  }

  static PersonSessionInclude include() {
    return PersonSessionInclude._();
  }

  static PersonSessionIncludeList includeList({
    _is.WhereExpressionBuilder<PersonSessionTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonSessionTable>? orderBy,
    _is.OrderByListBuilder<PersonSessionTable>? orderByList,
    PersonSessionInclude? include,
  }) {
    return PersonSessionIncludeList._(
      where: where,
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(PersonSession.t),
      orderByList: orderByList?.call(PersonSession.t),
      include: include,
    );
  }

  @override
  String toString() {
    return _is.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _PersonSessionImpl extends PersonSession {
  _PersonSessionImpl({
    int? id,
    required int personId,
    required _idt.ByteData tokenDigest,
    required _idt.ByteData handle,
    required DateTime createdAt,
    required DateTime lastUsedAt,
    DateTime? endedAt,
    String? endReason,
    required String browser,
  }) : super._(
         id: id,
         personId: personId,
         tokenDigest: tokenDigest,
         handle: handle,
         createdAt: createdAt,
         lastUsedAt: lastUsedAt,
         endedAt: endedAt,
         endReason: endReason,
         browser: browser,
       );

  /// Returns a shallow copy of this [PersonSession]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  @override
  PersonSession copyWith({
    Object? id = _Undefined,
    int? personId,
    _idt.ByteData? tokenDigest,
    _idt.ByteData? handle,
    DateTime? createdAt,
    DateTime? lastUsedAt,
    DateTime? endedAt = const _is.$UndefinedDateTime(),
    Object? endReason = _Undefined,
    String? browser,
  }) {
    return PersonSession(
      id: id is int? ? id : this.id,
      personId: personId ?? this.personId,
      tokenDigest: tokenDigest ?? this.tokenDigest.clone(),
      handle: handle ?? this.handle.clone(),
      createdAt: createdAt ?? this.createdAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      endedAt: endedAt is _is.UndefinedSentinel ? this.endedAt : endedAt,
      endReason: endReason is String? ? endReason : this.endReason,
      browser: browser ?? this.browser,
    );
  }
}

class PersonSessionUpdateTable extends _is.UpdateTable<PersonSessionTable> {
  PersonSessionUpdateTable(super.table);

  _is.ColumnValue<int, int> personId(int value) => _is.ColumnValue(
    table.personId,
    value,
  );

  _is.ColumnValue<_idt.ByteData, _idt.ByteData> tokenDigest(
    _idt.ByteData value,
  ) => _is.ColumnValue(
    table.tokenDigest,
    value,
  );

  _is.ColumnValue<_idt.ByteData, _idt.ByteData> handle(_idt.ByteData value) =>
      _is.ColumnValue(
        table.handle,
        value,
      );

  _is.ColumnValue<DateTime, DateTime> createdAt(DateTime value) =>
      _is.ColumnValue(
        table.createdAt,
        value,
      );

  _is.ColumnValue<DateTime, DateTime> lastUsedAt(DateTime value) =>
      _is.ColumnValue(
        table.lastUsedAt,
        value,
      );

  _is.ColumnValue<DateTime, DateTime> endedAt(DateTime? value) =>
      _is.ColumnValue(
        table.endedAt,
        value,
      );

  _is.ColumnValue<String, String> endReason(String? value) => _is.ColumnValue(
    table.endReason,
    value,
  );

  _is.ColumnValue<String, String> browser(String value) => _is.ColumnValue(
    table.browser,
    value,
  );
}

class PersonSessionTable extends _is.Table<int?> {
  PersonSessionTable({super.tableRelation})
    : super(tableName: 'person_session') {
    updateTable = PersonSessionUpdateTable(this);
    personId = _is.ColumnInt(
      'personId',
      this,
    );
    tokenDigest = _is.ColumnByteData(
      'tokenDigest',
      this,
    );
    handle = _is.ColumnByteData(
      'handle',
      this,
    );
    createdAt = _is.ColumnDateTime(
      'createdAt',
      this,
    );
    lastUsedAt = _is.ColumnDateTime(
      'lastUsedAt',
      this,
    );
    endedAt = _is.ColumnDateTime(
      'endedAt',
      this,
    );
    endReason = _is.ColumnString(
      'endReason',
      this,
    );
    browser = _is.ColumnString(
      'browser',
      this,
    );
  }

  late final PersonSessionUpdateTable updateTable;

  late final _is.ColumnInt personId;

  late final _is.ColumnByteData tokenDigest;

  late final _is.ColumnByteData handle;

  late final _is.ColumnDateTime createdAt;

  late final _is.ColumnDateTime lastUsedAt;

  late final _is.ColumnDateTime endedAt;

  late final _is.ColumnString endReason;

  late final _is.ColumnString browser;

  @override
  List<_is.Column> get columns => [
    id,
    personId,
    tokenDigest,
    handle,
    createdAt,
    lastUsedAt,
    endedAt,
    endReason,
    browser,
  ];
}

class PersonSessionInclude extends _is.IncludeObject {
  PersonSessionInclude._();

  @override
  Map<String, _is.Include?> get includes => {};

  @override
  _is.Table<int?> get table => PersonSession.t;
}

class PersonSessionIncludeList extends _is.IncludeList {
  PersonSessionIncludeList._({
    _is.WhereExpressionBuilder<PersonSessionTable>? where,
    super.limit,
    super.offset,
    super.orderBy,
    super.orderByList,
    super.include,
  }) {
    super.where = where?.call(PersonSession.t);
  }

  @override
  Map<String, _is.Include?> get includes => include?.includes ?? {};

  @override
  _is.Table<int?> get table => PersonSession.t;
}

class PersonSessionRepository {
  const PersonSessionRepository._();

  /// Returns a list of [PersonSession]s matching the given query parameters.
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
  Future<List<PersonSession>> find(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonSessionTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonSessionTable>? orderBy,
    _is.OrderByListBuilder<PersonSessionTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.find<PersonSession>(
      where: where?.call(PersonSession.t),
      orderBy: orderBy?.call(PersonSession.t),
      orderByList: orderByList?.call(PersonSession.t),
      limit: limit,
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Emits [PersonSession]s matching the given query parameters every time the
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
  /// to that set. Pass [Table] instances such as `PersonSession.t`.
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
  _ida.Stream<List<PersonSession>> watch(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonSessionTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonSessionTable>? orderBy,
    _is.OrderByListBuilder<PersonSessionTable>? orderByList,
    Duration? throttle = const Duration(milliseconds: 30),
    Iterable<_is.Table>? alsoTriggerOnTables,
  }) {
    return session.db.watch<PersonSession>(
      where: where?.call(PersonSession.t),
      orderBy: orderBy?.call(PersonSession.t),
      orderByList: orderByList?.call(PersonSession.t),
      limit: limit,
      offset: offset,
      throttle: throttle,
      alsoTriggerOnTables: alsoTriggerOnTables,
    );
  }

  /// Returns the first matching [PersonSession] matching the given query parameters.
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
  Future<PersonSession?> findFirstRow(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonSessionTable>? where,
    int? offset,
    _is.OrderByBuilder<PersonSessionTable>? orderBy,
    _is.OrderByListBuilder<PersonSessionTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findFirstRow<PersonSession>(
      where: where?.call(PersonSession.t),
      orderBy: orderBy?.call(PersonSession.t),
      orderByList: orderByList?.call(PersonSession.t),
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Finds a single [PersonSession] by its [id] or null if no such row exists.
  Future<PersonSession?> findById(
    _is.DatabaseSession session,
    int id, {
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findById<PersonSession>(
      id,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Inserts all [PersonSession]s in the list and returns the inserted rows.
  ///
  /// The returned [PersonSession]s will have their `id` fields set.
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
  Future<List<PersonSession>> insert(
    _is.DatabaseSession session,
    List<PersonSession> rows, {
    _is.Transaction? transaction,
    bool ignoreConflicts = false,
    bool noReturn = false,
  }) async {
    return session.db.insert<PersonSession>(
      rows,
      transaction: transaction,
      ignoreConflicts: ignoreConflicts,
      noReturn: noReturn,
    );
  }

  /// Inserts a single [PersonSession] and returns the inserted row.
  ///
  /// The returned [PersonSession] will have its `id` field set.
  Future<PersonSession> insertRow(
    _is.DatabaseSession session,
    PersonSession row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.insertRow<PersonSession>(
      row,
      transaction: transaction,
    );
  }

  /// Upserts all [PersonSession]s in the list and returns the resulting rows.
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
  /// The returned [PersonSession]s will have their `id` fields set.
  ///
  /// This is an atomic operation, meaning that if one of the rows fails,
  /// none of the rows will be affected.
  ///
  /// If [noReturn] is set to `true`, the resulting rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<PersonSession>> upsert(
    _is.DatabaseSession session,
    List<PersonSession> rows, {
    required _is.ColumnSelections<PersonSessionTable> conflictColumns,
    _is.ColumnSelections<PersonSessionTable>? updateColumns,
    _is.WhereExpressionBuilder<PersonSessionTable>? updateWhere,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.upsert<PersonSession>(
      rows,
      conflictColumns: conflictColumns(PersonSession.t),
      updateColumns: updateColumns?.call(PersonSession.t),
      updateWhere: updateWhere?.call(PersonSession.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Upserts a single [PersonSession] and returns the resulting row.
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
  /// The returned [PersonSession] will have its `id` field set.
  Future<PersonSession?> upsertRow(
    _is.DatabaseSession session,
    PersonSession row, {
    required _is.ColumnSelections<PersonSessionTable> conflictColumns,
    _is.ColumnSelections<PersonSessionTable>? updateColumns,
    _is.WhereExpressionBuilder<PersonSessionTable>? updateWhere,
    _is.Transaction? transaction,
  }) async {
    return session.db.upsertRow<PersonSession>(
      row,
      conflictColumns: conflictColumns(PersonSession.t),
      updateColumns: updateColumns?.call(PersonSession.t),
      updateWhere: updateWhere?.call(PersonSession.t),
      transaction: transaction,
    );
  }

  /// Updates all [PersonSession]s in the list and returns the updated rows. If
  /// [columns] is provided, only those columns will be updated. Defaults to
  /// all columns.
  /// This is an atomic operation, meaning that if one of the rows fails to
  /// update, none of the rows will be updated.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<PersonSession>> update(
    _is.DatabaseSession session,
    List<PersonSession> rows, {
    _is.ColumnSelections<PersonSessionTable>? columns,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.update<PersonSession>(
      rows,
      columns: columns?.call(PersonSession.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Updates a single [PersonSession]. The row needs to have its id set.
  /// Optionally, a list of [columns] can be provided to only update those
  /// columns. Defaults to all columns.
  Future<PersonSession> updateRow(
    _is.DatabaseSession session,
    PersonSession row, {
    _is.ColumnSelections<PersonSessionTable>? columns,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateRow<PersonSession>(
      row,
      columns: columns?.call(PersonSession.t),
      transaction: transaction,
    );
  }

  /// Updates a single [PersonSession] by its [id] with the specified [columnValues].
  /// Returns the updated row or null if no row with the given id exists.
  Future<PersonSession?> updateById(
    _is.DatabaseSession session,
    int id, {
    required _is.ColumnValueListBuilder<PersonSessionUpdateTable> columnValues,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateById<PersonSession>(
      id,
      columnValues: columnValues(PersonSession.t.updateTable),
      transaction: transaction,
    );
  }

  /// Updates all [PersonSession]s matching the [where] expression with the specified [columnValues].
  /// Returns the list of updated rows.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<PersonSession>> updateWhere(
    _is.DatabaseSession session, {
    required _is.ColumnValueListBuilder<PersonSessionUpdateTable> columnValues,
    required _is.WhereExpressionBuilder<PersonSessionTable> where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonSessionTable>? orderBy,
    _is.OrderByListBuilder<PersonSessionTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.updateWhere<PersonSession>(
      columnValues: columnValues(PersonSession.t.updateTable),
      where: where(PersonSession.t),
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(PersonSession.t),
      orderByList: orderByList?.call(PersonSession.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes all [PersonSession]s in the list and returns the deleted rows.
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
  Future<List<PersonSession>> delete(
    _is.DatabaseSession session,
    List<PersonSession> rows, {
    _is.OrderByBuilder<PersonSessionTable>? orderBy,
    _is.OrderByListBuilder<PersonSessionTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.delete<PersonSession>(
      rows,
      orderBy: orderBy?.call(PersonSession.t),
      orderByList: orderByList?.call(PersonSession.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes a single [PersonSession].
  Future<PersonSession> deleteRow(
    _is.DatabaseSession session,
    PersonSession row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.deleteRow<PersonSession>(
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
  Future<List<PersonSession>> deleteWhere(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<PersonSessionTable> where,
    _is.OrderByBuilder<PersonSessionTable>? orderBy,
    _is.OrderByListBuilder<PersonSessionTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.deleteWhere<PersonSession>(
      where: where(PersonSession.t),
      orderBy: orderBy?.call(PersonSession.t),
      orderByList: orderByList?.call(PersonSession.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Counts the number of rows matching the [where] expression. If omitted,
  /// will return the count of all rows in the table.
  Future<int> count(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonSessionTable>? where,
    int? limit,
    _is.Transaction? transaction,
  }) async {
    return session.db.count<PersonSession>(
      where: where?.call(PersonSession.t),
      limit: limit,
      transaction: transaction,
    );
  }

  /// Acquires row-level locks on [PersonSession] rows matching the [where] expression.
  Future<void> lockRows(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<PersonSessionTable> where,
    required _is.LockMode lockMode,
    required _is.Transaction transaction,
    _is.LockBehavior lockBehavior = _is.LockBehavior.wait,
  }) async {
    return session.db.lockRows<PersonSession>(
      where: where(PersonSession.t),
      lockMode: lockMode,
      lockBehavior: lockBehavior,
      transaction: transaction,
    );
  }
}
