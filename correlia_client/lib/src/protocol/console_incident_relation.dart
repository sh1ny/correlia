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

abstract class ConsoleIncidentRelation
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  ConsoleIncidentRelation._({
    required this.incidentId,
    required this.kind,
    required this.outgoing,
    required this.crossed,
    required this.occurredAt,
    required this.openedAt,
  });

  factory ConsoleIncidentRelation({
    required String incidentId,
    required String kind,
    required bool outgoing,
    required bool crossed,
    required DateTime occurredAt,
    required DateTime openedAt,
  }) = _ConsoleIncidentRelationImpl;

  factory ConsoleIncidentRelation.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return ConsoleIncidentRelation(
      incidentId: jsonSerialization['incidentId'] as String,
      kind: jsonSerialization['kind'] as String,
      outgoing: _isc.BoolJsonExtension.fromJson(jsonSerialization['outgoing']),
      crossed: _isc.BoolJsonExtension.fromJson(jsonSerialization['crossed']),
      occurredAt: _isc.DateTimeJsonExtension.fromJson(
        jsonSerialization['occurredAt'],
      ),
      openedAt: _isc.DateTimeJsonExtension.fromJson(
        jsonSerialization['openedAt'],
      ),
    );
  }

  String incidentId;

  String kind;

  bool outgoing;

  bool crossed;

  DateTime occurredAt;

  DateTime openedAt;

  /// Returns a shallow copy of this [ConsoleIncidentRelation]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleIncidentRelation copyWith({
    String? incidentId,
    String? kind,
    bool? outgoing,
    bool? crossed,
    DateTime? occurredAt,
    DateTime? openedAt,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleIncidentRelation',
      'incidentId': incidentId,
      'kind': kind,
      'outgoing': outgoing,
      'crossed': crossed,
      'occurredAt': occurredAt.toJson(),
      'openedAt': openedAt.toJson(),
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleIncidentRelation',
      'incidentId': incidentId,
      'kind': kind,
      'outgoing': outgoing,
      'crossed': crossed,
      'occurredAt': occurredAt.toJson(),
      'openedAt': openedAt.toJson(),
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _ConsoleIncidentRelationImpl extends ConsoleIncidentRelation {
  _ConsoleIncidentRelationImpl({
    required String incidentId,
    required String kind,
    required bool outgoing,
    required bool crossed,
    required DateTime occurredAt,
    required DateTime openedAt,
  }) : super._(
         incidentId: incidentId,
         kind: kind,
         outgoing: outgoing,
         crossed: crossed,
         occurredAt: occurredAt,
         openedAt: openedAt,
       );

  /// Returns a shallow copy of this [ConsoleIncidentRelation]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleIncidentRelation copyWith({
    String? incidentId,
    String? kind,
    bool? outgoing,
    bool? crossed,
    DateTime? occurredAt,
    DateTime? openedAt,
  }) {
    return ConsoleIncidentRelation(
      incidentId: incidentId ?? this.incidentId,
      kind: kind ?? this.kind,
      outgoing: outgoing ?? this.outgoing,
      crossed: crossed ?? this.crossed,
      occurredAt: occurredAt ?? this.occurredAt,
      openedAt: openedAt ?? this.openedAt,
    );
  }
}
