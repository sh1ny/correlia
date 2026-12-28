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

/// A person with a role in one team.
abstract class TeamMemberInfo
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  TeamMemberInfo._({
    required this.personId,
    required this.email,
    required this.role,
  });

  factory TeamMemberInfo({
    required String personId,
    required String email,
    required String role,
  }) = _TeamMemberInfoImpl;

  factory TeamMemberInfo.fromJson(Map<String, dynamic> jsonSerialization) {
    return TeamMemberInfo(
      personId: jsonSerialization['personId'] as String,
      email: jsonSerialization['email'] as String,
      role: jsonSerialization['role'] as String,
    );
  }

  String personId;

  String email;

  /// `viewer` or `operator`. Not the installation role.
  String role;

  /// Returns a shallow copy of this [TeamMemberInfo]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  TeamMemberInfo copyWith({
    String? personId,
    String? email,
    String? role,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'TeamMemberInfo',
      'personId': personId,
      'email': email,
      'role': role,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'TeamMemberInfo',
      'personId': personId,
      'email': email,
      'role': role,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _TeamMemberInfoImpl extends TeamMemberInfo {
  _TeamMemberInfoImpl({
    required String personId,
    required String email,
    required String role,
  }) : super._(
         personId: personId,
         email: email,
         role: role,
       );

  /// Returns a shallow copy of this [TeamMemberInfo]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  TeamMemberInfo copyWith({
    String? personId,
    String? email,
    String? role,
  }) {
    return TeamMemberInfo(
      personId: personId ?? this.personId,
      email: email ?? this.email,
      role: role ?? this.role,
    );
  }
}
