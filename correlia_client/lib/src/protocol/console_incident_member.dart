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

abstract class ConsoleIncidentMember
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  ConsoleIncidentMember._({
    required this.alertId,
    required this.active,
    required this.severity,
    this.summary,
    this.source,
    this.sourceName,
    this.sourceUrl,
    required this.firstJoined,
    required this.lastJoined,
    required this.rejoined,
    this.leftAt,
    this.departure,
    this.departureIncidentId,
    required this.alsoIn,
  });

  factory ConsoleIncidentMember({
    required String alertId,
    required bool active,
    required String severity,
    String? summary,
    String? source,
    String? sourceName,
    String? sourceUrl,
    required DateTime firstJoined,
    required DateTime lastJoined,
    required bool rejoined,
    DateTime? leftAt,
    String? departure,
    String? departureIncidentId,
    required List<String> alsoIn,
  }) = _ConsoleIncidentMemberImpl;

  factory ConsoleIncidentMember.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return ConsoleIncidentMember(
      alertId: jsonSerialization['alertId'] as String,
      active: _isc.BoolJsonExtension.fromJson(jsonSerialization['active']),
      severity: jsonSerialization['severity'] as String,
      summary: jsonSerialization['summary'] as String?,
      source: jsonSerialization['source'] as String?,
      sourceName: jsonSerialization['sourceName'] as String?,
      sourceUrl: jsonSerialization['sourceUrl'] as String?,
      firstJoined: _isc.DateTimeJsonExtension.fromJson(
        jsonSerialization['firstJoined'],
      ),
      lastJoined: _isc.DateTimeJsonExtension.fromJson(
        jsonSerialization['lastJoined'],
      ),
      rejoined: _isc.BoolJsonExtension.fromJson(jsonSerialization['rejoined']),
      leftAt: jsonSerialization['leftAt'] == null
          ? null
          : _isc.DateTimeJsonExtension.fromJson(jsonSerialization['leftAt']),
      departure: jsonSerialization['departure'] as String?,
      departureIncidentId: jsonSerialization['departureIncidentId'] as String?,
      alsoIn: _iowdjkrj.Protocol().deserialize<List<String>>(
        jsonSerialization['alsoIn'],
      ),
    );
  }

  String alertId;

  bool active;

  String severity;

  String? summary;

  String? source;

  String? sourceName;

  String? sourceUrl;

  DateTime firstJoined;

  DateTime lastJoined;

  bool rejoined;

  DateTime? leftAt;

  String? departure;

  String? departureIncidentId;

  List<String> alsoIn;

  /// Returns a shallow copy of this [ConsoleIncidentMember]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleIncidentMember copyWith({
    String? alertId,
    bool? active,
    String? severity,
    String? summary,
    String? source,
    String? sourceName,
    String? sourceUrl,
    DateTime? firstJoined,
    DateTime? lastJoined,
    bool? rejoined,
    DateTime? leftAt = const _isc.$UndefinedDateTime(),
    String? departure,
    String? departureIncidentId,
    List<String>? alsoIn,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleIncidentMember',
      'alertId': alertId,
      'active': active,
      'severity': severity,
      if (summary != null) 'summary': summary,
      if (source != null) 'source': source,
      if (sourceName != null) 'sourceName': sourceName,
      if (sourceUrl != null) 'sourceUrl': sourceUrl,
      'firstJoined': firstJoined.toJson(),
      'lastJoined': lastJoined.toJson(),
      'rejoined': rejoined,
      if (leftAt != null) 'leftAt': leftAt?.toJson(),
      if (departure != null) 'departure': departure,
      if (departureIncidentId != null)
        'departureIncidentId': departureIncidentId,
      'alsoIn': alsoIn.toJson(),
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleIncidentMember',
      'alertId': alertId,
      'active': active,
      'severity': severity,
      if (summary != null) 'summary': summary,
      if (source != null) 'source': source,
      if (sourceName != null) 'sourceName': sourceName,
      if (sourceUrl != null) 'sourceUrl': sourceUrl,
      'firstJoined': firstJoined.toJson(),
      'lastJoined': lastJoined.toJson(),
      'rejoined': rejoined,
      if (leftAt != null) 'leftAt': leftAt?.toJson(),
      if (departure != null) 'departure': departure,
      if (departureIncidentId != null)
        'departureIncidentId': departureIncidentId,
      'alsoIn': alsoIn.toJson(),
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _ConsoleIncidentMemberImpl extends ConsoleIncidentMember {
  _ConsoleIncidentMemberImpl({
    required String alertId,
    required bool active,
    required String severity,
    String? summary,
    String? source,
    String? sourceName,
    String? sourceUrl,
    required DateTime firstJoined,
    required DateTime lastJoined,
    required bool rejoined,
    DateTime? leftAt,
    String? departure,
    String? departureIncidentId,
    required List<String> alsoIn,
  }) : super._(
         alertId: alertId,
         active: active,
         severity: severity,
         summary: summary,
         source: source,
         sourceName: sourceName,
         sourceUrl: sourceUrl,
         firstJoined: firstJoined,
         lastJoined: lastJoined,
         rejoined: rejoined,
         leftAt: leftAt,
         departure: departure,
         departureIncidentId: departureIncidentId,
         alsoIn: alsoIn,
       );

  /// Returns a shallow copy of this [ConsoleIncidentMember]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleIncidentMember copyWith({
    String? alertId,
    bool? active,
    String? severity,
    Object? summary = _Undefined,
    Object? source = _Undefined,
    Object? sourceName = _Undefined,
    Object? sourceUrl = _Undefined,
    DateTime? firstJoined,
    DateTime? lastJoined,
    bool? rejoined,
    DateTime? leftAt = const _isc.$UndefinedDateTime(),
    Object? departure = _Undefined,
    Object? departureIncidentId = _Undefined,
    List<String>? alsoIn,
  }) {
    return ConsoleIncidentMember(
      alertId: alertId ?? this.alertId,
      active: active ?? this.active,
      severity: severity ?? this.severity,
      summary: summary is String? ? summary : this.summary,
      source: source is String? ? source : this.source,
      sourceName: sourceName is String? ? sourceName : this.sourceName,
      sourceUrl: sourceUrl is String? ? sourceUrl : this.sourceUrl,
      firstJoined: firstJoined ?? this.firstJoined,
      lastJoined: lastJoined ?? this.lastJoined,
      rejoined: rejoined ?? this.rejoined,
      leftAt: leftAt is _isc.UndefinedSentinel ? this.leftAt : leftAt,
      departure: departure is String? ? departure : this.departure,
      departureIncidentId: departureIncidentId is String?
          ? departureIncidentId
          : this.departureIncidentId,
      alsoIn: alsoIn ?? this.alsoIn.map((e0) => e0).toList(),
    );
  }
}
