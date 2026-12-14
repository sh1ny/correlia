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

abstract class IncidentActionResult
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  IncidentActionResult._({
    required this.incidentId,
    required this.version,
    this.relatedIncidentId,
    this.relatedVersion,
    this.noteId,
  });

  factory IncidentActionResult({
    required String incidentId,
    required String version,
    String? relatedIncidentId,
    String? relatedVersion,
    String? noteId,
  }) = _IncidentActionResultImpl;

  factory IncidentActionResult.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return IncidentActionResult(
      incidentId: jsonSerialization['incidentId'] as String,
      version: jsonSerialization['version'] as String,
      relatedIncidentId: jsonSerialization['relatedIncidentId'] as String?,
      relatedVersion: jsonSerialization['relatedVersion'] as String?,
      noteId: jsonSerialization['noteId'] as String?,
    );
  }

  String incidentId;

  String version;

  String? relatedIncidentId;

  String? relatedVersion;

  String? noteId;

  /// Returns a shallow copy of this [IncidentActionResult]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  IncidentActionResult copyWith({
    String? incidentId,
    String? version,
    String? relatedIncidentId,
    String? relatedVersion,
    String? noteId,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'IncidentActionResult',
      'incidentId': incidentId,
      'version': version,
      if (relatedIncidentId != null) 'relatedIncidentId': relatedIncidentId,
      if (relatedVersion != null) 'relatedVersion': relatedVersion,
      if (noteId != null) 'noteId': noteId,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'IncidentActionResult',
      'incidentId': incidentId,
      'version': version,
      if (relatedIncidentId != null) 'relatedIncidentId': relatedIncidentId,
      if (relatedVersion != null) 'relatedVersion': relatedVersion,
      if (noteId != null) 'noteId': noteId,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _IncidentActionResultImpl extends IncidentActionResult {
  _IncidentActionResultImpl({
    required String incidentId,
    required String version,
    String? relatedIncidentId,
    String? relatedVersion,
    String? noteId,
  }) : super._(
         incidentId: incidentId,
         version: version,
         relatedIncidentId: relatedIncidentId,
         relatedVersion: relatedVersion,
         noteId: noteId,
       );

  /// Returns a shallow copy of this [IncidentActionResult]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  IncidentActionResult copyWith({
    String? incidentId,
    String? version,
    Object? relatedIncidentId = _Undefined,
    Object? relatedVersion = _Undefined,
    Object? noteId = _Undefined,
  }) {
    return IncidentActionResult(
      incidentId: incidentId ?? this.incidentId,
      version: version ?? this.version,
      relatedIncidentId: relatedIncidentId is String?
          ? relatedIncidentId
          : this.relatedIncidentId,
      relatedVersion: relatedVersion is String?
          ? relatedVersion
          : this.relatedVersion,
      noteId: noteId is String? ? noteId : this.noteId,
    );
  }
}
