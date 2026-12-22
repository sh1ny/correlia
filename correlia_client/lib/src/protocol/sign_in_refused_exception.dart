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

/// The one answer to every sign-in or first-admin attempt that does not work.
abstract class SignInRefusedException
    implements
        _isc.SerializableException,
        _isc.SerializableModel,
        _isc.ProtocolSerialization {
  SignInRefusedException._({String? message})
    : message = message ?? 'Sign-in was refused';

  factory SignInRefusedException({String? message}) =
      _SignInRefusedExceptionImpl;

  factory SignInRefusedException.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return SignInRefusedException(
      message: jsonSerialization['message'] as String?,
    );
  }

  String message;

  /// Returns a shallow copy of this [SignInRefusedException]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  SignInRefusedException copyWith({String? message});
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'SignInRefusedException',
      'message': message,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'SignInRefusedException',
      'message': message,
    };
  }

  @override
  String toString() {
    return 'SignInRefusedException(message: $message)';
  }
}

class _SignInRefusedExceptionImpl extends SignInRefusedException {
  _SignInRefusedExceptionImpl({String? message}) : super._(message: message);

  /// Returns a shallow copy of this [SignInRefusedException]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  SignInRefusedException copyWith({String? message}) {
    return SignInRefusedException(message: message ?? this.message);
  }
}
