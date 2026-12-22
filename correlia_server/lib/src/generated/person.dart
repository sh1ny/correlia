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
import 'person_role.dart' as _isjavg78;

/// Someone an admin invited, and the only owner of their role.
abstract class PersonRow
    implements _is.TableRow<_is.UuidValue?>, _is.ProtocolSerialization {
  PersonRow._({
    this.id,
    required this.authUserId,
    required this.email,
    required this.role,
    required this.active,
  });

  factory PersonRow({
    _is.UuidValue? id,
    required _is.UuidValue authUserId,
    required String email,
    required _isjavg78.PersonRole role,
    required bool active,
  }) = _PersonRowImpl;

  factory PersonRow.fromJson(Map<String, dynamic> jsonSerialization) {
    return PersonRow(
      id: jsonSerialization['id'] == null
          ? null
          : _is.UuidValueJsonExtension.fromJson(jsonSerialization['id']),
      authUserId: _is.UuidValueJsonExtension.fromJson(
        jsonSerialization['authUserId'],
      ),
      email: jsonSerialization['email'] as String,
      role: _isjavg78.PersonRole.fromJson(
        (jsonSerialization['role'] as String),
      ),
      active: _is.BoolJsonExtension.fromJson(jsonSerialization['active']),
    );
  }

  static final t = PersonRowTable();

  static const db = PersonRowRepository._();

  @override
  _is.UuidValue? id;

  /// The sign-in module's user. Every sign-in method of this person links to it.
  _is.UuidValue authUserId;

  /// Trimmed and lowercased.
  String email;

  _isjavg78.PersonRole role;

  /// False once removed. The row stays so past records keep pointing at it.
  bool active;

  @override
  _is.Table<_is.UuidValue?> get table => t;

  /// Returns a shallow copy of this [PersonRow]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  PersonRow copyWith({
    _is.UuidValue? id = const _is.$UndefinedUuidValue(),
    _is.UuidValue? authUserId,
    String? email,
    _isjavg78.PersonRole? role,
    bool? active,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'PersonRow',
      if (id != null) 'id': id?.toJson(),
      'authUserId': authUserId.toJson(),
      'email': email,
      'role': role.toJson(),
      'active': active,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {};
  }

  static PersonRowInclude include() {
    return PersonRowInclude._();
  }

  static PersonRowIncludeList includeList({
    _is.WhereExpressionBuilder<PersonRowTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonRowTable>? orderBy,
    _is.OrderByListBuilder<PersonRowTable>? orderByList,
    PersonRowInclude? include,
  }) {
    return PersonRowIncludeList._(
      where: where,
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(PersonRow.t),
      orderByList: orderByList?.call(PersonRow.t),
      include: include,
    );
  }

  @override
  String toString() {
    return _is.SerializationManager.encode(this);
  }
}

class _PersonRowImpl extends PersonRow {
  _PersonRowImpl({
    _is.UuidValue? id,
    required _is.UuidValue authUserId,
    required String email,
    required _isjavg78.PersonRole role,
    required bool active,
  }) : super._(
         id: id,
         authUserId: authUserId,
         email: email,
         role: role,
         active: active,
       );

  /// Returns a shallow copy of this [PersonRow]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  @override
  PersonRow copyWith({
    _is.UuidValue? id = const _is.$UndefinedUuidValue(),
    _is.UuidValue? authUserId,
    String? email,
    _isjavg78.PersonRole? role,
    bool? active,
  }) {
    return PersonRow(
      id: id is _is.UndefinedSentinel ? this.id : id,
      authUserId: authUserId ?? this.authUserId,
      email: email ?? this.email,
      role: role ?? this.role,
      active: active ?? this.active,
    );
  }
}

class PersonRowUpdateTable extends _is.UpdateTable<PersonRowTable> {
  PersonRowUpdateTable(super.table);

  _is.ColumnValue<_is.UuidValue, _is.UuidValue> authUserId(
    _is.UuidValue value,
  ) => _is.ColumnValue(
    table.authUserId,
    value,
  );

  _is.ColumnValue<String, String> email(String value) => _is.ColumnValue(
    table.email,
    value,
  );

  _is.ColumnValue<_isjavg78.PersonRole, _isjavg78.PersonRole> role(
    _isjavg78.PersonRole value,
  ) => _is.ColumnValue(
    table.role,
    value,
  );

  _is.ColumnValue<bool, bool> active(bool value) => _is.ColumnValue(
    table.active,
    value,
  );
}

class PersonRowTable extends _is.Table<_is.UuidValue?> {
  PersonRowTable({super.tableRelation}) : super(tableName: 'person') {
    updateTable = PersonRowUpdateTable(this);
    authUserId = _is.ColumnUuid(
      'authUserId',
      this,
    );
    email = _is.ColumnString(
      'email',
      this,
    );
    role = _is.ColumnEnum(
      'role',
      this,
      _is.EnumSerialization.byName,
    );
    active = _is.ColumnBool(
      'active',
      this,
    );
  }

