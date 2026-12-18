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

abstract class Person implements _is.TableRow<int?>, _is.ProtocolSerialization {
  Person._({
    this.id,
    required this.email,
    this.emailKey,
    required this.emailSort,
    this.displayName,
    required this.nameSort,
    required this.role,
    required this.state,
    required this.invitedAt,
    this.lastSignInAt,
    required this.codeChallenge,
    this.codeLastAt,
    required this.codeHourCount,
    this.codeHourStart,
  });

  factory Person({
    int? id,
    required String email,
    String? emailKey,
    required _idt.ByteData emailSort,
    String? displayName,
    required _idt.ByteData nameSort,
    required String role,
    required String state,
    required DateTime invitedAt,
    DateTime? lastSignInAt,
    required int codeChallenge,
    DateTime? codeLastAt,
    required int codeHourCount,
    DateTime? codeHourStart,
  }) = _PersonImpl;

  factory Person.fromJson(Map<String, dynamic> jsonSerialization) {
    return Person(
      id: jsonSerialization['id'] as int?,
      email: jsonSerialization['email'] as String,
      emailKey: jsonSerialization['emailKey'] as String?,
      emailSort: _is.ByteDataJsonExtension.fromJson(
        jsonSerialization['emailSort'],
      ),
      displayName: jsonSerialization['displayName'] as String?,
      nameSort: _is.ByteDataJsonExtension.fromJson(
        jsonSerialization['nameSort'],
      ),
      role: jsonSerialization['role'] as String,
      state: jsonSerialization['state'] as String,
      invitedAt: _is.DateTimeJsonExtension.fromJson(
        jsonSerialization['invitedAt'],
      ),
      lastSignInAt: jsonSerialization['lastSignInAt'] == null
          ? null
          : _is.DateTimeJsonExtension.fromJson(
              jsonSerialization['lastSignInAt'],
            ),
      codeChallenge: jsonSerialization['codeChallenge'] as int,
      codeLastAt: jsonSerialization['codeLastAt'] == null
          ? null
          : _is.DateTimeJsonExtension.fromJson(jsonSerialization['codeLastAt']),
      codeHourCount: jsonSerialization['codeHourCount'] as int,
      codeHourStart: jsonSerialization['codeHourStart'] == null
          ? null
          : _is.DateTimeJsonExtension.fromJson(
              jsonSerialization['codeHourStart'],
            ),
    );
  }

  static final t = PersonTable();

  static const db = PersonRepository._();

  @override
  int? id;

  String email;

  String? emailKey;

  _idt.ByteData emailSort;

  String? displayName;

  _idt.ByteData nameSort;

  String role;

  String state;

  DateTime invitedAt;

  DateTime? lastSignInAt;

  int codeChallenge;

  DateTime? codeLastAt;

  int codeHourCount;

  DateTime? codeHourStart;

  @override
  _is.Table<int?> get table => t;

