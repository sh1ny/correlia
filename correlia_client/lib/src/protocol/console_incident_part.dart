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

abstract class ConsoleIncidentPart
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  ConsoleIncidentPart._({
    required this.selector,
    this.value,
    required this.shortened,
    required this.hashed,
  });

  factory ConsoleIncidentPart({
    required String selector,
    String? value,
    required bool shortened,
    required bool hashed,
  }) = _ConsoleIncidentPartImpl;

  factory ConsoleIncidentPart.fromJson(Map<String, dynamic> jsonSerialization) {
    return ConsoleIncidentPart(
      selector: jsonSerialization['selector'] as String,
      value: jsonSerialization['value'] as String?,
      shortened: _isc.BoolJsonExtension.fromJson(
        jsonSerialization['shortened'],
      ),
      hashed: _isc.BoolJsonExtension.fromJson(jsonSerialization['hashed']),
    );
  }

  String selector;

  String? value;

  bool shortened;

  bool hashed;

  /// Returns a shallow copy of this [ConsoleIncidentPart]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  ConsoleIncidentPart copyWith({
    String? selector,
    String? value,
    bool? shortened,
    bool? hashed,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'ConsoleIncidentPart',
      'selector': selector,
      if (value != null) 'value': value,
      'shortened': shortened,
      'hashed': hashed,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'ConsoleIncidentPart',
      'selector': selector,
      if (value != null) 'value': value,
      'shortened': shortened,
      'hashed': hashed,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _ConsoleIncidentPartImpl extends ConsoleIncidentPart {
  _ConsoleIncidentPartImpl({
    required String selector,
    String? value,
    required bool shortened,
    required bool hashed,
  }) : super._(
         selector: selector,
         value: value,
         shortened: shortened,
         hashed: hashed,
       );

  /// Returns a shallow copy of this [ConsoleIncidentPart]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  ConsoleIncidentPart copyWith({
    String? selector,
    Object? value = _Undefined,
    bool? shortened,
    bool? hashed,
  }) {
    return ConsoleIncidentPart(
      selector: selector ?? this.selector,
      value: value is String? ? value : this.value,
      shortened: shortened ?? this.shortened,
      hashed: hashed ?? this.hashed,
    );
  }
}
