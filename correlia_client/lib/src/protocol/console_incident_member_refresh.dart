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

abstract class ConsoleIncidentMemberRefresh
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  ConsoleIncidentMemberRefresh._({
    required this.rows,
    this.related,
    bool? linkedElsewhere,
  }) : linkedElsewhere = linkedElsewhere ?? false;

  factory ConsoleIncidentMemberRefresh({
    required List<_irvacncc.ConsoleIncidentMember> rows,
    List<_im3jblgo.ConsoleIncidentRelation>? related,
    bool? linkedElsewhere,
  }) = _ConsoleIncidentMemberRefreshImpl;

  factory ConsoleIncidentMemberRefresh.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return ConsoleIncidentMemberRefresh(
      rows: _iowdjkrj.Protocol()
          .deserialize<List<_irvacncc.ConsoleIncidentMember>>(
            jsonSerialization['rows'],
          ),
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

  List<_im3jblgo.ConsoleIncidentRelation>? related;

  /// Whether related leaves out a link to an incident the person may not read.
  bool linkedElsewhere;

  /// Returns a shallow copy of this [ConsoleIncidentMemberRefresh]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleIncidentMemberRefresh copyWith({
    List<_irvacncc.ConsoleIncidentMember>? rows,
    List<_im3jblgo.ConsoleIncidentRelation>? related =
        const _isc.$UndefinedList<_im3jblgo.ConsoleIncidentRelation>(),
    bool? linkedElsewhere,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleIncidentMemberRefresh',
      'rows': rows.toJson(valueToJson: (v) => v.toJson()),
      if (related != null)
        'related': related?.toJson(valueToJson: (v) => v.toJson()),
      'linkedElsewhere': linkedElsewhere,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleIncidentMemberRefresh',
      'rows': rows.toJson(valueToJson: (v) => v.toJsonForProtocol()),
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

class _ConsoleIncidentMemberRefreshImpl extends ConsoleIncidentMemberRefresh {
  _ConsoleIncidentMemberRefreshImpl({
    required List<_irvacncc.ConsoleIncidentMember> rows,
    List<_im3jblgo.ConsoleIncidentRelation>? related,
    bool? linkedElsewhere,
  }) : super._(
         rows: rows,
         related: related,
         linkedElsewhere: linkedElsewhere,
       );

  /// Returns a shallow copy of this [ConsoleIncidentMemberRefresh]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleIncidentMemberRefresh copyWith({
    List<_irvacncc.ConsoleIncidentMember>? rows,
    List<_im3jblgo.ConsoleIncidentRelation>? related =
        const _isc.$UndefinedList<_im3jblgo.ConsoleIncidentRelation>(),
    bool? linkedElsewhere,
  }) {
    return ConsoleIncidentMemberRefresh(
      rows: rows ?? this.rows.map((e0) => e0.copyWith()).toList(),
      related: related is _isc.UndefinedSentinel
          ? this.related?.map((e0) => e0.copyWith()).toList()
          : related,
      linkedElsewhere: linkedElsewhere ?? this.linkedElsewhere,
    );
  }
}