  late final PersonRowUpdateTable updateTable;

  /// The sign-in module's user. Every sign-in method of this person links to it.
  late final _is.ColumnUuid authUserId;

  /// Trimmed and lowercased.
  late final _is.ColumnString email;

  late final _is.ColumnEnum<_isjavg78.PersonRole> role;

  /// False once removed. The row stays so past records keep pointing at it.
  late final _is.ColumnBool active;

  @override
  List<_is.Column> get columns => [
    id,
    authUserId,
    email,
    role,
    active,
  ];
}

class PersonRowInclude extends _is.IncludeObject {
  PersonRowInclude._();

  @override
  Map<String, _is.Include?> get includes => {};

  @override
  _is.Table<_is.UuidValue?> get table => PersonRow.t;
}

class PersonRowIncludeList extends _is.IncludeList {
  PersonRowIncludeList._({
    _is.WhereExpressionBuilder<PersonRowTable>? where,
    super.limit,
    super.offset,
    super.orderBy,
    super.orderByList,
    super.include,
  }) {
    super.where = where?.call(PersonRow.t);
  }

  @override
  Map<String, _is.Include?> get includes => include?.includes ?? {};

  @override
  _is.Table<_is.UuidValue?> get table => PersonRow.t;
}

class PersonRowRepository {
  const PersonRowRepository._();

