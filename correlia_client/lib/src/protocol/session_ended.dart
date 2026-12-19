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

/// The answer to `sessions.end`.
abstract class SessionEnded
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  SessionEnded._({required this.current});

  factory SessionEnded({required bool current}) = _SessionEndedImpl;

  factory SessionEnded.fromJson(Map<String, dynamic> jsonSerialization) {
    return SessionEnded(
      current: _isc.BoolJsonExtension.fromJson(jsonSerialization['current']),
    );
  }

  /// Whether the ended session was the caller's current one; the reply
  /// then clears the session cookie.
  bool current;

  /// Returns a shallow copy of this [SessionEnded]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  SessionEnded copyWith({bool? current});
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'SessionEnded',
      'current': current,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'SessionEnded',
      'current': current,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _SessionEndedImpl extends SessionEnded {
  _SessionEndedImpl({required bool current}) : super._(current: current);

  /// Returns a shallow copy of this [SessionEnded]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  SessionEnded copyWith({bool? current}) {
    return SessionEnded(current: current ?? this.current);
  }
}
