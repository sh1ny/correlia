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

abstract class SignInCode
    implements _is.TableRow<int?>, _is.ProtocolSerialization {
  SignInCode._({
    this.id,
    required this.personId,
    required this.challenge,
    required this.codeHmac,
    required this.expiresAt,
    required this.wrongTries,
  });

  factory SignInCode({
    int? id,
    required int personId,
    required int challenge,
    required _idt.ByteData codeHmac,
    required DateTime expiresAt,
    required int wrongTries,
  }) = _SignInCodeImpl;

  factory SignInCode.fromJson(Map<String, dynamic> jsonSerialization) {
    return SignInCode(
      id: jsonSerialization['id'] as int?,
      personId: jsonSerialization['personId'] as int,
      challenge: jsonSerialization['challenge'] as int,
      codeHmac: _is.ByteDataJsonExtension.fromJson(
        jsonSerialization['codeHmac'],
      ),
      expiresAt: _is.DateTimeJsonExtension.fromJson(
        jsonSerialization['expiresAt'],
      ),
      wrongTries: jsonSerialization['wrongTries'] as int,
    );
  }

  static final t = SignInCodeTable();

  static const db = SignInCodeRepository._();

  @override
  int? id;

  int personId;

  int challenge;

  _idt.ByteData codeHmac;

  DateTime expiresAt;

  int wrongTries;

  @override
  _is.Table<int?> get table => t;

  /// Returns a shallow copy of this [SignInCode]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  SignInCode copyWith({
    int? id,
    int? personId,
    int? challenge,
    _idt.ByteData? codeHmac,
    DateTime? expiresAt,
    int? wrongTries,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'SignInCode',
      if (id != null) 'id': id,
      'personId': personId,
      'challenge': challenge,
      'codeHmac': codeHmac.toJson(),
      'expiresAt': expiresAt.toJson(),
      'wrongTries': wrongTries,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {};
  }

  static SignInCodeInclude include() {
    return SignInCodeInclude._();
  }

  static SignInCodeIncludeList includeList({
    _is.WhereExpressionBuilder<SignInCodeTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<SignInCodeTable>? orderBy,
    _is.OrderByListBuilder<SignInCodeTable>? orderByList,
    SignInCodeInclude? include,
  }) {
    return SignInCodeIncludeList._(
      where: where,
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(SignInCode.t),
      orderByList: orderByList?.call(SignInCode.t),
      include: include,
    );
  }

  @override
  String toString() {
    return _is.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _SignInCodeImpl extends SignInCode {
  _SignInCodeImpl({
    int? id,
    required int personId,
    required int challenge,
    required _idt.ByteData codeHmac,
    required DateTime expiresAt,
    required int wrongTries,
  }) : super._(
         id: id,
         personId: personId,
         challenge: challenge,
         codeHmac: codeHmac,
         expiresAt: expiresAt,
         wrongTries: wrongTries,
       );

  /// Returns a shallow copy of this [SignInCode]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  @override
  SignInCode copyWith({
    Object? id = _Undefined,
    int? personId,
    int? challenge,
    _idt.ByteData? codeHmac,
    DateTime? expiresAt,
    int? wrongTries,
  }) {
    return SignInCode(
      id: id is int? ? id : this.id,
      personId: personId ?? this.personId,
      challenge: challenge ?? this.challenge,
      codeHmac: codeHmac ?? this.codeHmac.clone(),
      expiresAt: expiresAt ?? this.expiresAt,
      wrongTries: wrongTries ?? this.wrongTries,
    );
  }
}

class SignInCodeUpdateTable extends _is.UpdateTable<SignInCodeTable> {
  SignInCodeUpdateTable(super.table);

  _is.ColumnValue<int, int> personId(int value) => _is.ColumnValue(
    table.personId,
    value,
  );

  _is.ColumnValue<int, int> challenge(int value) => _is.ColumnValue(
    table.challenge,
    value,
  );

  _is.ColumnValue<_idt.ByteData, _idt.ByteData> codeHmac(_idt.ByteData value) =>
      _is.ColumnValue(
        table.codeHmac,
        value,
      );

  _is.ColumnValue<DateTime, DateTime> expiresAt(DateTime value) =>
      _is.ColumnValue(
        table.expiresAt,
        value,
      );

  _is.ColumnValue<int, int> wrongTries(int value) => _is.ColumnValue(
    table.wrongTries,
    value,
  );
}

class SignInCodeTable extends _is.Table<int?> {
  SignInCodeTable({super.tableRelation}) : super(tableName: 'sign_in_code') {
    updateTable = SignInCodeUpdateTable(this);
    personId = _is.ColumnInt(
      'personId',
      this,
    );
    challenge = _is.ColumnInt(
      'challenge',
      this,
    );
    codeHmac = _is.ColumnByteData(
      'codeHmac',
      this,
    );
    expiresAt = _is.ColumnDateTime(
      'expiresAt',
      this,
    );
    wrongTries = _is.ColumnInt(
      'wrongTries',
      this,
    );
  }

  late final SignInCodeUpdateTable updateTable;

  late final _is.ColumnInt personId;

  late final _is.ColumnInt challenge;

  late final _is.ColumnByteData codeHmac;

  late final _is.ColumnDateTime expiresAt;

  late final _is.ColumnInt wrongTries;

  @override
  List<_is.Column> get columns => [
    id,
    personId,
    challenge,
    codeHmac,
    expiresAt,
    wrongTries,
  ];
}

class SignInCodeInclude extends _is.IncludeObject {
  SignInCodeInclude._();

  @override
  Map<String, _is.Include?> get includes => {};

  @override
  _is.Table<int?> get table => SignInCode.t;
}

class SignInCodeIncludeList extends _is.IncludeList {
  SignInCodeIncludeList._({
    _is.WhereExpressionBuilder<SignInCodeTable>? where,
    super.limit,
    super.offset,
    super.orderBy,
    super.orderByList,
    super.include,
  }) {
    super.where = where?.call(SignInCode.t);
  }

  @override
  Map<String, _is.Include?> get includes => include?.includes ?? {};

  @override
  _is.Table<int?> get table => SignInCode.t;
}

class SignInCodeRepository {
  const SignInCodeRepository._();

  /// Returns a list of [SignInCode]s matching the given query parameters.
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
  Future<List<SignInCode>> find(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<SignInCodeTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<SignInCodeTable>? orderBy,
    _is.OrderByListBuilder<SignInCodeTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.find<SignInCode>(
      where: where?.call(SignInCode.t),
      orderBy: orderBy?.call(SignInCode.t),
      orderByList: orderByList?.call(SignInCode.t),
      limit: limit,
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Emits [SignInCode]s matching the given query parameters every time the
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
  /// to that set. Pass [Table] instances such as `SignInCode.t`.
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
  _ida.Stream<List<SignInCode>> watch(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<SignInCodeTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<SignInCodeTable>? orderBy,
    _is.OrderByListBuilder<SignInCodeTable>? orderByList,
    Duration? throttle = const Duration(milliseconds: 30),
    Iterable<_is.Table>? alsoTriggerOnTables,
  }) {
    return session.db.watch<SignInCode>(
      where: where?.call(SignInCode.t),
      orderBy: orderBy?.call(SignInCode.t),
      orderByList: orderByList?.call(SignInCode.t),
      limit: limit,
      offset: offset,
      throttle: throttle,
      alsoTriggerOnTables: alsoTriggerOnTables,
    );
  }

  /// Returns the first matching [SignInCode] matching the given query parameters.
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
  Future<SignInCode?> findFirstRow(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<SignInCodeTable>? where,
    int? offset,
    _is.OrderByBuilder<SignInCodeTable>? orderBy,
    _is.OrderByListBuilder<SignInCodeTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findFirstRow<SignInCode>(
      where: where?.call(SignInCode.t),
      orderBy: orderBy?.call(SignInCode.t),
      orderByList: orderByList?.call(SignInCode.t),
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Finds a single [SignInCode] by its [id] or null if no such row exists.
  Future<SignInCode?> findById(
    _is.DatabaseSession session,
    int id, {
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findById<SignInCode>(
      id,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Inserts all [SignInCode]s in the list and returns the inserted rows.
  ///
  /// The returned [SignInCode]s will have their `id` fields set.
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
  Future<List<SignInCode>> insert(
    _is.DatabaseSession session,
    List<SignInCode> rows, {
    _is.Transaction? transaction,
    bool ignoreConflicts = false,
    bool noReturn = false,
  }) async {
    return session.db.insert<SignInCode>(
      rows,
      transaction: transaction,
      ignoreConflicts: ignoreConflicts,
      noReturn: noReturn,
    );
  }

  /// Inserts a single [SignInCode] and returns the inserted row.
  ///
  /// The returned [SignInCode] will have its `id` field set.
  Future<SignInCode> insertRow(
    _is.DatabaseSession session,
    SignInCode row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.insertRow<SignInCode>(
      row,
      transaction: transaction,
    );
  }

  /// Upserts all [SignInCode]s in the list and returns the resulting rows.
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
  /// The returned [SignInCode]s will have their `id` fields set.
  ///
  /// This is an atomic operation, meaning that if one of the rows fails,
  /// none of the rows will be affected.
  ///
  /// If [noReturn] is set to `true`, the resulting rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<SignInCode>> upsert(
    _is.DatabaseSession session,
    List<SignInCode> rows, {
    required _is.ColumnSelections<SignInCodeTable> conflictColumns,
    _is.ColumnSelections<SignInCodeTable>? updateColumns,
    _is.WhereExpressionBuilder<SignInCodeTable>? updateWhere,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.upsert<SignInCode>(
      rows,
      conflictColumns: conflictColumns(SignInCode.t),
      updateColumns: updateColumns?.call(SignInCode.t),
      updateWhere: updateWhere?.call(SignInCode.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Upserts a single [SignInCode] and returns the resulting row.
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
  /// The returned [SignInCode] will have its `id` field set.
  Future<SignInCode?> upsertRow(
    _is.DatabaseSession session,
    SignInCode row, {
    required _is.ColumnSelections<SignInCodeTable> conflictColumns,
    _is.ColumnSelections<SignInCodeTable>? updateColumns,
    _is.WhereExpressionBuilder<SignInCodeTable>? updateWhere,
    _is.Transaction? transaction,
  }) async {
    return session.db.upsertRow<SignInCode>(
      row,
      conflictColumns: conflictColumns(SignInCode.t),
      updateColumns: updateColumns?.call(SignInCode.t),
      updateWhere: updateWhere?.call(SignInCode.t),
      transaction: transaction,
    );
  }

  /// Updates all [SignInCode]s in the list and returns the updated rows. If
  /// [columns] is provided, only those columns will be updated. Defaults to
  /// all columns.
  /// This is an atomic operation, meaning that if one of the rows fails to
  /// update, none of the rows will be updated.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<SignInCode>> update(
    _is.DatabaseSession session,
    List<SignInCode> rows, {
    _is.ColumnSelections<SignInCodeTable>? columns,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.update<SignInCode>(
      rows,
      columns: columns?.call(SignInCode.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Updates a single [SignInCode]. The row needs to have its id set.
  /// Optionally, a list of [columns] can be provided to only update those
  /// columns. Defaults to all columns.
  Future<SignInCode> updateRow(
    _is.DatabaseSession session,
    SignInCode row, {
    _is.ColumnSelections<SignInCodeTable>? columns,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateRow<SignInCode>(
      row,
      columns: columns?.call(SignInCode.t),
      transaction: transaction,
    );
  }

  /// Updates a single [SignInCode] by its [id] with the specified [columnValues].
  /// Returns the updated row or null if no row with the given id exists.
  Future<SignInCode?> updateById(
    _is.DatabaseSession session,
    int id, {
    required _is.ColumnValueListBuilder<SignInCodeUpdateTable> columnValues,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateById<SignInCode>(
      id,
      columnValues: columnValues(SignInCode.t.updateTable),
      transaction: transaction,
    );
  }

  /// Updates all [SignInCode]s matching the [where] expression with the specified [columnValues].
  /// Returns the list of updated rows.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<SignInCode>> updateWhere(
    _is.DatabaseSession session, {
    required _is.ColumnValueListBuilder<SignInCodeUpdateTable> columnValues,
    required _is.WhereExpressionBuilder<SignInCodeTable> where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<SignInCodeTable>? orderBy,
    _is.OrderByListBuilder<SignInCodeTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.updateWhere<SignInCode>(
      columnValues: columnValues(SignInCode.t.updateTable),
      where: where(SignInCode.t),
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(SignInCode.t),
      orderByList: orderByList?.call(SignInCode.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes all [SignInCode]s in the list and returns the deleted rows.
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
  Future<List<SignInCode>> delete(
    _is.DatabaseSession session,
    List<SignInCode> rows, {
    _is.OrderByBuilder<SignInCodeTable>? orderBy,
    _is.OrderByListBuilder<SignInCodeTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.delete<SignInCode>(
      rows,
      orderBy: orderBy?.call(SignInCode.t),
      orderByList: orderByList?.call(SignInCode.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes a single [SignInCode].
  Future<SignInCode> deleteRow(
    _is.DatabaseSession session,
    SignInCode row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.deleteRow<SignInCode>(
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
  Future<List<SignInCode>> deleteWhere(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<SignInCodeTable> where,
    _is.OrderByBuilder<SignInCodeTable>? orderBy,
    _is.OrderByListBuilder<SignInCodeTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.deleteWhere<SignInCode>(
      where: where(SignInCode.t),
      orderBy: orderBy?.call(SignInCode.t),
      orderByList: orderByList?.call(SignInCode.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Counts the number of rows matching the [where] expression. If omitted,
  /// will return the count of all rows in the table.
  Future<int> count(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<SignInCodeTable>? where,
    int? limit,
    _is.Transaction? transaction,
  }) async {
    return session.db.count<SignInCode>(
      where: where?.call(SignInCode.t),
      limit: limit,
      transaction: transaction,
    );
  }

  /// Acquires row-level locks on [SignInCode] rows matching the [where] expression.
  Future<void> lockRows(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<SignInCodeTable> where,
    required _is.LockMode lockMode,
    required _is.Transaction transaction,
    _is.LockBehavior lockBehavior = _is.LockBehavior.wait,
  }) async {
    return session.db.lockRows<SignInCode>(
      where: where(SignInCode.t),
      lockMode: lockMode,
      lockBehavior: lockBehavior,
      transaction: transaction,
    );
  }
}
