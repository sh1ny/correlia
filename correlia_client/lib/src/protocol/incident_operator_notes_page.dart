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
import 'incident_operator_note.dart' as _ihyy0mf2;

abstract class IncidentOperatorNotesPage
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  IncidentOperatorNotesPage._({
    required this.notes,
    this.nextVersion,
  });

  factory IncidentOperatorNotesPage({
    required List<_ihyy0mf2.IncidentOperatorNote> notes,
    String? nextVersion,
  }) = _IncidentOperatorNotesPageImpl;

  factory IncidentOperatorNotesPage.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return IncidentOperatorNotesPage(
      notes: _iowdjkrj.Protocol()
          .deserialize<List<_ihyy0mf2.IncidentOperatorNote>>(
            jsonSerialization['notes'],
          ),
      nextVersion: jsonSerialization['nextVersion'] as String?,
    );
  }

  List<_ihyy0mf2.IncidentOperatorNote> notes;

  String? nextVersion;

  /// Returns a shallow copy of this [IncidentOperatorNotesPage]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  IncidentOperatorNotesPage copyWith({
    List<_ihyy0mf2.IncidentOperatorNote>? notes,
    String? nextVersion,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'IncidentOperatorNotesPage',
      'notes': notes.toJson(valueToJson: (v) => v.toJson()),
      if (nextVersion != null) 'nextVersion': nextVersion,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'IncidentOperatorNotesPage',
      'notes': notes.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      if (nextVersion != null) 'nextVersion': nextVersion,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _IncidentOperatorNotesPageImpl extends IncidentOperatorNotesPage {
  _IncidentOperatorNotesPageImpl({
    required List<_ihyy0mf2.IncidentOperatorNote> notes,
    String? nextVersion,
  }) : super._(
         notes: notes,
         nextVersion: nextVersion,
       );

  /// Returns a shallow copy of this [IncidentOperatorNotesPage]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  IncidentOperatorNotesPage copyWith({
    List<_ihyy0mf2.IncidentOperatorNote>? notes,
    Object? nextVersion = _Undefined,
  }) {
    return IncidentOperatorNotesPage(
      notes: notes ?? this.notes.map((e0) => e0.copyWith()).toList(),
      nextVersion: nextVersion is String? ? nextVersion : this.nextVersion,
    );
  }
}
