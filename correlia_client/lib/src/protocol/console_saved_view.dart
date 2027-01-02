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

/// One incident list that the caller saved under a name.
abstract class ConsoleSavedView
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  ConsoleSavedView._({
    required this.id,
    required this.name,
    required this.description,
  });

  factory ConsoleSavedView({
    required String id,
    required String name,
    required String description,
  }) = _ConsoleSavedViewImpl;

  factory ConsoleSavedView.fromJson(Map<String, dynamic> jsonSerialization) {
    return ConsoleSavedView(
      id: jsonSerialization['id'] as String,
      name: jsonSerialization['name'] as String,
      description: jsonSerialization['description'] as String,
    );
  }

  /// Means something only together with the signed-in person.
  String id;

  String name;

  /// The address of the list, as the console wrote it.
  String description;

  /// Returns a shallow copy of this [ConsoleSavedView]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleSavedView copyWith({
    String? id,
    String? name,
    String? description,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleSavedView',
      'id': id,
      'name': name,
      'description': description,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleSavedView',
      'id': id,
      'name': name,
      'description': description,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _ConsoleSavedViewImpl extends ConsoleSavedView {
  _ConsoleSavedViewImpl({
    required String id,
    required String name,
    required String description,
  }) : super._(
         id: id,
         name: name,
         description: description,
       );

  /// Returns a shallow copy of this [ConsoleSavedView]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleSavedView copyWith({
    String? id,
    String? name,
    String? description,
  }) {
    return ConsoleSavedView(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
    );
  }
}
