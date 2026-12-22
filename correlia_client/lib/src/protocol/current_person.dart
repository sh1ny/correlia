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
import 'person_role.dart' as _isjavg78;

/// The signed-in person, as the server sees them now.
abstract class CurrentPerson
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  CurrentPerson._({
    required this.id,
    required this.email,
    required this.role,
  });

  factory CurrentPerson({
    required _isc.UuidValue id,
    required String email,
    required _isjavg78.PersonRole role,
  }) = _CurrentPersonImpl;

  factory CurrentPerson.fromJson(Map<String, dynamic> jsonSerialization) {
    return CurrentPerson(
      id: _isc.UuidValueJsonExtension.fromJson(jsonSerialization['id']),
      email: jsonSerialization['email'] as String,
      role: _isjavg78.PersonRole.fromJson(
        (jsonSerialization['role'] as String),
      ),
    );
  }

  _isc.UuidValue id;

  String email;

  _isjavg78.PersonRole role;

  /// Returns a shallow copy of this [CurrentPerson]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  CurrentPerson copyWith({
    _isc.UuidValue? id,
    String? email,
    _isjavg78.PersonRole? role,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'CurrentPerson',
      'id': id.toJson(),
      'email': email,
      'role': role.toJson(),
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'CurrentPerson',
      'id': id.toJson(),
      'email': email,
      'role': role.toJson(),
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _CurrentPersonImpl extends CurrentPerson {
  _CurrentPersonImpl({
    required _isc.UuidValue id,
    required String email,
    required _isjavg78.PersonRole role,
  }) : super._(
         id: id,
         email: email,
         role: role,
       );

  /// Returns a shallow copy of this [CurrentPerson]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  CurrentPerson copyWith({
    _isc.UuidValue? id,
    String? email,
    _isjavg78.PersonRole? role,
  }) {
    return CurrentPerson(
      id: id ?? this.id,
      email: email ?? this.email,
      role: role ?? this.role,
    );
  }
}
