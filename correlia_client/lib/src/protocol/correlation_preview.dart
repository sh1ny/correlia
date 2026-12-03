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
import 'package:correlia_client/src/protocol/protocol.dart' as _iowdjkrj;
import 'package:serverpod_client/serverpod_client.dart' as _isc;
import 'correlation_rule_preview.dart' as _iexlqsx2;

abstract class CorrelationPreview
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  CorrelationPreview._({
    required this.source,
    required this.rules,
    this.stopReason,
    required this.note,
  });

  factory CorrelationPreview({
    required String source,
    required List<_iexlqsx2.CorrelationRulePreview> rules,
    String? stopReason,
    required String note,
  }) = _CorrelationPreviewImpl;

  factory CorrelationPreview.fromJson(Map<String, dynamic> jsonSerialization) {
    return CorrelationPreview(
      source: jsonSerialization['source'] as String,
      rules: _iowdjkrj.Protocol()
          .deserialize<List<_iexlqsx2.CorrelationRulePreview>>(
            jsonSerialization['rules'],
          ),
      stopReason: jsonSerialization['stopReason'] as String?,
      note: jsonSerialization['note'] as String,
    );
  }

  String source;

  List<_iexlqsx2.CorrelationRulePreview> rules;

  String? stopReason;

  String note;

  /// Returns a shallow copy of this [CorrelationPreview]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  CorrelationPreview copyWith({
    String? source,
    List<_iexlqsx2.CorrelationRulePreview>? rules,
    String? stopReason,
    String? note,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'CorrelationPreview',
      'source': source,
      'rules': rules.toJson(valueToJson: (v) => v.toJson()),
      if (stopReason != null) 'stopReason': stopReason,
      'note': note,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'CorrelationPreview',
      'source': source,
      'rules': rules.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      if (stopReason != null) 'stopReason': stopReason,
      'note': note,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _CorrelationPreviewImpl extends CorrelationPreview {
  _CorrelationPreviewImpl({
    required String source,
    required List<_iexlqsx2.CorrelationRulePreview> rules,
    String? stopReason,
    required String note,
  }) : super._(
         source: source,
         rules: rules,
         stopReason: stopReason,
         note: note,
       );

  /// Returns a shallow copy of this [CorrelationPreview]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  CorrelationPreview copyWith({
    String? source,
    List<_iexlqsx2.CorrelationRulePreview>? rules,
    Object? stopReason = _Undefined,
    String? note,
  }) {
    return CorrelationPreview(
      source: source ?? this.source,
      rules: rules ?? this.rules.map((e0) => e0.copyWith()).toList(),
      stopReason: stopReason is String? ? stopReason : this.stopReason,
      note: note ?? this.note,
    );
  }
}