  /// Returns a list of [PersonRow]s matching the given query parameters.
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
  Future<List<PersonRow>> find(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonRowTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonRowTable>? orderBy,
    _is.OrderByListBuilder<PersonRowTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.find<PersonRow>(
      where: where?.call(PersonRow.t),
      orderBy: orderBy?.call(PersonRow.t),
      orderByList: orderByList?.call(PersonRow.t),
      limit: limit,
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Emits [PersonRow]s matching the given query parameters every time the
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
  /// to that set. Pass [Table] instances such as `PersonRow.t`.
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
  _ida.Stream<List<PersonRow>> watch(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonRowTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonRowTable>? orderBy,
    _is.OrderByListBuilder<PersonRowTable>? orderByList,
    Duration? throttle = const Duration(milliseconds: 30),
    Iterable<_is.Table>? alsoTriggerOnTables,
  }) {
    return session.db.watch<PersonRow>(
      where: where?.call(PersonRow.t),
      orderBy: orderBy?.call(PersonRow.t),
      orderByList: orderByList?.call(PersonRow.t),
      limit: limit,
      offset: offset,
      throttle: throttle,
      alsoTriggerOnTables: alsoTriggerOnTables,
    );
  }

  /// Returns the first matching [PersonRow] matching the given query parameters.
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
  Future<PersonRow?> findFirstRow(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonRowTable>? where,
    int? offset,
    _is.OrderByBuilder<PersonRowTable>? orderBy,
    _is.OrderByListBuilder<PersonRowTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findFirstRow<PersonRow>(
      where: where?.call(PersonRow.t),
      orderBy: orderBy?.call(PersonRow.t),
      orderByList: orderByList?.call(PersonRow.t),
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Finds a single [PersonRow] by its [id] or null if no such row exists.
  Future<PersonRow?> findById(
    _is.DatabaseSession session,
    _is.UuidValue id, {
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findById<PersonRow>(
      id,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Inserts all [PersonRow]s in the list and returns the inserted rows.
  ///
  /// The returned [PersonRow]s will have their `id` fields set.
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
  Future<List<PersonRow>> insert(
    _is.DatabaseSession session,
    List<PersonRow> rows, {
    _is.Transaction? transaction,
    bool ignoreConflicts = false,
    bool noReturn = false,
  }) async {
    return session.db.insert<PersonRow>(
      rows,
      transaction: transaction,
      ignoreConflicts: ignoreConflicts,
      noReturn: noReturn,
    );
  }

  /// Inserts a single [PersonRow] and returns the inserted row.
  ///
  /// The returned [PersonRow] will have its `id` field set.
  Future<PersonRow> insertRow(
    _is.DatabaseSession session,
    PersonRow row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.insertRow<PersonRow>(
      row,
      transaction: transaction,
    );
  }

  /// Upserts all [PersonRow]s in the list and returns the resulting rows.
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
  /// The returned [PersonRow]s will have their `id` fields set.
  ///
  /// This is an atomic operation, meaning that if one of the rows fails,
  /// none of the rows will be affected.
  ///
  /// If [noReturn] is set to `true`, the resulting rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<PersonRow>> upsert(
    _is.DatabaseSession session,
    List<PersonRow> rows, {
    required _is.ColumnSelections<PersonRowTable> conflictColumns,
    _is.ColumnSelections<PersonRowTable>? updateColumns,
    _is.WhereExpressionBuilder<PersonRowTable>? updateWhere,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.upsert<PersonRow>(
      rows,
      conflictColumns: conflictColumns(PersonRow.t),
      updateColumns: updateColumns?.call(PersonRow.t),
      updateWhere: updateWhere?.call(PersonRow.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Upserts a single [PersonRow] and returns the resulting row.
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
  /// The returned [PersonRow] will have its `id` field set.
  Future<PersonRow?> upsertRow(
    _is.DatabaseSession session,
    PersonRow row, {
    required _is.ColumnSelections<PersonRowTable> conflictColumns,
    _is.ColumnSelections<PersonRowTable>? updateColumns,
    _is.WhereExpressionBuilder<PersonRowTable>? updateWhere,
    _is.Transaction? transaction,
  }) async {
    return session.db.upsertRow<PersonRow>(
      row,
      conflictColumns: conflictColumns(PersonRow.t),
      updateColumns: updateColumns?.call(PersonRow.t),
      updateWhere: updateWhere?.call(PersonRow.t),
      transaction: transaction,
    );
  }

  /// Updates all [PersonRow]s in the list and returns the updated rows. If
  /// [columns] is provided, only those columns will be updated. Defaults to
  /// all columns.
  /// This is an atomic operation, meaning that if one of the rows fails to
  /// update, none of the rows will be updated.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<PersonRow>> update(
    _is.DatabaseSession session,
    List<PersonRow> rows, {
    _is.ColumnSelections<PersonRowTable>? columns,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.update<PersonRow>(
      rows,
      columns: columns?.call(PersonRow.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Updates a single [PersonRow]. The row needs to have its id set.
  /// Optionally, a list of [columns] can be provided to only update those
  /// columns. Defaults to all columns.
  Future<PersonRow> updateRow(
    _is.DatabaseSession session,
    PersonRow row, {
    _is.ColumnSelections<PersonRowTable>? columns,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateRow<PersonRow>(
      row,
      columns: columns?.call(PersonRow.t),
      transaction: transaction,
    );
  }

  /// Updates a single [PersonRow] by its [id] with the specified [columnValues].
  /// Returns the updated row or null if no row with the given id exists.
  Future<PersonRow?> updateById(
    _is.DatabaseSession session,
    _is.UuidValue id, {
    required _is.ColumnValueListBuilder<PersonRowUpdateTable> columnValues,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateById<PersonRow>(
      id,
      columnValues: columnValues(PersonRow.t.updateTable),
      transaction: transaction,
    );
  }

  /// Updates all [PersonRow]s matching the [where] expression with the specified [columnValues].
  /// Returns the list of updated rows.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<PersonRow>> updateWhere(
    _is.DatabaseSession session, {
    required _is.ColumnValueListBuilder<PersonRowUpdateTable> columnValues,
    required _is.WhereExpressionBuilder<PersonRowTable> where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonRowTable>? orderBy,
    _is.OrderByListBuilder<PersonRowTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.updateWhere<PersonRow>(
      columnValues: columnValues(PersonRow.t.updateTable),
      where: where(PersonRow.t),
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(PersonRow.t),
      orderByList: orderByList?.call(PersonRow.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes all [PersonRow]s in the list and returns the deleted rows.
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
  Future<List<PersonRow>> delete(
    _is.DatabaseSession session,
    List<PersonRow> rows, {
    _is.OrderByBuilder<PersonRowTable>? orderBy,
    _is.OrderByListBuilder<PersonRowTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.delete<PersonRow>(
      rows,
      orderBy: orderBy?.call(PersonRow.t),
      orderByList: orderByList?.call(PersonRow.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes a single [PersonRow].
  Future<PersonRow> deleteRow(
    _is.DatabaseSession session,
    PersonRow row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.deleteRow<PersonRow>(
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
  Future<List<PersonRow>> deleteWhere(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<PersonRowTable> where,
    _is.OrderByBuilder<PersonRowTable>? orderBy,
    _is.OrderByListBuilder<PersonRowTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.deleteWhere<PersonRow>(
      where: where(PersonRow.t),
      orderBy: orderBy?.call(PersonRow.t),
      orderByList: orderByList?.call(PersonRow.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Counts the number of rows matching the [where] expression. If omitted,
  /// will return the count of all rows in the table.
  Future<int> count(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonRowTable>? where,
    int? limit,
    _is.Transaction? transaction,
  }) async {
    return session.db.count<PersonRow>(
      where: where?.call(PersonRow.t),
      limit: limit,
      transaction: transaction,
    );
  }

  /// Acquires row-level locks on [PersonRow] rows matching the [where] expression.
  Future<void> lockRows(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<PersonRowTable> where,
    required _is.LockMode lockMode,
    required _is.Transaction transaction,
    _is.LockBehavior lockBehavior = _is.LockBehavior.wait,
  }) async {
    return session.db.lockRows<PersonRow>(
      where: where(PersonRow.t),
      lockMode: lockMode,
      lockBehavior: lockBehavior,
      transaction: transaction,
    );
  }
}
