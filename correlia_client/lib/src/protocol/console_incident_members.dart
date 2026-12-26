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
import 'console_incident_member.dart' as _irvacncc;
import 'console_incident_relation.dart' as _im3jblgo;

abstract class ConsoleIncidentMembers
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  ConsoleIncidentMembers._({
    required this.rows,
    required this.throughPlacement,
    this.nextCursor,
    required this.total,
    required this.firing,
    required this.cohortTotal,
    this.related,
    bool? linkedElsewhere,
  }) : linkedElsewhere = linkedElsewhere ?? false;

  factory ConsoleIncidentMembers({
    required List<_irvacncc.ConsoleIncidentMember> rows,
    required String throughPlacement,
    String? nextCursor,
    required int total,
    required int firing,
    required int cohortTotal,
    List<_im3jblgo.ConsoleIncidentRelation>? related,
    bool? linkedElsewhere,
  }) = _ConsoleIncidentMembersImpl;

  factory ConsoleIncidentMembers.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return ConsoleIncidentMembers(
      rows: _iowdjkrj.Protocol()
          .deserialize<List<_irvacncc.ConsoleIncidentMember>>(
            jsonSerialization['rows'],
          ),
      throughPlacement: jsonSerialization['throughPlacement'] as String,
      nextCursor: jsonSerialization['nextCursor'] as String?,
      total: jsonSerialization['total'] as int,
      firing: jsonSerialization['firing'] as int,
      cohortTotal: jsonSerialization['cohortTotal'] as int,
      related: jsonSerialization['related'] == null
          ? null
          : _iowdjkrj.Protocol()
                .deserialize<List<_im3jblgo.ConsoleIncidentRelation>>(
                  jsonSerialization['related'],
                ),
      linkedElsewhere: jsonSerialization['linkedElsewhere'] == null
          ? null
          : _isc.BoolJsonExtension.fromJson(
              jsonSerialization['linkedElsewhere'],
            ),
    );
  }

  List<_irvacncc.ConsoleIncidentMember> rows;

  String throughPlacement;

  String? nextCursor;

  int total;

  int firing;

  int cohortTotal;

  List<_im3jblgo.ConsoleIncidentRelation>? related;

  /// Whether related leaves out a link to an incident the person may not read.
  bool linkedElsewhere;

  /// Returns a shallow copy of this [ConsoleIncidentMembers]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleIncidentMembers copyWith({
    List<_irvacncc.ConsoleIncidentMember>? rows,
    String? throughPlacement,
    String? nextCursor,
    int? total,
    int? firing,
    int? cohortTotal,
    List<_im3jblgo.ConsoleIncidentRelation>? related =
        const _isc.$UndefinedList<_im3jblgo.ConsoleIncidentRelation>(),
    bool? linkedElsewhere,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleIncidentMembers',
      'rows': rows.toJson(valueToJson: (v) => v.toJson()),
      'throughPlacement': throughPlacement,
      if (nextCursor != null) 'nextCursor': nextCursor,
      'total': total,
      'firing': firing,
      'cohortTotal': cohortTotal,
      if (related != null)
        'related': related?.toJson(valueToJson: (v) => v.toJson()),
      'linkedElsewhere': linkedElsewhere,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleIncidentMembers',
      'rows': rows.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      'throughPlacement': throughPlacement,
      if (nextCursor != null) 'nextCursor': nextCursor,
      'total': total,
      'firing': firing,
      'cohortTotal': cohortTotal,
      if (related != null)
        'related': related?.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      'linkedElsewhere': linkedElsewhere,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _ConsoleIncidentMembersImpl extends ConsoleIncidentMembers {
  _ConsoleIncidentMembersImpl({
    required List<_irvacncc.ConsoleIncidentMember> rows,
    required String throughPlacement,
    String? nextCursor,
    required int total,
    required int firing,
    required int cohortTotal,
    List<_im3jblgo.ConsoleIncidentRelation>? related,
    bool? linkedElsewhere,
  }) : super._(
         rows: rows,
         throughPlacement: throughPlacement,
         nextCursor: nextCursor,
         total: total,
         firing: firing,
         cohortTotal: cohortTotal,
         related: related,
         linkedElsewhere: linkedElsewhere,
       );

  /// Returns a shallow copy of this [ConsoleIncidentMembers]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleIncidentMembers copyWith({
    List<_irvacncc.ConsoleIncidentMember>? rows,
    String? throughPlacement,
    Object? nextCursor = _Undefined,
    int? total,
    int? firing,
    int? cohortTotal,
    List<_im3jblgo.ConsoleIncidentRelation>? related =
        const _isc.$UndefinedList<_im3jblgo.ConsoleIncidentRelation>(),
    bool? linkedElsewhere,
  }) {
    return ConsoleIncidentMembers(
      rows: rows ?? this.rows.map((e0) => e0.copyWith()).toList(),
      throughPlacement: throughPlacement ?? this.throughPlacement,
      nextCursor: nextCursor is String? ? nextCursor : this.nextCursor,
      total: total ?? this.total,
      firing: firing ?? this.firing,
      cohortTotal: cohortTotal ?? this.cohortTotal,
      related: related is _isc.UndefinedSentinel
          ? this.related?.map((e0) => e0.copyWith()).toList()
          : related,
      linkedElsewhere: linkedElsewhere ?? this.linkedElsewhere,
    );
  }
}
