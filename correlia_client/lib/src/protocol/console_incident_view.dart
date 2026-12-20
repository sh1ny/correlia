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
import 'package:correlia_client/src/protocol/protocol.dart' as _iowdjkrj;
import 'package:serverpod_client/serverpod_client.dart' as _isc;
import 'console_actor.dart' as _idc37fao;
import 'console_incident_part.dart' as _il98gud7;

abstract class ConsoleIncidentView
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  ConsoleIncidentView._({
    required this.id,
    required this.version,
    required this.status,
    required this.ruleId,
    this.ruleState,
    this.namespace,
    required this.parts,
    this.currentSeverity,
    this.peakSeverity,
    this.owner,
    this.acknowledgedAt,
    required this.firing,
    this.firingAtClose,
    required this.members,
    required this.openedAt,
    this.resolvedAt,
    this.closedAt,
    this.closedBy,
    this.lastChange,
    this.reopenedAt,
    this.previousResolveAt,
    required this.wasReopened,
    required this.reopenSeconds,
    required this.canReopen,
    this.capSeconds,
    this.admissionEnd,
    this.splitFrom,
    this.splitBy,
    this.mergedInto,
    this.mergedMembers,
  });

  factory ConsoleIncidentView({
    required String id,
    required String version,
    required String status,
    required String ruleId,
    String? ruleState,
    String? namespace,
    required List<_il98gud7.ConsoleIncidentPart> parts,
    String? currentSeverity,
    String? peakSeverity,
    _idc37fao.ConsoleActor? owner,
    DateTime? acknowledgedAt,
    required int firing,
    int? firingAtClose,
    required int members,
    required DateTime openedAt,
    DateTime? resolvedAt,
    DateTime? closedAt,
    _idc37fao.ConsoleActor? closedBy,
    DateTime? lastChange,
    DateTime? reopenedAt,
    DateTime? previousResolveAt,
    required bool wasReopened,
    required int reopenSeconds,
    required bool canReopen,
    int? capSeconds,
    String? admissionEnd,
    String? splitFrom,
    _idc37fao.ConsoleActor? splitBy,
    String? mergedInto,
    int? mergedMembers,
  }) = _ConsoleIncidentViewImpl;

  factory ConsoleIncidentView.fromJson(Map<String, dynamic> jsonSerialization) {
    return ConsoleIncidentView(
      id: jsonSerialization['id'] as String,
      version: jsonSerialization['version'] as String,
      status: jsonSerialization['status'] as String,
      ruleId: jsonSerialization['ruleId'] as String,
      ruleState: jsonSerialization['ruleState'] as String?,
      namespace: jsonSerialization['namespace'] as String?,
      parts: _iowdjkrj.Protocol()
          .deserialize<List<_il98gud7.ConsoleIncidentPart>>(
            jsonSerialization['parts'],
          ),
      currentSeverity: jsonSerialization['currentSeverity'] as String?,
      peakSeverity: jsonSerialization['peakSeverity'] as String?,
      owner: jsonSerialization['owner'] == null
          ? null
          : _iowdjkrj.Protocol().deserialize<_idc37fao.ConsoleActor>(
              jsonSerialization['owner'],
            ),
      acknowledgedAt: jsonSerialization['acknowledgedAt'] == null
          ? null
          : _isc.DateTimeJsonExtension.fromJson(
              jsonSerialization['acknowledgedAt'],
            ),
      firing: jsonSerialization['firing'] as int,
      firingAtClose: jsonSerialization['firingAtClose'] as int?,
      members: jsonSerialization['members'] as int,
      openedAt: _isc.DateTimeJsonExtension.fromJson(
        jsonSerialization['openedAt'],
      ),
      resolvedAt: jsonSerialization['resolvedAt'] == null
          ? null
          : _isc.DateTimeJsonExtension.fromJson(
              jsonSerialization['resolvedAt'],
            ),
      closedAt: jsonSerialization['closedAt'] == null
          ? null
          : _isc.DateTimeJsonExtension.fromJson(jsonSerialization['closedAt']),
      closedBy: jsonSerialization['closedBy'] == null
          ? null
          : _iowdjkrj.Protocol().deserialize<_idc37fao.ConsoleActor>(
              jsonSerialization['closedBy'],
            ),
      lastChange: jsonSerialization['lastChange'] == null
          ? null
          : _isc.DateTimeJsonExtension.fromJson(
              jsonSerialization['lastChange'],
            ),
      reopenedAt: jsonSerialization['reopenedAt'] == null
          ? null
          : _isc.DateTimeJsonExtension.fromJson(
              jsonSerialization['reopenedAt'],
            ),
      previousResolveAt: jsonSerialization['previousResolveAt'] == null
          ? null
          : _isc.DateTimeJsonExtension.fromJson(
              jsonSerialization['previousResolveAt'],
            ),
      wasReopened: _isc.BoolJsonExtension.fromJson(
        jsonSerialization['wasReopened'],
      ),
      reopenSeconds: jsonSerialization['reopenSeconds'] as int,
      canReopen: _isc.BoolJsonExtension.fromJson(
        jsonSerialization['canReopen'],
      ),
      capSeconds: jsonSerialization['capSeconds'] as int?,
      admissionEnd: jsonSerialization['admissionEnd'] as String?,
      splitFrom: jsonSerialization['splitFrom'] as String?,
      splitBy: jsonSerialization['splitBy'] == null
          ? null
          : _iowdjkrj.Protocol().deserialize<_idc37fao.ConsoleActor>(
              jsonSerialization['splitBy'],
            ),
      mergedInto: jsonSerialization['mergedInto'] as String?,
      mergedMembers: jsonSerialization['mergedMembers'] as int?,
    );
  }

  String id;

  String version;

  String status;

  String ruleId;

  String? ruleState;

  String? namespace;

  List<_il98gud7.ConsoleIncidentPart> parts;

  String? currentSeverity;

  String? peakSeverity;

  _idc37fao.ConsoleActor? owner;

  DateTime? acknowledgedAt;

  int firing;

  int? firingAtClose;

  int members;

  DateTime openedAt;

  DateTime? resolvedAt;

  DateTime? closedAt;

  _idc37fao.ConsoleActor? closedBy;

  DateTime? lastChange;

  DateTime? reopenedAt;

  DateTime? previousResolveAt;

  bool wasReopened;

  int reopenSeconds;

  bool canReopen;

  int? capSeconds;

  String? admissionEnd;

  String? splitFrom;

  _idc37fao.ConsoleActor? splitBy;

  String? mergedInto;

  int? mergedMembers;

  /// Returns a shallow copy of this [ConsoleIncidentView]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleIncidentView copyWith({
    String? id,
    String? version,
    String? status,
    String? ruleId,
    String? ruleState,
    String? namespace,
    List<_il98gud7.ConsoleIncidentPart>? parts,
    String? currentSeverity,
    String? peakSeverity,
    _idc37fao.ConsoleActor? owner = const _UndefinedConsoleIncidentView$owner(),
    DateTime? acknowledgedAt = const _isc.$UndefinedDateTime(),
    int? firing,
    int? firingAtClose,
    int? members,
    DateTime? openedAt,
    DateTime? resolvedAt = const _isc.$UndefinedDateTime(),
    DateTime? closedAt = const _isc.$UndefinedDateTime(),
    _idc37fao.ConsoleActor? closedBy =
        const _UndefinedConsoleIncidentView$owner(),
    DateTime? lastChange = const _isc.$UndefinedDateTime(),
    DateTime? reopenedAt = const _isc.$UndefinedDateTime(),
    DateTime? previousResolveAt = const _isc.$UndefinedDateTime(),
    bool? wasReopened,
    int? reopenSeconds,
    bool? canReopen,
    int? capSeconds,
    String? admissionEnd,
    String? splitFrom,
    _idc37fao.ConsoleActor? splitBy =
        const _UndefinedConsoleIncidentView$owner(),
    String? mergedInto,
    int? mergedMembers,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleIncidentView',
      'id': id,
      'version': version,
      'status': status,
      'ruleId': ruleId,
      if (ruleState != null) 'ruleState': ruleState,
      if (namespace != null) 'namespace': namespace,
      'parts': parts.toJson(valueToJson: (v) => v.toJson()),
      if (currentSeverity != null) 'currentSeverity': currentSeverity,
      if (peakSeverity != null) 'peakSeverity': peakSeverity,
      if (owner != null) 'owner': owner?.toJson(),
      if (acknowledgedAt != null) 'acknowledgedAt': acknowledgedAt?.toJson(),
      'firing': firing,
      if (firingAtClose != null) 'firingAtClose': firingAtClose,
      'members': members,
      'openedAt': openedAt.toJson(),
      if (resolvedAt != null) 'resolvedAt': resolvedAt?.toJson(),
      if (closedAt != null) 'closedAt': closedAt?.toJson(),
      if (closedBy != null) 'closedBy': closedBy?.toJson(),
      if (lastChange != null) 'lastChange': lastChange?.toJson(),
      if (reopenedAt != null) 'reopenedAt': reopenedAt?.toJson(),
      if (previousResolveAt != null)
        'previousResolveAt': previousResolveAt?.toJson(),
      'wasReopened': wasReopened,
      'reopenSeconds': reopenSeconds,
      'canReopen': canReopen,
      if (capSeconds != null) 'capSeconds': capSeconds,
      if (admissionEnd != null) 'admissionEnd': admissionEnd,
      if (splitFrom != null) 'splitFrom': splitFrom,
      if (splitBy != null) 'splitBy': splitBy?.toJson(),
      if (mergedInto != null) 'mergedInto': mergedInto,
      if (mergedMembers != null) 'mergedMembers': mergedMembers,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleIncidentView',
      'id': id,
      'version': version,
      'status': status,
      'ruleId': ruleId,
      if (ruleState != null) 'ruleState': ruleState,
      if (namespace != null) 'namespace': namespace,
      'parts': parts.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      if (currentSeverity != null) 'currentSeverity': currentSeverity,
      if (peakSeverity != null) 'peakSeverity': peakSeverity,
      if (owner != null) 'owner': owner?.toJsonForProtocol(),
      if (acknowledgedAt != null) 'acknowledgedAt': acknowledgedAt?.toJson(),
      'firing': firing,
      if (firingAtClose != null) 'firingAtClose': firingAtClose,
      'members': members,
      'openedAt': openedAt.toJson(),
      if (resolvedAt != null) 'resolvedAt': resolvedAt?.toJson(),
      if (closedAt != null) 'closedAt': closedAt?.toJson(),
      if (closedBy != null) 'closedBy': closedBy?.toJsonForProtocol(),
      if (lastChange != null) 'lastChange': lastChange?.toJson(),
      if (reopenedAt != null) 'reopenedAt': reopenedAt?.toJson(),
      if (previousResolveAt != null)
        'previousResolveAt': previousResolveAt?.toJson(),
      'wasReopened': wasReopened,
      'reopenSeconds': reopenSeconds,
      'canReopen': canReopen,
      if (capSeconds != null) 'capSeconds': capSeconds,
      if (admissionEnd != null) 'admissionEnd': admissionEnd,
      if (splitFrom != null) 'splitFrom': splitFrom,
      if (splitBy != null) 'splitBy': splitBy?.toJsonForProtocol(),
      if (mergedInto != null) 'mergedInto': mergedInto,
      if (mergedMembers != null) 'mergedMembers': mergedMembers,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _UndefinedConsoleIncidentView$owner extends _isc.UndefinedSentinel
    implements _idc37fao.ConsoleActor {
  const _UndefinedConsoleIncidentView$owner();
}

