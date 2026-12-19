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

/// The person a session belongs to.
abstract class SignedInPerson
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  SignedInPerson._({
    required this.personId,
    required this.email,
    required this.role,
    required this.sessionHandle,
    required this.installationId,
  });

  factory SignedInPerson({
    required int personId,
    required String email,
    required String role,
    required String sessionHandle,
    required String installationId,
  }) = _SignedInPersonImpl;

  factory SignedInPerson.fromJson(Map<String, dynamic> jsonSerialization) {
    return SignedInPerson(
      personId: jsonSerialization['personId'] as int,
      email: jsonSerialization['email'] as String,
      role: jsonSerialization['role'] as String,
      sessionHandle: jsonSerialization['sessionHandle'] as String,
      installationId: jsonSerialization['installationId'] as String,
    );
  }

  int personId;

  String email;

  String role;

  /// The session's public handle, which the console sends back.
  String sessionHandle;

  /// The installation's id, which a sign-out names (D21).
  String installationId;

  /// Returns a shallow copy of this [SignedInPerson]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  SignedInPerson copyWith({
    int? personId,
    String? email,
    String? role,
    String? sessionHandle,
    String? installationId,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'SignedInPerson',
      'personId': personId,
      'email': email,
      'role': role,
      'sessionHandle': sessionHandle,
      'installationId': installationId,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'SignedInPerson',
      'personId': personId,
      'email': email,
      'role': role,
      'sessionHandle': sessionHandle,
      'installationId': installationId,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _SignedInPersonImpl extends SignedInPerson {
  _SignedInPersonImpl({
    required int personId,
    required String email,
    required String role,
    required String sessionHandle,
    required String installationId,
  }) : super._(
         personId: personId,
         email: email,
         role: role,
         sessionHandle: sessionHandle,
         installationId: installationId,
       );

  /// Returns a shallow copy of this [SignedInPerson]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  SignedInPerson copyWith({
    int? personId,
    String? email,
    String? role,
    String? sessionHandle,
    String? installationId,
  }) {
    return SignedInPerson(
      personId: personId ?? this.personId,
      email: email ?? this.email,
      role: role ?? this.role,
      sessionHandle: sessionHandle ?? this.sessionHandle,
      installationId: installationId ?? this.installationId,
    );
  }
}
