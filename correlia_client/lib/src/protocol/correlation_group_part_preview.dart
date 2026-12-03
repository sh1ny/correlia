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

abstract class CorrelationGroupPartPreview
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  CorrelationGroupPartPreview._({
    required this.selector,
    required this.value,
    bool? truncated,
    bool? isDigest,
  }) : truncated = truncated ?? false,
       isDigest = isDigest ?? false;

  factory CorrelationGroupPartPreview({
    required String selector,
    required String value,
    bool? truncated,
    bool? isDigest,
  }) = _CorrelationGroupPartPreviewImpl;

  factory CorrelationGroupPartPreview.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return CorrelationGroupPartPreview(
      selector: jsonSerialization['selector'] as String,
      value: jsonSerialization['value'] as String,
      truncated: jsonSerialization['truncated'] == null
          ? null
          : _isc.BoolJsonExtension.fromJson(jsonSerialization['truncated']),
      isDigest: jsonSerialization['isDigest'] == null
          ? null
          : _isc.BoolJsonExtension.fromJson(jsonSerialization['isDigest']),
    );
  }

  String selector;

  String value;

  bool truncated;

  bool isDigest;

  /// Returns a shallow copy of this [CorrelationGroupPartPreview]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  CorrelationGroupPartPreview copyWith({
    String? selector,
    String? value,
    bool? truncated,
    bool? isDigest,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'CorrelationGroupPartPreview',
      'selector': selector,
      'value': value,
      'truncated': truncated,
      'isDigest': isDigest,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'CorrelationGroupPartPreview',
      'selector': selector,
      'value': value,
      'truncated': truncated,
      'isDigest': isDigest,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _CorrelationGroupPartPreviewImpl extends CorrelationGroupPartPreview {
  _CorrelationGroupPartPreviewImpl({
    required String selector,
    required String value,
    bool? truncated,
    bool? isDigest,
  }) : super._(
         selector: selector,
         value: value,
         truncated: truncated,
         isDigest: isDigest,
       );

  /// Returns a shallow copy of this [CorrelationGroupPartPreview]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  CorrelationGroupPartPreview copyWith({
    String? selector,
    String? value,
    bool? truncated,
    bool? isDigest,
  }) {
    return CorrelationGroupPartPreview(
      selector: selector ?? this.selector,
      value: value ?? this.value,
      truncated: truncated ?? this.truncated,
      isDigest: isDigest ?? this.isDigest,
    );
  }
}
