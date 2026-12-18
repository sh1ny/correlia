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

abstract class FirstAdmin
    implements _is.TableRow<int?>, _is.ProtocolSerialization {
  FirstAdmin._({
    this.id,
    required this.slot,
    this.tokenDigest,
    required this.generation,
    required this.tokenRotation,
    this.tokenWriterId,
    this.claimId,
    required this.claimChallenge,
    this.claimEmail,
    this.claimHmac,
    this.claimExpiresAt,
    required this.claimWrongTries,
    this.claimLastAt,
    required this.claimHourCount,
    this.claimHourStart,
  });

  factory FirstAdmin({
    int? id,
    required int slot,
    _idt.ByteData? tokenDigest,
    required int generation,
    required int tokenRotation,
    _idt.ByteData? tokenWriterId,
    int? claimId,
    required int claimChallenge,
    String? claimEmail,
    _idt.ByteData? claimHmac,
    DateTime? claimExpiresAt,
    required int claimWrongTries,
    DateTime? claimLastAt,
    required int claimHourCount,
    DateTime? claimHourStart,
  }) = _FirstAdminImpl;

  factory FirstAdmin.fromJson(Map<String, dynamic> jsonSerialization) {
    return FirstAdmin(
      id: jsonSerialization['id'] as int?,
      slot: jsonSerialization['slot'] as int,
      tokenDigest: jsonSerialization['tokenDigest'] == null
          ? null
          : _is.ByteDataJsonExtension.fromJson(
              jsonSerialization['tokenDigest'],
            ),
      generation: jsonSerialization['generation'] as int,
      tokenRotation: jsonSerialization['tokenRotation'] as int,
      tokenWriterId: jsonSerialization['tokenWriterId'] == null
          ? null
          : _is.ByteDataJsonExtension.fromJson(
              jsonSerialization['tokenWriterId'],
            ),
      claimId: jsonSerialization['claimId'] as int?,
      claimChallenge: jsonSerialization['claimChallenge'] as int,
      claimEmail: jsonSerialization['claimEmail'] as String?,
      claimHmac: jsonSerialization['claimHmac'] == null
          ? null
          : _is.ByteDataJsonExtension.fromJson(jsonSerialization['claimHmac']),
      claimExpiresAt: jsonSerialization['claimExpiresAt'] == null
          ? null
          : _is.DateTimeJsonExtension.fromJson(
              jsonSerialization['claimExpiresAt'],
            ),
      claimWrongTries: jsonSerialization['claimWrongTries'] as int,
      claimLastAt: jsonSerialization['claimLastAt'] == null
          ? null
          : _is.DateTimeJsonExtension.fromJson(
              jsonSerialization['claimLastAt'],
            ),
      claimHourCount: jsonSerialization['claimHourCount'] as int,
      claimHourStart: jsonSerialization['claimHourStart'] == null
          ? null
          : _is.DateTimeJsonExtension.fromJson(
              jsonSerialization['claimHourStart'],
            ),
    );
  }

  static final t = FirstAdminTable();

  static const db = FirstAdminRepository._();

  @override
  int? id;

  int slot;

  _idt.ByteData? tokenDigest;

  int generation;

  int tokenRotation;

  _idt.ByteData? tokenWriterId;

  int? claimId;

  int claimChallenge;

  String? claimEmail;

  _idt.ByteData? claimHmac;

  DateTime? claimExpiresAt;

  int claimWrongTries;

  DateTime? claimLastAt;

  int claimHourCount;

  DateTime? claimHourStart;

  @override
  _is.Table<int?> get table => t;

  /// Returns a shallow copy of this [FirstAdmin]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  FirstAdmin copyWith({
    int? id,
    int? slot,
    _idt.ByteData? tokenDigest,
    int? generation,
    int? tokenRotation,
    _idt.ByteData? tokenWriterId,
    int? claimId,
    int? claimChallenge,
    String? claimEmail,
    _idt.ByteData? claimHmac,
    DateTime? claimExpiresAt = const _is.$UndefinedDateTime(),
    int? claimWrongTries,
    DateTime? claimLastAt = const _is.$UndefinedDateTime(),
    int? claimHourCount,
    DateTime? claimHourStart = const _is.$UndefinedDateTime(),
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'FirstAdmin',
      if (id != null) 'id': id,
      'slot': slot,
      if (tokenDigest != null) 'tokenDigest': tokenDigest?.toJson(),
      'generation': generation,
      'tokenRotation': tokenRotation,
      if (tokenWriterId != null) 'tokenWriterId': tokenWriterId?.toJson(),
      if (claimId != null) 'claimId': claimId,
      'claimChallenge': claimChallenge,
      if (claimEmail != null) 'claimEmail': claimEmail,
      if (claimHmac != null) 'claimHmac': claimHmac?.toJson(),
      if (claimExpiresAt != null) 'claimExpiresAt': claimExpiresAt?.toJson(),
      'claimWrongTries': claimWrongTries,
      if (claimLastAt != null) 'claimLastAt': claimLastAt?.toJson(),
      'claimHourCount': claimHourCount,
      if (claimHourStart != null) 'claimHourStart': claimHourStart?.toJson(),
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {};
  }

  static FirstAdminInclude include() {
    return FirstAdminInclude._();
  }

  static FirstAdminIncludeList includeList({
    _is.WhereExpressionBuilder<FirstAdminTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<FirstAdminTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminTable>? orderByList,
    FirstAdminInclude? include,
  }) {
    return FirstAdminIncludeList._(
      where: where,
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(FirstAdmin.t),
      orderByList: orderByList?.call(FirstAdmin.t),
      include: include,
    );
  }

  @override
  String toString() {
    return _is.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _FirstAdminImpl extends FirstAdmin {
  _FirstAdminImpl({
    int? id,
    required int slot,
    _idt.ByteData? tokenDigest,
    required int generation,
    required int tokenRotation,
    _idt.ByteData? tokenWriterId,
    int? claimId,
    required int claimChallenge,
    String? claimEmail,
    _idt.ByteData? claimHmac,
    DateTime? claimExpiresAt,
    required int claimWrongTries,
    DateTime? claimLastAt,
    required int claimHourCount,
    DateTime? claimHourStart,
  }) : super._(
         id: id,
         slot: slot,
         tokenDigest: tokenDigest,
         generation: generation,
         tokenRotation: tokenRotation,
         tokenWriterId: tokenWriterId,
         claimId: claimId,
         claimChallenge: claimChallenge,
         claimEmail: claimEmail,
         claimHmac: claimHmac,
         claimExpiresAt: claimExpiresAt,
         claimWrongTries: claimWrongTries,
         claimLastAt: claimLastAt,
         claimHourCount: claimHourCount,
         claimHourStart: claimHourStart,
       );

  /// Returns a shallow copy of this [FirstAdmin]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  @override
  FirstAdmin copyWith({
    Object? id = _Undefined,
    int? slot,
    Object? tokenDigest = _Undefined,
    int? generation,
    int? tokenRotation,
    Object? tokenWriterId = _Undefined,
    Object? claimId = _Undefined,
    int? claimChallenge,
    Object? claimEmail = _Undefined,
    Object? claimHmac = _Undefined,
    DateTime? claimExpiresAt = const _is.$UndefinedDateTime(),
    int? claimWrongTries,
    DateTime? claimLastAt = const _is.$UndefinedDateTime(),
    int? claimHourCount,
    DateTime? claimHourStart = const _is.$UndefinedDateTime(),
  }) {
    return FirstAdmin(
      id: id is int? ? id : this.id,
      slot: slot ?? this.slot,
      tokenDigest: tokenDigest is _idt.ByteData?
          ? tokenDigest
          : this.tokenDigest?.clone(),
      generation: generation ?? this.generation,
      tokenRotation: tokenRotation ?? this.tokenRotation,
      tokenWriterId: tokenWriterId is _idt.ByteData?
          ? tokenWriterId
          : this.tokenWriterId?.clone(),
      claimId: claimId is int? ? claimId : this.claimId,
      claimChallenge: claimChallenge ?? this.claimChallenge,
      claimEmail: claimEmail is String? ? claimEmail : this.claimEmail,
      claimHmac: claimHmac is _idt.ByteData?
          ? claimHmac
          : this.claimHmac?.clone(),
      claimExpiresAt: claimExpiresAt is _is.UndefinedSentinel
          ? this.claimExpiresAt
          : claimExpiresAt,
      claimWrongTries: claimWrongTries ?? this.claimWrongTries,
      claimLastAt: claimLastAt is _is.UndefinedSentinel
          ? this.claimLastAt
          : claimLastAt,
      claimHourCount: claimHourCount ?? this.claimHourCount,
      claimHourStart: claimHourStart is _is.UndefinedSentinel
          ? this.claimHourStart
          : claimHourStart,
    );
  }
}

class FirstAdminUpdateTable extends _is.UpdateTable<FirstAdminTable> {
  FirstAdminUpdateTable(super.table);

  _is.ColumnValue<int, int> slot(int value) => _is.ColumnValue(
    table.slot,
    value,
  );

  _is.ColumnValue<_idt.ByteData, _idt.ByteData> tokenDigest(
    _idt.ByteData? value,
  ) => _is.ColumnValue(
    table.tokenDigest,
    value,
  );

  _is.ColumnValue<int, int> generation(int value) => _is.ColumnValue(
    table.generation,
    value,
  );

  _is.ColumnValue<int, int> tokenRotation(int value) => _is.ColumnValue(
    table.tokenRotation,
    value,
  );

  _is.ColumnValue<_idt.ByteData, _idt.ByteData> tokenWriterId(
    _idt.ByteData? value,
  ) => _is.ColumnValue(
    table.tokenWriterId,
    value,
  );

  _is.ColumnValue<int, int> claimId(int? value) => _is.ColumnValue(
    table.claimId,
    value,
  );

  _is.ColumnValue<int, int> claimChallenge(int value) => _is.ColumnValue(
    table.claimChallenge,
    value,
  );

  _is.ColumnValue<String, String> claimEmail(String? value) => _is.ColumnValue(
    table.claimEmail,
    value,
  );

  _is.ColumnValue<_idt.ByteData, _idt.ByteData> claimHmac(
    _idt.ByteData? value,
  ) => _is.ColumnValue(
    table.claimHmac,
    value,
  );

  _is.ColumnValue<DateTime, DateTime> claimExpiresAt(DateTime? value) =>
      _is.ColumnValue(
        table.claimExpiresAt,
        value,
      );

  _is.ColumnValue<int, int> claimWrongTries(int value) => _is.ColumnValue(
    table.claimWrongTries,
    value,
  );

  _is.ColumnValue<DateTime, DateTime> claimLastAt(DateTime? value) =>
      _is.ColumnValue(
        table.claimLastAt,
        value,
      );

  _is.ColumnValue<int, int> claimHourCount(int value) => _is.ColumnValue(
    table.claimHourCount,
    value,
  );

  _is.ColumnValue<DateTime, DateTime> claimHourStart(DateTime? value) =>
      _is.ColumnValue(
        table.claimHourStart,
        value,
      );
}

class FirstAdminTable extends _is.Table<int?> {
  FirstAdminTable({super.tableRelation}) : super(tableName: 'first_admin') {
    updateTable = FirstAdminUpdateTable(this);
    slot = _is.ColumnInt(
      'slot',
      this,
    );
    tokenDigest = _is.ColumnByteData(
      'tokenDigest',
      this,
    );
    generation = _is.ColumnInt(
      'generation',
      this,
    );
    tokenRotation = _is.ColumnInt(
      'tokenRotation',
      this,
    );
    tokenWriterId = _is.ColumnByteData(
      'tokenWriterId',
      this,
    );
    claimId = _is.ColumnInt(
      'claimId',
      this,
    );
    claimChallenge = _is.ColumnInt(
      'claimChallenge',
      this,
    );
    claimEmail = _is.ColumnString(
      'claimEmail',
      this,
    );
    claimHmac = _is.ColumnByteData(
      'claimHmac',
      this,
    );
    claimExpiresAt = _is.ColumnDateTime(
      'claimExpiresAt',
      this,
    );
    claimWrongTries = _is.ColumnInt(
      'claimWrongTries',
      this,
    );
    claimLastAt = _is.ColumnDateTime(
      'claimLastAt',
      this,
    );
    claimHourCount = _is.ColumnInt(
      'claimHourCount',
      this,
    );
    claimHourStart = _is.ColumnDateTime(
      'claimHourStart',
      this,
    );
  }

  late final FirstAdminUpdateTable updateTable;

  late final _is.ColumnInt slot;

  late final _is.ColumnByteData tokenDigest;

  late final _is.ColumnInt generation;

  late final _is.ColumnInt tokenRotation;

  late final _is.ColumnByteData tokenWriterId;

  late final _is.ColumnInt claimId;

  late final _is.ColumnInt claimChallenge;

  late final _is.ColumnString claimEmail;

  late final _is.ColumnByteData claimHmac;

  late final _is.ColumnDateTime claimExpiresAt;

  late final _is.ColumnInt claimWrongTries;

  late final _is.ColumnDateTime claimLastAt;

  late final _is.ColumnInt claimHourCount;

  late final _is.ColumnDateTime claimHourStart;

  @override
  List<_is.Column> get columns => [
    id,
    slot,
    tokenDigest,
    generation,
    tokenRotation,
    tokenWriterId,
    claimId,
    claimChallenge,
    claimEmail,
    claimHmac,
    claimExpiresAt,
    claimWrongTries,
    claimLastAt,
    claimHourCount,
    claimHourStart,
  ];
}

class FirstAdminInclude extends _is.IncludeObject {
  FirstAdminInclude._();

  @override
  Map<String, _is.Include?> get includes => {};

  @override
  _is.Table<int?> get table => FirstAdmin.t;
}

class FirstAdminIncludeList extends _is.IncludeList {
  FirstAdminIncludeList._({
    _is.WhereExpressionBuilder<FirstAdminTable>? where,
    super.limit,
    super.offset,
    super.orderBy,
    super.orderByList,
    super.include,
  }) {
    super.where = where?.call(FirstAdmin.t);
  }

  @override
  Map<String, _is.Include?> get includes => include?.includes ?? {};

  @override
  _is.Table<int?> get table => FirstAdmin.t;
}

class FirstAdminRepository {
  const FirstAdminRepository._();

  /// Returns a list of [FirstAdmin]s matching the given query parameters.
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
  Future<List<FirstAdmin>> find(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<FirstAdminTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<FirstAdminTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.find<FirstAdmin>(
      where: where?.call(FirstAdmin.t),
      orderBy: orderBy?.call(FirstAdmin.t),
      orderByList: orderByList?.call(FirstAdmin.t),
      limit: limit,
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Emits [FirstAdmin]s matching the given query parameters every time the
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
  /// to that set. Pass [Table] instances such as `FirstAdmin.t`.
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
  _ida.Stream<List<FirstAdmin>> watch(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<FirstAdminTable>? where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<FirstAdminTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminTable>? orderByList,
    Duration? throttle = const Duration(milliseconds: 30),
    Iterable<_is.Table>? alsoTriggerOnTables,
  }) {
    return session.db.watch<FirstAdmin>(
      where: where?.call(FirstAdmin.t),
      orderBy: orderBy?.call(FirstAdmin.t),
      orderByList: orderByList?.call(FirstAdmin.t),
      limit: limit,
      offset: offset,
      throttle: throttle,
      alsoTriggerOnTables: alsoTriggerOnTables,
    );
  }

  /// Returns the first matching [FirstAdmin] matching the given query parameters.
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
  Future<FirstAdmin?> findFirstRow(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<FirstAdminTable>? where,
    int? offset,
    _is.OrderByBuilder<FirstAdminTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminTable>? orderByList,
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findFirstRow<FirstAdmin>(
      where: where?.call(FirstAdmin.t),
      orderBy: orderBy?.call(FirstAdmin.t),
      orderByList: orderByList?.call(FirstAdmin.t),
      offset: offset,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Finds a single [FirstAdmin] by its [id] or null if no such row exists.
  Future<FirstAdmin?> findById(
    _is.DatabaseSession session,
    int id, {
    _is.Transaction? transaction,
    _is.LockMode? lockMode,
    _is.LockBehavior? lockBehavior,
  }) async {
    return session.db.findById<FirstAdmin>(
      id,
      transaction: transaction,
      lockMode: lockMode,
      lockBehavior: lockBehavior,
    );
  }

  /// Inserts all [FirstAdmin]s in the list and returns the inserted rows.
  ///
  /// The returned [FirstAdmin]s will have their `id` fields set.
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
  Future<List<FirstAdmin>> insert(
    _is.DatabaseSession session,
    List<FirstAdmin> rows, {
    _is.Transaction? transaction,
    bool ignoreConflicts = false,
    bool noReturn = false,
  }) async {
    return session.db.insert<FirstAdmin>(
      rows,
      transaction: transaction,
      ignoreConflicts: ignoreConflicts,
      noReturn: noReturn,
    );
  }

  /// Inserts a single [FirstAdmin] and returns the inserted row.
  ///
  /// The returned [FirstAdmin] will have its `id` field set.
  Future<FirstAdmin> insertRow(
    _is.DatabaseSession session,
    FirstAdmin row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.insertRow<FirstAdmin>(
      row,
      transaction: transaction,
    );
  }

  /// Upserts all [FirstAdmin]s in the list and returns the resulting rows.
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
  /// The returned [FirstAdmin]s will have their `id` fields set.
  ///
  /// This is an atomic operation, meaning that if one of the rows fails,
  /// none of the rows will be affected.
  ///
  /// If [noReturn] is set to `true`, the resulting rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<FirstAdmin>> upsert(
    _is.DatabaseSession session,
    List<FirstAdmin> rows, {
    required _is.ColumnSelections<FirstAdminTable> conflictColumns,
    _is.ColumnSelections<FirstAdminTable>? updateColumns,
    _is.WhereExpressionBuilder<FirstAdminTable>? updateWhere,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.upsert<FirstAdmin>(
      rows,
      conflictColumns: conflictColumns(FirstAdmin.t),
      updateColumns: updateColumns?.call(FirstAdmin.t),
      updateWhere: updateWhere?.call(FirstAdmin.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Upserts a single [FirstAdmin] and returns the resulting row.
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
  /// The returned [FirstAdmin] will have its `id` field set.
  Future<FirstAdmin?> upsertRow(
    _is.DatabaseSession session,
    FirstAdmin row, {
    required _is.ColumnSelections<FirstAdminTable> conflictColumns,
    _is.ColumnSelections<FirstAdminTable>? updateColumns,
    _is.WhereExpressionBuilder<FirstAdminTable>? updateWhere,
    _is.Transaction? transaction,
  }) async {
    return session.db.upsertRow<FirstAdmin>(
      row,
      conflictColumns: conflictColumns(FirstAdmin.t),
      updateColumns: updateColumns?.call(FirstAdmin.t),
      updateWhere: updateWhere?.call(FirstAdmin.t),
      transaction: transaction,
    );
  }

  /// Updates all [FirstAdmin]s in the list and returns the updated rows. If
  /// [columns] is provided, only those columns will be updated. Defaults to
  /// all columns.
  /// This is an atomic operation, meaning that if one of the rows fails to
  /// update, none of the rows will be updated.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<FirstAdmin>> update(
    _is.DatabaseSession session,
    List<FirstAdmin> rows, {
    _is.ColumnSelections<FirstAdminTable>? columns,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.update<FirstAdmin>(
      rows,
      columns: columns?.call(FirstAdmin.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Updates a single [FirstAdmin]. The row needs to have its id set.
  /// Optionally, a list of [columns] can be provided to only update those
  /// columns. Defaults to all columns.
  Future<FirstAdmin> updateRow(
    _is.DatabaseSession session,
    FirstAdmin row, {
    _is.ColumnSelections<FirstAdminTable>? columns,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateRow<FirstAdmin>(
      row,
      columns: columns?.call(FirstAdmin.t),
      transaction: transaction,
    );
  }

  /// Updates a single [FirstAdmin] by its [id] with the specified [columnValues].
  /// Returns the updated row or null if no row with the given id exists.
  Future<FirstAdmin?> updateById(
    _is.DatabaseSession session,
    int id, {
    required _is.ColumnValueListBuilder<FirstAdminUpdateTable> columnValues,
    _is.Transaction? transaction,
  }) async {
    return session.db.updateById<FirstAdmin>(
      id,
      columnValues: columnValues(FirstAdmin.t.updateTable),
      transaction: transaction,
    );
  }

  /// Updates all [FirstAdmin]s matching the [where] expression with the specified [columnValues].
  /// Returns the list of updated rows.
  ///
  /// If [noReturn] is set to `true`, the updated rows are not read back from
  /// the database and an empty list is returned. This avoids the overhead of
  /// transferring and deserializing the rows when the result is not needed.
  Future<List<FirstAdmin>> updateWhere(
    _is.DatabaseSession session, {
    required _is.ColumnValueListBuilder<FirstAdminUpdateTable> columnValues,
    required _is.WhereExpressionBuilder<FirstAdminTable> where,
    int? limit,
    int? offset,
    _is.OrderByBuilder<FirstAdminTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.updateWhere<FirstAdmin>(
      columnValues: columnValues(FirstAdmin.t.updateTable),
      where: where(FirstAdmin.t),
      limit: limit,
      offset: offset,
      orderBy: orderBy?.call(FirstAdmin.t),
      orderByList: orderByList?.call(FirstAdmin.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes all [FirstAdmin]s in the list and returns the deleted rows.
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
  Future<List<FirstAdmin>> delete(
    _is.DatabaseSession session,
    List<FirstAdmin> rows, {
    _is.OrderByBuilder<FirstAdminTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.delete<FirstAdmin>(
      rows,
      orderBy: orderBy?.call(FirstAdmin.t),
      orderByList: orderByList?.call(FirstAdmin.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Deletes a single [FirstAdmin].
  Future<FirstAdmin> deleteRow(
    _is.DatabaseSession session,
    FirstAdmin row, {
    _is.Transaction? transaction,
  }) async {
    return session.db.deleteRow<FirstAdmin>(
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
  Future<List<FirstAdmin>> deleteWhere(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<FirstAdminTable> where,
    _is.OrderByBuilder<FirstAdminTable>? orderBy,
    _is.OrderByListBuilder<FirstAdminTable>? orderByList,
    _is.Transaction? transaction,
    bool noReturn = false,
  }) async {
    return session.db.deleteWhere<FirstAdmin>(
      where: where(FirstAdmin.t),
      orderBy: orderBy?.call(FirstAdmin.t),
      orderByList: orderByList?.call(FirstAdmin.t),
      transaction: transaction,
      noReturn: noReturn,
    );
  }

  /// Counts the number of rows matching the [where] expression. If omitted,
  /// will return the count of all rows in the table.
  Future<int> count(
    _is.DatabaseSession session, {
    _is.WhereExpressionBuilder<FirstAdminTable>? where,
    int? limit,
    _is.Transaction? transaction,
  }) async {
    return session.db.count<FirstAdmin>(
      where: where?.call(FirstAdmin.t),
      limit: limit,
      transaction: transaction,
    );
  }

  /// Acquires row-level locks on [FirstAdmin] rows matching the [where] expression.
  Future<void> lockRows(
    _is.DatabaseSession session, {
    required _is.WhereExpressionBuilder<FirstAdminTable> where,
    required _is.LockMode lockMode,
    required _is.Transaction transaction,
    _is.LockBehavior lockBehavior = _is.LockBehavior.wait,
  }) async {
    return session.db.lockRows<FirstAdmin>(
      where: where(FirstAdmin.t),
      lockMode: lockMode,
      lockBehavior: lockBehavior,
      transaction: transaction,
    );
  }
}
