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
import 'console_name_choice.dart' as _i1l4j51g;
import 'console_saved_view.dart' as _iul13qe1;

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
    this.summaryMatches,
    this.groupCounts,
    this.selectedNames,
    this.savedViews,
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
    Map<String, bool>? summaryMatches,
    Map<String, int>? groupCounts,
    List<_i1l4j51g.ConsoleNameChoice>? selectedNames,
    List<_iul13qe1.ConsoleSavedView>? savedViews,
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
      summaryMatches: jsonSerialization['summaryMatches'] == null
          ? null
          : _iowdjkrj.Protocol().deserialize<Map<String, bool>>(
              jsonSerialization['summaryMatches'],
            ),
      groupCounts: jsonSerialization['groupCounts'] == null
          ? null
          : _iowdjkrj.Protocol().deserialize<Map<String, int>>(
              jsonSerialization['groupCounts'],
            ),
      selectedNames: jsonSerialization['selectedNames'] == null
          ? null
          : _iowdjkrj.Protocol().deserialize<List<_i1l4j51g.ConsoleNameChoice>>(
              jsonSerialization['selectedNames'],
            ),
      savedViews: jsonSerialization['savedViews'] == null
          ? null
          : _iowdjkrj.Protocol().deserialize<List<_iul13qe1.ConsoleSavedView>>(
              jsonSerialization['savedViews'],
            ),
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

  /// The returned incidents that match by an alert summary alone, by number.
  /// True for a current alert and false for a past one. Null from an older
  /// server, which ignores the text and the opening times of a query.
  Map<String, bool>? summaryMatches;

  /// How many open matches the group of a returned open incident has, by
  /// incident number. Null without grouping and from an older server.
  Map<String, int>? groupCounts;

  /// The current names of the chosen team, owner, rule and source, as far as
  /// the caller may read them. Empty for `mine`, `none`, `free` and `me` alone.
  /// Null without these restrictions and from an older server.
  List<_i1l4j51g.ConsoleNameChoice>? selectedNames;

  /// The caller's own saved views in the order of their names, at most ten.
  /// Null from an older server.
  List<_iul13qe1.ConsoleSavedView>? savedViews;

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
    Map<String, bool>? summaryMatches =
        const _isc.$UndefinedMap<String, bool>(),
    Map<String, int>? groupCounts = const _isc.$UndefinedMap<String, int>(),
    List<_i1l4j51g.ConsoleNameChoice>? selectedNames =
        const _isc.$UndefinedList<_i1l4j51g.ConsoleNameChoice>(),
    List<_iul13qe1.ConsoleSavedView>? savedViews =
        const _isc.$UndefinedList<_iul13qe1.ConsoleSavedView>(),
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
      if (summaryMatches != null) 'summaryMatches': summaryMatches?.toJson(),
      if (groupCounts != null) 'groupCounts': groupCounts?.toJson(),
      if (selectedNames != null)
        'selectedNames': selectedNames?.toJson(valueToJson: (v) => v.toJson()),
      if (savedViews != null)
        'savedViews': savedViews?.toJson(valueToJson: (v) => v.toJson()),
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
      if (summaryMatches != null) 'summaryMatches': summaryMatches?.toJson(),
      if (groupCounts != null) 'groupCounts': groupCounts?.toJson(),
      if (selectedNames != null)
        'selectedNames': selectedNames?.toJson(
          valueToJson: (v) => v.toJsonForProtocol(),
        ),
      if (savedViews != null)
        'savedViews': savedViews?.toJson(
          valueToJson: (v) => v.toJsonForProtocol(),
        ),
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
    Map<String, bool>? summaryMatches,
    Map<String, int>? groupCounts,
    List<_i1l4j51g.ConsoleNameChoice>? selectedNames,
    List<_iul13qe1.ConsoleSavedView>? savedViews,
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
         summaryMatches: summaryMatches,
         groupCounts: groupCounts,
         selectedNames: selectedNames,
         savedViews: savedViews,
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
    Map<String, bool>? summaryMatches =
        const _isc.$UndefinedMap<String, bool>(),
    Map<String, int>? groupCounts = const _isc.$UndefinedMap<String, int>(),
    List<_i1l4j51g.ConsoleNameChoice>? selectedNames =
        const _isc.$UndefinedList<_i1l4j51g.ConsoleNameChoice>(),
    List<_iul13qe1.ConsoleSavedView>? savedViews =
        const _isc.$UndefinedList<_iul13qe1.ConsoleSavedView>(),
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
      summaryMatches: summaryMatches is _isc.UndefinedSentinel
          ? this.summaryMatches?.map(
              (
                key0,
                value0,
              ) => MapEntry(
                key0,
                value0,
              ),
            )
          : summaryMatches,
      groupCounts: groupCounts is _isc.UndefinedSentinel
          ? this.groupCounts?.map(
              (
                key0,
                value0,
              ) => MapEntry(
                key0,
                value0,
              ),
            )
          : groupCounts,
      selectedNames: selectedNames is _isc.UndefinedSentinel
          ? this.selectedNames?.map((e0) => e0.copyWith()).toList()
          : selectedNames,
      savedViews: savedViews is _isc.UndefinedSentinel
          ? this.savedViews?.map((e0) => e0.copyWith()).toList()
          : savedViews,
    );
  }
}
