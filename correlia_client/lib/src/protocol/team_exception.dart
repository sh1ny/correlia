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
import 'team_refusal.dart' as _injyg7a7;

/// Why a call about teams was refused.
abstract class TeamException
    implements
        _isc.SerializableException,
        _isc.SerializableModel,
        _isc.ProtocolSerialization {
  TeamException._({required this.reason});

  factory TeamException({required _injyg7a7.TeamRefusal reason}) =
      _TeamExceptionImpl;

  factory TeamException.fromJson(Map<String, dynamic> jsonSerialization) {
    return TeamException(
      reason: _injyg7a7.TeamRefusal.fromJson(
        (jsonSerialization['reason'] as String),
      ),
    );
  }

  _injyg7a7.TeamRefusal reason;

  /// Returns a shallow copy of this [TeamException]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  TeamException copyWith({_injyg7a7.TeamRefusal? reason});
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'TeamException',
      'reason': reason.toJson(),
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'TeamException',
      'reason': reason.toJson(),
    };
  }

  @override
  String toString() {
    return 'TeamException(reason: $reason)';
  }
}

class _TeamExceptionImpl extends TeamException {
  _TeamExceptionImpl({required _injyg7a7.TeamRefusal reason})
    : super._(reason: reason);

  /// Returns a shallow copy of this [TeamException]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  TeamException copyWith({_injyg7a7.TeamRefusal? reason}) {
    return TeamException(reason: reason ?? this.reason);
  }
}
