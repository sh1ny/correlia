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
import 'package:serverpod_client/serverpod_client.dart' as _isc;

abstract class ConsoleIncidentChange
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  ConsoleIncidentChange._({
    required this.incidentId,
    required this.incidentVersion,
    required this.kind,
    this.relatedIncidentId,
    required this.occurredAt,
  });

  factory ConsoleIncidentChange({
    required String incidentId,
    required String incidentVersion,
    required String kind,
    String? relatedIncidentId,
    required DateTime occurredAt,
  }) = _ConsoleIncidentChangeImpl;

  factory ConsoleIncidentChange.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return ConsoleIncidentChange(
      incidentId: jsonSerialization['incidentId'] as String,
      incidentVersion: jsonSerialization['incidentVersion'] as String,
      kind: jsonSerialization['kind'] as String,
      relatedIncidentId: jsonSerialization['relatedIncidentId'] as String?,
      occurredAt: _isc.DateTimeJsonExtension.fromJson(
        jsonSerialization['occurredAt'],
      ),
    );
  }

  String incidentId;

  String incidentVersion;

  String kind;

  String? relatedIncidentId;

  DateTime occurredAt;

  /// Returns a shallow copy of this [ConsoleIncidentChange]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleIncidentChange copyWith({
    String? incidentId,
    String? incidentVersion,
    String? kind,
    String? relatedIncidentId,
    DateTime? occurredAt,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleIncidentChange',
      'incidentId': incidentId,
      'incidentVersion': incidentVersion,
      'kind': kind,
      if (relatedIncidentId != null) 'relatedIncidentId': relatedIncidentId,
      'occurredAt': occurredAt.toJson(),
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleIncidentChange',
      'incidentId': incidentId,
      'incidentVersion': incidentVersion,
      'kind': kind,
      if (relatedIncidentId != null) 'relatedIncidentId': relatedIncidentId,
      'occurredAt': occurredAt.toJson(),
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _ConsoleIncidentChangeImpl extends ConsoleIncidentChange {
  _ConsoleIncidentChangeImpl({
    required String incidentId,
    required String incidentVersion,
    required String kind,
    String? relatedIncidentId,
    required DateTime occurredAt,
  }) : super._(
         incidentId: incidentId,
         incidentVersion: incidentVersion,
         kind: kind,
         relatedIncidentId: relatedIncidentId,
         occurredAt: occurredAt,
       );

  /// Returns a shallow copy of this [ConsoleIncidentChange]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleIncidentChange copyWith({
    String? incidentId,
    String? incidentVersion,
    String? kind,
    Object? relatedIncidentId = _Undefined,
    DateTime? occurredAt,
  }) {
    return ConsoleIncidentChange(
      incidentId: incidentId ?? this.incidentId,
      incidentVersion: incidentVersion ?? this.incidentVersion,
      kind: kind ?? this.kind,
      relatedIncidentId: relatedIncidentId is String?
          ? relatedIncidentId
          : this.relatedIncidentId,
      occurredAt: occurredAt ?? this.occurredAt,
    );
  }
}
