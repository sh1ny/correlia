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
import 'people_refusal.dart' as _igveub16;

/// Why a change to people was refused.
abstract class PeopleException
    implements
        _isc.SerializableException,
        _isc.SerializableModel,
        _isc.ProtocolSerialization {
  PeopleException._({required this.reason});

  factory PeopleException({required _igveub16.PeopleRefusal reason}) =
      _PeopleExceptionImpl;

  factory PeopleException.fromJson(Map<String, dynamic> jsonSerialization) {
    return PeopleException(
      reason: _igveub16.PeopleRefusal.fromJson(
        (jsonSerialization['reason'] as String),
      ),
    );
  }

  _igveub16.PeopleRefusal reason;

  /// Returns a shallow copy of this [PeopleException]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  PeopleException copyWith({_igveub16.PeopleRefusal? reason});
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'PeopleException',
      'reason': reason.toJson(),
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'PeopleException',
      'reason': reason.toJson(),
    };
  }

  @override
  String toString() {
    return 'PeopleException(reason: $reason)';
  }
}

class _PeopleExceptionImpl extends PeopleException {
  _PeopleExceptionImpl({required _igveub16.PeopleRefusal reason})
    : super._(reason: reason);

  /// Returns a shallow copy of this [PeopleException]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  PeopleException copyWith({_igveub16.PeopleRefusal? reason}) {
    return PeopleException(reason: reason ?? this.reason);
  }
}
