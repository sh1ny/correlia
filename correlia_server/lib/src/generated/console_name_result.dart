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
import 'package:correlia_server/src/generated/protocol.dart' as _i4dbeo9h;
import 'package:serverpod/serverpod.dart' as _is;
import 'console_name_choice.dart' as _i1l4j51g;

/// The first names of one kind that the caller may see.
abstract class ConsoleNameResult
    implements _is.SerializableModel, _is.ProtocolSerialization {
  ConsoleNameResult._({
    required this.items,
    required this.more,
    required this.accessStamp,
  });

  factory ConsoleNameResult({
    required List<_i1l4j51g.ConsoleNameChoice> items,
    required bool more,
    required String accessStamp,
  }) = _ConsoleNameResultImpl;

  factory ConsoleNameResult.fromJson(Map<String, dynamic> jsonSerialization) {
    return ConsoleNameResult(
      items: _i4dbeo9h.Protocol()
          .deserialize<List<_i1l4j51g.ConsoleNameChoice>>(
            jsonSerialization['items'],
          ),
      more: _is.BoolJsonExtension.fromJson(jsonSerialization['more']),
      accessStamp: jsonSerialization['accessStamp'] as String,
    );
  }

  List<_i1l4j51g.ConsoleNameChoice> items;

  /// Whether more names match than [items] holds.
  bool more;

  /// The same stamp as on a list under the same rights.
  String accessStamp;

  /// Returns a shallow copy of this [ConsoleNameResult]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  ConsoleNameResult copyWith({
    List<_i1l4j51g.ConsoleNameChoice>? items,
    bool? more,
    String? accessStamp,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleNameResult',
      'items': items.toJson(valueToJson: (v) => v.toJson()),
      'more': more,
      'accessStamp': accessStamp,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleNameResult',
      'items': items.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      'more': more,
      'accessStamp': accessStamp,
    };
  }

  @override
  String toString() {
    return _is.SerializationManager.encode(this);
  }
}

class _ConsoleNameResultImpl extends ConsoleNameResult {
  _ConsoleNameResultImpl({
    required List<_i1l4j51g.ConsoleNameChoice> items,
    required bool more,
    required String accessStamp,
  }) : super._(
         items: items,
         more: more,
         accessStamp: accessStamp,
       );

  /// Returns a shallow copy of this [ConsoleNameResult]
  /// with some or all fields replaced by the given arguments.
  @_is.useResult
  @override
  ConsoleNameResult copyWith({
    List<_i1l4j51g.ConsoleNameChoice>? items,
    bool? more,
    String? accessStamp,
  }) {
    return ConsoleNameResult(
      items: items ?? this.items.map((e0) => e0.copyWith()).toList(),
      more: more ?? this.more,
      accessStamp: accessStamp ?? this.accessStamp,
    );
  }
}
