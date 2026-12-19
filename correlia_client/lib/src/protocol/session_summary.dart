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

/// One of the caller's own sessions.
abstract class SessionSummary
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  SessionSummary._({
    required this.handle,
    required this.browser,
    required this.createdAt,
    required this.lastUsedAt,
    required this.current,
  });

  factory SessionSummary({
    required String handle,
    required String browser,
    required DateTime createdAt,
    required DateTime lastUsedAt,
    required bool current,
  }) = _SessionSummaryImpl;

  factory SessionSummary.fromJson(Map<String, dynamic> jsonSerialization) {
    return SessionSummary(
      handle: jsonSerialization['handle'] as String,
      browser: jsonSerialization['browser'] as String,
      createdAt: _isc.DateTimeJsonExtension.fromJson(
        jsonSerialization['createdAt'],
      ),
      lastUsedAt: _isc.DateTimeJsonExtension.fromJson(
        jsonSerialization['lastUsedAt'],
      ),
      current: _isc.BoolJsonExtension.fromJson(jsonSerialization['current']),
    );
  }

  String handle;

  String browser;

  DateTime createdAt;

  DateTime lastUsedAt;

  bool current;

  /// Returns a shallow copy of this [SessionSummary]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  SessionSummary copyWith({
    String? handle,
    String? browser,
    DateTime? createdAt,
    DateTime? lastUsedAt,
    bool? current,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'SessionSummary',
      'handle': handle,
      'browser': browser,
      'createdAt': createdAt.toJson(),
      'lastUsedAt': lastUsedAt.toJson(),
      'current': current,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'SessionSummary',
      'handle': handle,
      'browser': browser,
      'createdAt': createdAt.toJson(),
      'lastUsedAt': lastUsedAt.toJson(),
      'current': current,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _SessionSummaryImpl extends SessionSummary {
  _SessionSummaryImpl({
    required String handle,
    required String browser,
    required DateTime createdAt,
    required DateTime lastUsedAt,
    required bool current,
  }) : super._(
         handle: handle,
         browser: browser,
         createdAt: createdAt,
         lastUsedAt: lastUsedAt,
         current: current,
       );

  /// Returns a shallow copy of this [SessionSummary]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  SessionSummary copyWith({
    String? handle,
    String? browser,
    DateTime? createdAt,
    DateTime? lastUsedAt,
    bool? current,
  }) {
    return SessionSummary(
      handle: handle ?? this.handle,
      browser: browser ?? this.browser,
      createdAt: createdAt ?? this.createdAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      current: current ?? this.current,
    );
  }
}
