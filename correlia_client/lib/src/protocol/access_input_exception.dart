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

/// A sign-in, session or people call with arguments that are not valid.
abstract class AccessInputException
    implements
        _isc.SerializableException,
        _isc.SerializableModel,
        _isc.ProtocolSerialization {
  AccessInputException._({required this.code});

  factory AccessInputException({required String code}) =
      _AccessInputExceptionImpl;

  factory AccessInputException.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return AccessInputException(code: jsonSerialization['code'] as String);
  }

  /// `invalid_input`, or a method's own stable code.
  String code;

  /// Returns a shallow copy of this [AccessInputException]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  AccessInputException copyWith({String? code});
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'AccessInputException',
      'code': code,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'AccessInputException',
      'code': code,
    };
  }

  @override
  String toString() {
    return 'AccessInputException(code: $code)';
  }
}

class _AccessInputExceptionImpl extends AccessInputException {
  _AccessInputExceptionImpl({required String code}) : super._(code: code);

  /// Returns a shallow copy of this [AccessInputException]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  AccessInputException copyWith({String? code}) {
    return AccessInputException(code: code ?? this.code);
  }
}