class _ConsoleIncidentViewImpl extends ConsoleIncidentView {
  _ConsoleIncidentViewImpl({
    required String id,
    required String version,
    required String status,
    required String ruleId,
    String? ruleState,
    String? namespace,
    required List<_il98gud7.ConsoleIncidentPart> parts,
    String? currentSeverity,
    String? peakSeverity,
    _idc37fao.ConsoleActor? owner,
    DateTime? acknowledgedAt,
    required int firing,
    int? firingAtClose,
    required int members,
    required DateTime openedAt,
    DateTime? resolvedAt,
    DateTime? closedAt,
    _idc37fao.ConsoleActor? closedBy,
    DateTime? lastChange,
    DateTime? reopenedAt,
    DateTime? previousResolveAt,
    required bool wasReopened,
    required int reopenSeconds,
    required bool canReopen,
    int? capSeconds,
    String? admissionEnd,
    String? splitFrom,
    _idc37fao.ConsoleActor? splitBy,
    String? mergedInto,
    int? mergedMembers,
  }) : super._(
         id: id,
         version: version,
         status: status,
         ruleId: ruleId,
         ruleState: ruleState,
         namespace: namespace,
         parts: parts,
         currentSeverity: currentSeverity,
         peakSeverity: peakSeverity,
         owner: owner,
         acknowledgedAt: acknowledgedAt,
         firing: firing,
         firingAtClose: firingAtClose,
         members: members,
         openedAt: openedAt,
         resolvedAt: resolvedAt,
         closedAt: closedAt,
         closedBy: closedBy,
         lastChange: lastChange,
         reopenedAt: reopenedAt,
         previousResolveAt: previousResolveAt,
         wasReopened: wasReopened,
         reopenSeconds: reopenSeconds,
         canReopen: canReopen,
         capSeconds: capSeconds,
         admissionEnd: admissionEnd,
         splitFrom: splitFrom,
         splitBy: splitBy,
         mergedInto: mergedInto,
         mergedMembers: mergedMembers,
       );

