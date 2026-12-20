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

/// Who took an incident action, as the console shows it (D13).
abstract class ConsoleActor
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  ConsoleActor._({
    required this.kind,
    required this.label,
    required this.removed,
  });

  factory ConsoleActor({
    required String kind,
    required String label,
    required bool removed,
  }) = _ConsoleActorImpl;

  factory ConsoleActor.fromJson(Map<String, dynamic> jsonSerialization) {
    return ConsoleActor(
      kind: jsonSerialization['kind'] as String,
      label: jsonSerialization['label'] as String,
      removed: _isc.BoolJsonExtension.fromJson(jsonSerialization['removed']),
    );
  }

  /// `person` or `machine`.
  String kind;

  /// A person's name, or their address when they have none; a machine's name.
  String label;

  /// Whether the person was removed; always false for a machine.
  bool removed;

  /// Returns a shallow copy of this [ConsoleActor]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleActor copyWith({
    String? kind,
    String? label,
    bool? removed,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleActor',
      'kind': kind,
      'label': label,
      'removed': removed,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleActor',
      'kind': kind,
      'label': label,
      'removed': removed,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _ConsoleActorImpl extends ConsoleActor {
  _ConsoleActorImpl({
    required String kind,
    required String label,
    required bool removed,
  }) : super._(
         kind: kind,
         label: label,
         removed: removed,
       );

  /// Returns a shallow copy of this [ConsoleActor]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleActor copyWith({
    String? kind,
    String? label,
    bool? removed,
  }) {
    return ConsoleActor(
      kind: kind ?? this.kind,
      label: label ?? this.label,
      removed: removed ?? this.removed,
    );
  }
}
