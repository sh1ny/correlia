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
import 'access_unavailable_reason.dart' as _icpfssac;

/// Ends a stream that cannot be served now; the client may open it again.
abstract class AccessUnavailable
    implements
        _isc.SerializableException,
        _isc.SerializableModel,
        _isc.ProtocolSerialization {
  AccessUnavailable._({required this.reason});

  factory AccessUnavailable({
    required _icpfssac.AccessUnavailableReason reason,
  }) = _AccessUnavailableImpl;

  factory AccessUnavailable.fromJson(Map<String, dynamic> jsonSerialization) {
    return AccessUnavailable(
      reason: _icpfssac.AccessUnavailableReason.fromJson(
        (jsonSerialization['reason'] as String),
      ),
    );
  }

  /// Why the stream cannot be served.
  _icpfssac.AccessUnavailableReason reason;

  /// Returns a shallow copy of this [AccessUnavailable]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  AccessUnavailable copyWith({_icpfssac.AccessUnavailableReason? reason});
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'AccessUnavailable',
      'reason': reason.toJson(),
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'AccessUnavailable',
      'reason': reason.toJson(),
    };
  }

  @override
  String toString() {
    return 'AccessUnavailable(reason: $reason)';
  }
}

class _AccessUnavailableImpl extends AccessUnavailable {
  _AccessUnavailableImpl({required _icpfssac.AccessUnavailableReason reason})
    : super._(reason: reason);

  /// Returns a shallow copy of this [AccessUnavailable]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  AccessUnavailable copyWith({_icpfssac.AccessUnavailableReason? reason}) {
    return AccessUnavailable(reason: reason ?? this.reason);
  }
}
