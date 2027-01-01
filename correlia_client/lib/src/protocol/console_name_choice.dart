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
import 'console_choice_kind.dart' as _ikym1mhj;

/// One exact team, person, rule or source to filter incidents by.
@_isc.immutable
abstract class ConsoleNameChoice
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  const ConsoleNameChoice._({
    required this.id,
    required this.kind,
    required this.label,
  });

  const factory ConsoleNameChoice({
    required String id,
    required _ikym1mhj.ConsoleChoiceKind kind,
    required String label,
  }) = _ConsoleNameChoiceImpl;

  factory ConsoleNameChoice.fromJson(Map<String, dynamic> jsonSerialization) {
    return ConsoleNameChoice(
      id: jsonSerialization['id'] as String,
      kind: _ikym1mhj.ConsoleChoiceKind.fromJson(
        (jsonSerialization['kind'] as String),
      ),
      label: jsonSerialization['label'] as String,
    );
  }

  final _ikym1mhj.ConsoleChoiceKind kind;

  /// The team key, person ID, rule ID or source ID.
  final String id;

  /// The name to show. The ID of a source that has no name.
  final String label;

  /// Returns a shallow copy of this [ConsoleNameChoice]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleNameChoice copyWith({
    String? id,
    _ikym1mhj.ConsoleChoiceKind? kind,
    String? label,
  });
  @override
  bool operator ==(Object other) {
    return identical(
          other,
          this,
        ) ||
        other.runtimeType == runtimeType &&
            other is ConsoleNameChoice &&
            (identical(
                  other.id,
                  id,
                ) ||
                other.id == id) &&
            (identical(
                  other.kind,
                  kind,
                ) ||
                other.kind == kind) &&
            (identical(
                  other.label,
                  label,
                ) ||
                other.label == label);
  }

  @override
  int get hashCode {
    return Object.hash(
      runtimeType,
      id,
      kind,
      label,
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleNameChoice',
      'id': id,
      'kind': kind.toJson(),
      'label': label,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleNameChoice',
      'id': id,
      'kind': kind.toJson(),
      'label': label,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _ConsoleNameChoiceImpl extends ConsoleNameChoice {
  const _ConsoleNameChoiceImpl({
    required String id,
    required _ikym1mhj.ConsoleChoiceKind kind,
    required String label,
  }) : super._(
         id: id,
         kind: kind,
         label: label,
       );

  /// Returns a shallow copy of this [ConsoleNameChoice]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleNameChoice copyWith({
    String? id,
    _ikym1mhj.ConsoleChoiceKind? kind,
    String? label,
  }) {
    return ConsoleNameChoice(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      label: label ?? this.label,
    );
  }
}