  /// Returns a shallow copy of this [ConsoleIncidentView]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleIncidentView copyWith({
    String? id,
    String? version,
    String? status,
    String? ruleId,
    Object? ruleState = _Undefined,
    Object? namespace = _Undefined,
    List<_il98gud7.ConsoleIncidentPart>? parts,
    Object? currentSeverity = _Undefined,
    Object? peakSeverity = _Undefined,
    _idc37fao.ConsoleActor? owner = const _UndefinedConsoleIncidentView$owner(),
    DateTime? acknowledgedAt = const _isc.$UndefinedDateTime(),
    int? firing,
    Object? firingAtClose = _Undefined,
    int? members,
    DateTime? openedAt,
    DateTime? resolvedAt = const _isc.$UndefinedDateTime(),
    DateTime? closedAt = const _isc.$UndefinedDateTime(),
    _idc37fao.ConsoleActor? closedBy =
        const _UndefinedConsoleIncidentView$owner(),
    DateTime? lastChange = const _isc.$UndefinedDateTime(),
    DateTime? reopenedAt = const _isc.$UndefinedDateTime(),
    DateTime? previousResolveAt = const _isc.$UndefinedDateTime(),
    bool? wasReopened,
    int? reopenSeconds,
    bool? canReopen,
    Object? capSeconds = _Undefined,
    Object? admissionEnd = _Undefined,
    Object? splitFrom = _Undefined,
    _idc37fao.ConsoleActor? splitBy =
        const _UndefinedConsoleIncidentView$owner(),
    Object? mergedInto = _Undefined,
    Object? mergedMembers = _Undefined,
  }) {
    return ConsoleIncidentView(
      id: id ?? this.id,
      version: version ?? this.version,
      status: status ?? this.status,
      ruleId: ruleId ?? this.ruleId,
      ruleState: ruleState is String? ? ruleState : this.ruleState,
      namespace: namespace is String? ? namespace : this.namespace,
      parts: parts ?? this.parts.map((e0) => e0.copyWith()).toList(),
      currentSeverity: currentSeverity is String?
          ? currentSeverity
          : this.currentSeverity,
      peakSeverity: peakSeverity is String? ? peakSeverity : this.peakSeverity,
      owner: owner is _isc.UndefinedSentinel ? this.owner?.copyWith() : owner,
      acknowledgedAt: acknowledgedAt is _isc.UndefinedSentinel
          ? this.acknowledgedAt
          : acknowledgedAt,
      firing: firing ?? this.firing,
      firingAtClose: firingAtClose is int? ? firingAtClose : this.firingAtClose,
      members: members ?? this.members,
      openedAt: openedAt ?? this.openedAt,
      resolvedAt: resolvedAt is _isc.UndefinedSentinel
          ? this.resolvedAt
          : resolvedAt,
      closedAt: closedAt is _isc.UndefinedSentinel ? this.closedAt : closedAt,
      closedBy: closedBy is _isc.UndefinedSentinel
          ? this.closedBy?.copyWith()
          : closedBy,
      lastChange: lastChange is _isc.UndefinedSentinel
          ? this.lastChange
          : lastChange,
      reopenedAt: reopenedAt is _isc.UndefinedSentinel
          ? this.reopenedAt
          : reopenedAt,
      previousResolveAt: previousResolveAt is _isc.UndefinedSentinel
          ? this.previousResolveAt
          : previousResolveAt,
      wasReopened: wasReopened ?? this.wasReopened,
      reopenSeconds: reopenSeconds ?? this.reopenSeconds,
      canReopen: canReopen ?? this.canReopen,
      capSeconds: capSeconds is int? ? capSeconds : this.capSeconds,
      admissionEnd: admissionEnd is String? ? admissionEnd : this.admissionEnd,
      splitFrom: splitFrom is String? ? splitFrom : this.splitFrom,
      splitBy: splitBy is _isc.UndefinedSentinel
          ? this.splitBy?.copyWith()
          : splitBy,
      mergedInto: mergedInto is String? ? mergedInto : this.mergedInto,
      mergedMembers: mergedMembers is int? ? mergedMembers : this.mergedMembers,
    );
  }
}
