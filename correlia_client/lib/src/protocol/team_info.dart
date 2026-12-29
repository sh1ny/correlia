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

/// A registered team.
abstract class TeamInfo
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  TeamInfo._({
    required this.key,
    required this.name,
  });

  factory TeamInfo({
    required String key,
    required String name,
  }) = _TeamInfoImpl;

  factory TeamInfo.fromJson(Map<String, dynamic> jsonSerialization) {
    return TeamInfo(
      key: jsonSerialization['key'] as String,
      name: jsonSerialization['name'] as String,
    );
  }

  /// The permanent key that rules and `team` labels name.
  String key;

  /// The display name. Several teams can share one.
  String name;

  /// Returns a shallow copy of this [TeamInfo]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  TeamInfo copyWith({
    String? key,
    String? name,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'TeamInfo',
      'key': key,
      'name': name,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'TeamInfo',
      'key': key,
      'name': name,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _TeamInfoImpl extends TeamInfo {
  _TeamInfoImpl({
    required String key,
    required String name,
  }) : super._(
         key: key,
         name: name,
       );

  /// Returns a shallow copy of this [TeamInfo]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  TeamInfo copyWith({
    String? key,
    String? name,
  }) {
    return TeamInfo(
      key: key ?? this.key,
      name: name ?? this.name,
    );
  }
}
