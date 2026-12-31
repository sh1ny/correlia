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
import 'console_incident_view.dart' as _iot3u54s;

abstract class ConsoleIncidentSnapshot
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  ConsoleIncidentSnapshot._({
    required this.rows,
    required this.openTotal,
    required this.endedTotal,
    this.matchedOpen,
    this.matchedEnded,
    required this.hiddenOpen,
    required this.hiddenResolved,
    required this.hasRules,
    required this.cursor,
    required this.accessStamp,
  });

  factory ConsoleIncidentSnapshot({
    required List<_iot3u54s.ConsoleIncidentView> rows,
    required int openTotal,
    required int endedTotal,
    int? matchedOpen,
    int? matchedEnded,
    required int hiddenOpen,
    required int hiddenResolved,
    required bool hasRules,
    required String cursor,
    required String accessStamp,
  }) = _ConsoleIncidentSnapshotImpl;

  factory ConsoleIncidentSnapshot.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return ConsoleIncidentSnapshot(
      rows: _iowdjkrj.Protocol()
          .deserialize<List<_iot3u54s.ConsoleIncidentView>>(
            jsonSerialization['rows'],
          ),
      openTotal: jsonSerialization['openTotal'] as int,
      endedTotal: jsonSerialization['endedTotal'] as int,
      matchedOpen: jsonSerialization['matchedOpen'] as int?,
      matchedEnded: jsonSerialization['matchedEnded'] as int?,
      hiddenOpen: jsonSerialization['hiddenOpen'] as int,
      hiddenResolved: jsonSerialization['hiddenResolved'] as int,
      hasRules: _isc.BoolJsonExtension.fromJson(jsonSerialization['hasRules']),
      cursor: jsonSerialization['cursor'] as String,
      accessStamp: jsonSerialization['accessStamp'] as String,
    );
  }

  List<_iot3u54s.ConsoleIncidentView> rows;

  int openTotal;

  int endedTotal;

  /// The open incidents that match the query. Null from an older server.
  int? matchedOpen;

  /// The ended incidents that match the query. Null from an older server.
  int? matchedEnded;

  int hiddenOpen;

  int hiddenResolved;

  bool hasRules;

  String cursor;

  String accessStamp;

  /// Returns a shallow copy of this [ConsoleIncidentSnapshot]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleIncidentSnapshot copyWith({
    List<_iot3u54s.ConsoleIncidentView>? rows,
    int? openTotal,
    int? endedTotal,
    int? matchedOpen,
    int? matchedEnded,
    int? hiddenOpen,
    int? hiddenResolved,
    bool? hasRules,
    String? cursor,
    String? accessStamp,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleIncidentSnapshot',
      'rows': rows.toJson(valueToJson: (v) => v.toJson()),
      'openTotal': openTotal,
      'endedTotal': endedTotal,
      if (matchedOpen != null) 'matchedOpen': matchedOpen,
      if (matchedEnded != null) 'matchedEnded': matchedEnded,
      'hiddenOpen': hiddenOpen,
      'hiddenResolved': hiddenResolved,
      'hasRules': hasRules,
      'cursor': cursor,
      'accessStamp': accessStamp,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleIncidentSnapshot',
      'rows': rows.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      'openTotal': openTotal,
      'endedTotal': endedTotal,
      if (matchedOpen != null) 'matchedOpen': matchedOpen,
      if (matchedEnded != null) 'matchedEnded': matchedEnded,
      'hiddenOpen': hiddenOpen,
      'hiddenResolved': hiddenResolved,
      'hasRules': hasRules,
      'cursor': cursor,
      'accessStamp': accessStamp,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _ConsoleIncidentSnapshotImpl extends ConsoleIncidentSnapshot {
  _ConsoleIncidentSnapshotImpl({
    required List<_iot3u54s.ConsoleIncidentView> rows,
    required int openTotal,
    required int endedTotal,
    int? matchedOpen,
    int? matchedEnded,
    required int hiddenOpen,
    required int hiddenResolved,
    required bool hasRules,
    required String cursor,
    required String accessStamp,
  }) : super._(
         rows: rows,
         openTotal: openTotal,
         endedTotal: endedTotal,
         matchedOpen: matchedOpen,
         matchedEnded: matchedEnded,
         hiddenOpen: hiddenOpen,
         hiddenResolved: hiddenResolved,
         hasRules: hasRules,
         cursor: cursor,
         accessStamp: accessStamp,
       );

  /// Returns a shallow copy of this [ConsoleIncidentSnapshot]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleIncidentSnapshot copyWith({
    List<_iot3u54s.ConsoleIncidentView>? rows,
    int? openTotal,
    int? endedTotal,
    Object? matchedOpen = _Undefined,
    Object? matchedEnded = _Undefined,
    int? hiddenOpen,
    int? hiddenResolved,
    bool? hasRules,
    String? cursor,
    String? accessStamp,
  }) {
    return ConsoleIncidentSnapshot(
      rows: rows ?? this.rows.map((e0) => e0.copyWith()).toList(),
      openTotal: openTotal ?? this.openTotal,
      endedTotal: endedTotal ?? this.endedTotal,
      matchedOpen: matchedOpen is int? ? matchedOpen : this.matchedOpen,
      matchedEnded: matchedEnded is int? ? matchedEnded : this.matchedEnded,
      hiddenOpen: hiddenOpen ?? this.hiddenOpen,
      hiddenResolved: hiddenResolved ?? this.hiddenResolved,
      hasRules: hasRules ?? this.hasRules,
      cursor: cursor ?? this.cursor,
      accessStamp: accessStamp ?? this.accessStamp,
    );
  }
}