  /// Returns a shallow copy of this [Person]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  Person copyWith({
    int? id,
    String? email,
    String? emailKey,
    _idt.ByteData? emailSort,
    String? displayName,
    _idt.ByteData? nameSort,
    String? role,
    String? state,
    DateTime? invitedAt,
    DateTime? lastSignInAt = const _is.$UndefinedDateTime(),
    int? codeChallenge,
    DateTime? codeLastAt = const _is.$UndefinedDateTime(),
    int? codeHourCount,
    DateTime? codeHourStart = const _is.$UndefinedDateTime(),
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'Person',
      if (id != null) 'id': id,
      'email': email,
      if (emailKey != null) 'emailKey': emailKey,
      'emailSort': emailSort.toJson(),
      if (displayName != null) 'displayName': displayName,
      'nameSort': nameSort.toJson(),
      'role': role,
      'state': state,
      'invitedAt': invitedAt.toJson(),
      if (lastSignInAt != null) 'lastSignInAt': lastSignInAt?.toJson(),
      'codeChallenge': codeChallenge,
      if (codeLastAt != null) 'codeLastAt': codeLastAt?.toJson(),
      'codeHourCount': codeHourCount,
      if (codeHourStart != null) 'codeHourStart': codeHourStart?.toJson(),
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {};
  }

  static PersonInclude include() {
    return PersonInclude._();
  }

  static PersonIncludeList includeList({
    _is.WhereExpressionBuilder<PersonTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonTable>? orderBy,
    _is.OrderByListBuilder<PersonTable>? orderByList,
    PersonInclude? include,
  }) {
    return PersonIncludeList._(
      where: where,
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(Person.t),
      orderByList: orderByList?.call(Person.t),
      include: include,
    );
  }

  @override
  String toString() {
    return _is.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _PersonImpl extends Person {
  _PersonImpl({
    int? id,
    required String email,
    String? emailKey,
    required _idt.ByteData emailSort,
    String? displayName,
    required _idt.ByteData nameSort,
    required String role,
    required String state,
    required DateTime invitedAt,
    DateTime? lastSignInAt,
    required int codeChallenge,
    DateTime? codeLastAt,
    required int codeHourCount,
    DateTime? codeHourStart,
  }) : super._(
         id: id,
         email: email,
         emailKey: emailKey,
         emailSort: emailSort,
         displayName: displayName,
         nameSort: nameSort,
         role: role,
         state: state,
         invitedAt: invitedAt,
         lastSignInAt: lastSignInAt,
         codeChallenge: codeChallenge,
         codeLastAt: codeLastAt,
         codeHourCount: codeHourCount,
         codeHourStart: codeHourStart,
       );

  /// Returns a shallow copy of this [Person]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  @override
  Person copyWith({
    Object? id = _Undefined,
    String? email,
    Object? emailKey = _Undefined,
    _idt.ByteData? emailSort,
    Object? displayName = _Undefined,
    _idt.ByteData? nameSort,
    String? role,
    String? state,
    DateTime? invitedAt,
    DateTime? lastSignInAt = const _is.$UndefinedDateTime(),
    int? codeChallenge,
    DateTime? codeLastAt = const _is.$UndefinedDateTime(),
    int? codeHourCount,
    DateTime? codeHourStart = const _is.$UndefinedDateTime(),
  }) {
    return Person(
      id: id is int? ? id : this.id,
      email: email ?? this.email,
      emailKey: emailKey is String? ? emailKey : this.emailKey,
      emailSort: emailSort ?? this.emailSort.clone(),
      displayName: displayName is String? ? displayName : this.displayName,
      nameSort: nameSort ?? this.nameSort.clone(),
      role: role ?? this.role,
      state: state ?? this.state,
      invitedAt: invitedAt ?? this.invitedAt,
      lastSignInAt: lastSignInAt is _is.UndefinedSentinel
          ? this.lastSignInAt
          : lastSignInAt,
      codeChallenge: codeChallenge ?? this.codeChallenge,
      codeLastAt: codeLastAt is _is.UndefinedSentinel
          ? this.codeLastAt
          : codeLastAt,
      codeHourCount: codeHourCount ?? this.codeHourCount,
      codeHourStart: codeHourStart is _is.UndefinedSentinel
          ? this.codeHourStart
          : codeHourStart,
    );
  }
}

class PersonUpdateTable extends _is.UpdateTable<PersonTable> {
  PersonUpdateTable(super.table);

  _is.ColumnValue<String, String> email(String value) => _is.ColumnValue(
    table.email,
    value,
  );

  _is.ColumnValue<String, String> emailKey(String? value) => _is.ColumnValue(
    table.emailKey,
    value,
  );

  _is.ColumnValue<_idt.ByteData, _idt.ByteData> emailSort(
    _idt.ByteData value,
  ) => _is.ColumnValue(
    table.emailSort,
    value,
  );

  _is.ColumnValue<String, String> displayName(String? value) => _is.ColumnValue(
    table.displayName,
    value,
  );

  _is.ColumnValue<_idt.ByteData, _idt.ByteData> nameSort(_idt.ByteData value) =>
      _is.ColumnValue(
        table.nameSort,
        value,
      );

  _is.ColumnValue<String, String> role(String value) => _is.ColumnValue(
    table.role,
    value,
  );

  _is.ColumnValue<String, String> state(String value) => _is.ColumnValue(
    table.state,
    value,
  );

  _is.ColumnValue<DateTime, DateTime> invitedAt(DateTime value) =>
      _is.ColumnValue(
        table.invitedAt,
        value,
      );

  _is.ColumnValue<DateTime, DateTime> lastSignInAt(DateTime? value) =>
      _is.ColumnValue(
        table.lastSignInAt,
        value,
      );

  _is.ColumnValue<int, int> codeChallenge(int value) => _is.ColumnValue(
    table.codeChallenge,
    value,
  );

  _is.ColumnValue<DateTime, DateTime> codeLastAt(DateTime? value) =>
      _is.ColumnValue(
        table.codeLastAt,
        value,
      );

  _is.ColumnValue<int, int> codeHourCount(int value) => _is.ColumnValue(
    table.codeHourCount,
    value,
  );

  _is.ColumnValue<DateTime, DateTime> codeHourStart(DateTime? value) =>
      _is.ColumnValue(
        table.codeHourStart,
        value,
      );
}

class PersonTable extends _is.Table<int?> {
  PersonTable({super.tableRelation}) : super(tableName: 'person') {
    updateTable = PersonUpdateTable(this);
    email = _is.ColumnString(
      'email',
      this,
    );
    emailKey = _is.ColumnString(
      'emailKey',
      this,
    );
    emailSort = _is.ColumnByteData(
      'emailSort',
      this,
    );
    displayName = _is.ColumnString(
      'displayName',
      this,
    );
    nameSort = _is.ColumnByteData(
      'nameSort',
      this,
    );
    role = _is.ColumnString(
      'role',
      this,
    );
    state = _is.ColumnString(
      'state',
      this,
    );
    invitedAt = _is.ColumnDateTime(
      'invitedAt',
      this,
    );
    lastSignInAt = _is.ColumnDateTime(
      'lastSignInAt',
      this,
    );
    codeChallenge = _is.ColumnInt(
      'codeChallenge',
      this,
    );
    codeLastAt = _is.ColumnDateTime(
      'codeLastAt',
      this,
    );
    codeHourCount = _is.ColumnInt(
      'codeHourCount',
      this,
    );
    codeHourStart = _is.ColumnDateTime(
      'codeHourStart',
      this,
    );
  }

  late final PersonUpdateTable updateTable;

  late final _is.ColumnString email;

  late final _is.ColumnString emailKey;

  late final _is.ColumnByteData emailSort;

  late final _is.ColumnString displayName;

  late final _is.ColumnByteData nameSort;

  late final _is.ColumnString role;

  late final _is.ColumnString state;

  late final _is.ColumnDateTime invitedAt;

  late final _is.ColumnDateTime lastSignInAt;

  late final _is.ColumnInt codeChallenge;

  late final _is.ColumnDateTime codeLastAt;

  late final _is.ColumnInt codeHourCount;

  late final _is.ColumnDateTime codeHourStart;

  @override
  List<_is.Column> get columns => [
    id,
    email,
    emailKey,
    emailSort,
    displayName,
    nameSort,
    role,
    state,
    invitedAt,
    lastSignInAt,
    codeChallenge,
    codeLastAt,
    codeHourCount,
    codeHourStart,
  ];
}

class PersonInclude extends _is.IncludeObject {
  PersonInclude._();

  @override
  Map<String, _is.Include?> get includes => {};

  @override
  _is.Table<int?> get table => Person.t;
}

class PersonIncludeList extends _is.IncludeList {
  PersonIncludeList._({
    _is.WhereExpressionBuilder<PersonTable>? where,
    super.limit,
    super.offset,
    super.orderBy,
    super.orderByList,
    super.include,
  }) {
    super.where = where?.call(Person.t);
  }

  @override
  Map<String, _is.Include?> get includes => include?.includes ?? {};

  @override
  _is.Table<int?> get table => Person.t;
}

class PersonRepository {
  const PersonRepository._();

  /// Returns a list of [Person]s matching the given query parameters.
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
  Future<List<Person>> find(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonTable>? orderBy,
    _is.OrderByListBuilder<PersonTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.find<Person>(
      where: where?.call(Person.t),
      orderBy: orderBy?.call(Person.t),
      orderByList: orderByList?.call(Person.t),
      limit: limit,
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Emits [Person]s matching the given query parameters every time the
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
  /// to that set. Pass [Table] instances such as `Person.t`.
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
  _ida.Stream<List<Person>> watch(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonTable>? orderBy,
    _is.OrderByListBuilder<PersonTable>? orderByList,
    Duration? throttle = const Duration(milliseconds: 30),
    Iterable<_is.Table>? alsoTriggerOnTables,
  }) {
    return session.db.watch<Person>(
      where: where?.call(Person.t),
      orderBy: orderBy?.call(Person.t),
      orderByList: orderByList?.call(Person.t),
      limit: limit,
      offset: offset,
      throttle: throttle,
      alsoTriggerOnTables: alsoTriggerOnTables,
    );
  }

  /// Returns the first matching [Person] matching the given query parameters.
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
  Future<Person?> findFirstRow(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonTable>? where,
    int? offset,
    _is.OrderByBuilder<PersonTable>? orderBy,
    _is.OrderByListBuilder<PersonTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findFirstRow<Person>(
      where: where?.call(Person.t),
      orderBy: orderBy?.call(Person.t),
      orderByList: orderByList?.call(Person.t),
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Finds a single [Person] by its [id] or null if no such row exists.
  Future<Person?> findById(
    _is.DatabaseSession session,
    int id, {
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findById<Person>(
      id,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Inserts all [Person]s in the list and returns the inserted rows.
  ///
  /// The returned [Person]s will have their `id` fields set.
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
  Future<List<Person>> insert(
    _is.DatabaseSession session,
    List<Person> rows, {
    _is.Transaction? transaction,
    bool ignoreConflicts = false,
    bool noReturn = false,
  }) async {
    return session.db.insert<Person>(
      rows,
      transaction: transaction,
      ignoreConflicts: ignoreConflicts,
      noReturn: noReturn,
    );
  }

  /// Inserts a single [Person] and returns the inserted row.
  ///
  /// The returned [Person] will have its `id` field set.
  Future<Person> insertRow(
    _is.DatabaseSession session,
    Person row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.insertRow<Person>(
      row,
      transaction: transaction,
    );
  }

  /// Upserts all [Person]s in the list and returns the resulting rows.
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
  /// The returned [Person]s will have their `id` fields set.
  ///
  /// This is an atomic operation, meaning that if one of the rows fails,
  /// none of the rows will be affected.
  ///
  /// If [noReturn] is set to `true`, the resulting rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<Person>> upsert(
    _is.DatabaseSession session,
    List<Person> rows, {
    required _is.ColumnSelections<PersonTable> conflictColumns,
    _is.ColumnSelections<PersonTable>? updateColumns,
    _is.WhereExpressionBuilder<PersonTable>? updateWhere,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.upsert<Person>(
      rows,
      conflictColumns: conflictColumns(Person.t),
      updateColumns: updateColumns?.call(Person.t),
      updateWhere: updateWhere?.call(Person.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Upserts a single [Person] and returns the resulting row.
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
  /// The returned [Person] will have its `id` field set.
  Future<Person?> upsertRow(
    _is.DatabaseSession session,
    Person row, {
    required _is.ColumnSelections<PersonTable> conflictColumns,
    _is.ColumnSelections<PersonTable>? updateColumns,
    _is.WhereExpressionBuilder<PersonTable>? updateWhere,
    _is.Transaction? transaction,
  }) async {
    return session.db.upsertRow<Person>(
      row,
      conflictColumns: conflictColumns(Person.t),
      updateColumns: updateColumns?.call(Person.t),
      updateWhere: updateWhere?.call(Person.t),
      transaction: transaction,
    );
  }

  /// Updates all [Person]s in the list and returns the updated rows. If
  /// [columns] is provided, only those columns will be updated. Defaults to
  /// all columns.
  /// This is an atomic operation, meaning that if one of the rows fails to
  /// update, none of the rows will be updated.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<Person>> update(
    _is.DatabaseSession session,
    List<Person> rows, {
    _is.ColumnSelections<PersonTable>? columns,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.update<Person>(
      rows,
      columns: columns?.call(Person.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Updates a single [Person]. The row needs to have its id set.
  /// Optionally, a list of [columns] can be provided to only update those
  /// columns. Defaults to all columns.
  Future<Person> updateRow(
    _is.DatabaseSession session,
    Person row, {
    _is.ColumnSelections<PersonTable>? columns,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateRow<Person>(
      row,
      columns: columns?.call(Person.t),
      transaction: transaction,
    );
  }

  /// Updates a single [Person] by its [id] with the specified [columnValues].
  /// Returns the updated row or null if no row with the given id exists.
  Future<Person?> updateById(
    _is.DatabaseSession session,
    int id, {
    required _is.ColumnValueListBuilder<PersonUpdateTable> columnValues,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateById<Person>(
      id,
      columnValues: columnValues(Person.t.updateTable),
      transaction: transaction,
    );
  }

  /// Updates all [Person]s matching the [where] expression with the specified [columnValues].
  /// Returns the list of updated rows.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<Person>> updateWhere(
    _is.DatabaseSession session, {
    required _is.ColumnValueListBuilder<PersonUpdateTable> columnValues,
    required _is.WhereExpressionBuilder<PersonTable> where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<PersonTable>? orderBy,
    _is.OrderByListBuilder<PersonTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.updateWhere<Person>(
      columnValues: columnValues(Person.t.updateTable),
      where: where(Person.t),
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(Person.t),
      orderByList: orderByList?.call(Person.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes all [Person]s in the list and returns the deleted rows.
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
  Future<List<Person>> delete(
    _is.DatabaseSession session,
    List<Person> rows, {
    _is.OrderByBuilder<PersonTable>? orderBy,
    _is.OrderByListBuilder<PersonTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.delete<Person>(
      rows,
      orderBy: orderBy?.call(Person.t),
      orderByList: orderByList?.call(Person.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes a single [Person].
  Future<Person> deleteRow(
    _is.DatabaseSession session,
    Person row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.deleteRow<Person>(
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
  Future<List<Person>> deleteWhere(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<PersonTable> where,
    _is.OrderByBuilder<PersonTable>? orderBy,
    _is.OrderByListBuilder<PersonTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.deleteWhere<Person>(
      where: where(Person.t),
      orderBy: orderBy?.call(Person.t),
      orderByList: orderByList?.call(Person.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Counts the number of rows matching the [where] expression. If omitted,
  /// will return the count of all rows in the table.
  Future<int> count(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<PersonTable>? where,
    int? limit,
    _is.Transaction? transaction,
  }) async {
    return session.db.count<Person>(
      where: where?.call(Person.t),
      limit: limit,
      transaction: transaction,
    );
  }

  /// Acquires row-level locks on [Person] rows matching the [where] expression.
  Future<void> lockRows(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<PersonTable> where,
    required _is.LockMode lockMode,
    required _is.Transaction transaction,
    _is.LockBehavior lockBehavior = _is.LockBehavior.wait,
  }) async {
    return session.db.lockRows<Person>(
      where: where(Person.t),
      lockMode: lockMode,
      lockBehavior: lockBehavior,
      transaction: transaction,
    );
  }
}
