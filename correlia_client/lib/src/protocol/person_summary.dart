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

/// One person in the people list.
abstract class PersonSummary
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  PersonSummary._({
    required this.personId,
    required this.email,
    this.displayName,
    required this.role,
    required this.state,
  });

  factory PersonSummary({
    required int personId,
    required String email,
    String? displayName,
    required String role,
    required String state,
  }) = _PersonSummaryImpl;

  factory PersonSummary.fromJson(Map<String, dynamic> jsonSerialization) {
    return PersonSummary(
      personId: jsonSerialization['personId'] as int,
      email: jsonSerialization['email'] as String,
      displayName: jsonSerialization['displayName'] as String?,
      role: jsonSerialization['role'] as String,
      state: jsonSerialization['state'] as String,
    );
  }

  int personId;

  String email;

  String? displayName;

  String role;

  /// `invited` or `active`.
  String state;

  /// Returns a shallow copy of this [PersonSummary]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  PersonSummary copyWith({
    int? personId,
    String? email,
    String? displayName,
    String? role,
    String? state,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'PersonSummary',
      'personId': personId,
      'email': email,
      if (displayName != null) 'displayName': displayName,
      'role': role,
      'state': state,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'PersonSummary',
      'personId': personId,
      'email': email,
      if (displayName != null) 'displayName': displayName,
      'role': role,
      'state': state,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _PersonSummaryImpl extends PersonSummary {
  _PersonSummaryImpl({
    required int personId,
    required String email,
    String? displayName,
    required String role,
    required String state,
  }) : super._(
         personId: personId,
         email: email,
         displayName: displayName,
         role: role,
         state: state,
       );

  /// Returns a shallow copy of this [PersonSummary]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  PersonSummary copyWith({
    int? personId,
    String? email,
    Object? displayName = _Undefined,
    String? role,
    String? state,
  }) {
    return PersonSummary(
      personId: personId ?? this.personId,
      email: email ?? this.email,
      displayName: displayName is String? ? displayName : this.displayName,
      role: role ?? this.role,
      state: state ?? this.state,
    );
  }
}
