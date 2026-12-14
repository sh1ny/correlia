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

abstract class IncidentOperatorNote
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  IncidentOperatorNote._({
    required this.incidentId,
    required this.version,
    required this.actor,
    required this.createdAt,
    required this.body,
  });

  factory IncidentOperatorNote({
    required String incidentId,
    required String version,
    required String actor,
    required DateTime createdAt,
    required String body,
  }) = _IncidentOperatorNoteImpl;

  factory IncidentOperatorNote.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return IncidentOperatorNote(
      incidentId: jsonSerialization['incidentId'] as String,
      version: jsonSerialization['version'] as String,
      actor: jsonSerialization['actor'] as String,
      createdAt: _isc.DateTimeJsonExtension.fromJson(
        jsonSerialization['createdAt'],
      ),
      body: jsonSerialization['body'] as String,
    );
  }

  String incidentId;

  String version;

  String actor;

  DateTime createdAt;

  String body;

  /// Returns a shallow copy of this [IncidentOperatorNote]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  IncidentOperatorNote copyWith({
    String? incidentId,
    String? version,
    String? actor,
    DateTime? createdAt,
    String? body,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'IncidentOperatorNote',
      'incidentId': incidentId,
      'version': version,
      'actor': actor,
      'createdAt': createdAt.toJson(),
      'body': body,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'IncidentOperatorNote',
      'incidentId': incidentId,
      'version': version,
      'actor': actor,
      'createdAt': createdAt.toJson(),
      'body': body,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _IncidentOperatorNoteImpl extends IncidentOperatorNote {
  _IncidentOperatorNoteImpl({
    required String incidentId,
    required String version,
    required String actor,
    required DateTime createdAt,
    required String body,
  }) : super._(
         incidentId: incidentId,
         version: version,
         actor: actor,
         createdAt: createdAt,
         body: body,
       );

  /// Returns a shallow copy of this [IncidentOperatorNote]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  IncidentOperatorNote copyWith({
    String? incidentId,
    String? version,
    String? actor,
    DateTime? createdAt,
    String? body,
  }) {
    return IncidentOperatorNote(
      incidentId: incidentId ?? this.incidentId,
      version: version ?? this.version,
      actor: actor ?? this.actor,
      createdAt: createdAt ?? this.createdAt,
      body: body ?? this.body,
    );
  }
}
