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
import 'condition_trace.dart' as _i0ehnxud;
import 'correlation_group_part_preview.dart' as _i56gwpgu;

abstract class CorrelationRulePreview
    implements _isc.SerializableModel, _isc.ProtocolSerialization {
  CorrelationRulePreview._({
    required this.ruleId,
    required this.priority,
    required this.outcome,
    this.failureCode,
    this.missingSelector,
    required this.conditions,
    this.groupNamespace,
    this.groupDigest,
    required this.parts,
    required this.thresholdCount,
    required this.thresholdUnit,
    this.thresholdHostField,
    this.thresholdHostNamespace,
    this.thresholdHost,
    this.thresholdNote,
    this.maxOpenSeconds,
    required this.reopenSeconds,
  });

  factory CorrelationRulePreview({
    required String ruleId,
    required int priority,
    required String outcome,
    String? failureCode,
    String? missingSelector,
    required List<_i0ehnxud.ConditionTrace> conditions,
    String? groupNamespace,
    String? groupDigest,
    required List<_i56gwpgu.CorrelationGroupPartPreview> parts,
    required int thresholdCount,
    required String thresholdUnit,
    String? thresholdHostField,
    String? thresholdHostNamespace,
    _i56gwpgu.CorrelationGroupPartPreview? thresholdHost,
    String? thresholdNote,
    int? maxOpenSeconds,
    required int reopenSeconds,
  }) = _CorrelationRulePreviewImpl;

  factory CorrelationRulePreview.fromJson(
    Map<String, dynamic> jsonSerialization,
  ) {
    return CorrelationRulePreview(
      ruleId: jsonSerialization['ruleId'] as String,
      priority: jsonSerialization['priority'] as int,
      outcome: jsonSerialization['outcome'] as String,
      failureCode: jsonSerialization['failureCode'] as String?,
      missingSelector: jsonSerialization['missingSelector'] as String?,
      conditions: _iowdjkrj.Protocol()
          .deserialize<List<_i0ehnxud.ConditionTrace>>(
            jsonSerialization['conditions'],
          ),
      groupNamespace: jsonSerialization['groupNamespace'] as String?,
      groupDigest: jsonSerialization['groupDigest'] as String?,
      parts: _iowdjkrj.Protocol()
          .deserialize<List<_i56gwpgu.CorrelationGroupPartPreview>>(
            jsonSerialization['parts'],
          ),
      thresholdCount: jsonSerialization['thresholdCount'] as int,
      thresholdUnit: jsonSerialization['thresholdUnit'] as String,
      thresholdHostField: jsonSerialization['thresholdHostField'] as String?,
      thresholdHostNamespace:
          jsonSerialization['thresholdHostNamespace'] as String?,
      thresholdHost: jsonSerialization['thresholdHost'] == null
          ? null
          : _iowdjkrj.Protocol()
                .deserialize<_i56gwpgu.CorrelationGroupPartPreview>(
                  jsonSerialization['thresholdHost'],
                ),
      thresholdNote: jsonSerialization['thresholdNote'] as String?,
      maxOpenSeconds: jsonSerialization['maxOpenSeconds'] as int?,
      reopenSeconds: jsonSerialization['reopenSeconds'] as int,
    );
  }

  String ruleId;

  int priority;

  String outcome;

  String? failureCode;

  String? missingSelector;

  List<_i0ehnxud.ConditionTrace> conditions;

  String? groupNamespace;

  String? groupDigest;

  List<_i56gwpgu.CorrelationGroupPartPreview> parts;

  int thresholdCount;

  String thresholdUnit;

  String? thresholdHostField;

  String? thresholdHostNamespace;

  _i56gwpgu.CorrelationGroupPartPreview? thresholdHost;

  String? thresholdNote;

  int? maxOpenSeconds;

  int reopenSeconds;

  /// Returns a shallow copy of this [CorrelationRulePreview]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  CorrelationRulePreview copyWith({
    String? ruleId,
    int? priority,
    String? outcome,
    String? failureCode,
    String? missingSelector,
    List<_i0ehnxud.ConditionTrace>? conditions,
    String? groupNamespace,
    String? groupDigest,
    List<_i56gwpgu.CorrelationGroupPartPreview>? parts,
    int? thresholdCount,
    String? thresholdUnit,
    String? thresholdHostField,
    String? thresholdHostNamespace,
    _i56gwpgu.CorrelationGroupPartPreview? thresholdHost =
        const _UndefinedCorrelationRulePreview$thresholdHost(),
    String? thresholdNote,
    int? maxOpenSeconds,
    int? reopenSeconds,
  });
  @override
  Map<String, dynamic> toJson() {
    return {
      '__className__': 'CorrelationRulePreview',
      'ruleId': ruleId,
      'priority': priority,
      'outcome': outcome,
      if (failureCode != null) 'failureCode': failureCode,
      if (missingSelector != null) 'missingSelector': missingSelector,
      'conditions': conditions.toJson(valueToJson: (v) => v.toJson()),
      if (groupNamespace != null) 'groupNamespace': groupNamespace,
      if (groupDigest != null) 'groupDigest': groupDigest,
      'parts': parts.toJson(valueToJson: (v) => v.toJson()),
      'thresholdCount': thresholdCount,
      'thresholdUnit': thresholdUnit,
      if (thresholdHostField != null) 'thresholdHostField': thresholdHostField,
      if (thresholdHostNamespace != null)
        'thresholdHostNamespace': thresholdHostNamespace,
      if (thresholdHost != null) 'thresholdHost': thresholdHost?.toJson(),
      if (thresholdNote != null) 'thresholdNote': thresholdNote,
      if (maxOpenSeconds != null) 'maxOpenSeconds': maxOpenSeconds,
      'reopenSeconds': reopenSeconds,
    };
  }

  @override
  Map<String, dynamic> toJsonForProtocol() {
    return {
      '__className__': 'CorrelationRulePreview',
      'ruleId': ruleId,
      'priority': priority,
      'outcome': outcome,
      if (failureCode != null) 'failureCode': failureCode,
      if (missingSelector != null) 'missingSelector': missingSelector,
      'conditions': conditions.toJson(
        valueToJson: (v) => v.toJsonForProtocol(),
      ),
      if (groupNamespace != null) 'groupNamespace': groupNamespace,
      if (groupDigest != null) 'groupDigest': groupDigest,
      'parts': parts.toJson(valueToJson: (v) => v.toJsonForProtocol()),
      'thresholdCount': thresholdCount,
      'thresholdUnit': thresholdUnit,
      if (thresholdHostField != null) 'thresholdHostField': thresholdHostField,
      if (thresholdHostNamespace != null)
        'thresholdHostNamespace': thresholdHostNamespace,
      if (thresholdHost != null)
        'thresholdHost': thresholdHost?.toJsonForProtocol(),
      if (thresholdNote != null) 'thresholdNote': thresholdNote,
      if (maxOpenSeconds != null) 'maxOpenSeconds': maxOpenSeconds,
      'reopenSeconds': reopenSeconds,
    };
  }

  @override
  String toString() {
    return _isc.SerializationManager.encode(this);
  }
}

class _Undefined {}

class _UndefinedCorrelationRulePreview$thresholdHost
    extends _isc.UndefinedSentinel
    implements _i56gwpgu.CorrelationGroupPartPreview {
  const _UndefinedCorrelationRulePreview$thresholdHost();
}

class _CorrelationRulePreviewImpl extends CorrelationRulePreview {
  _CorrelationRulePreviewImpl({
    required String ruleId,
    required int priority,
    required String outcome,
    String? failureCode,
    String? missingSelector,
    required List<_i0ehnxud.ConditionTrace> conditions,
    String? groupNamespace,
    String? groupDigest,
    required List<_i56gwpgu.CorrelationGroupPartPreview> parts,
    required int thresholdCount,
    required String thresholdUnit,
    String? thresholdHostField,
    String? thresholdHostNamespace,
    _i56gwpgu.CorrelationGroupPartPreview? thresholdHost,
    String? thresholdNote,
    int? maxOpenSeconds,
    required int reopenSeconds,
  }) : super._(
         ruleId: ruleId,
         priority: priority,
         outcome: outcome,
         failureCode: failureCode,
         missingSelector: missingSelector,
         conditions: conditions,
         groupNamespace: groupNamespace,
         groupDigest: groupDigest,
         parts: parts,
         thresholdCount: thresholdCount,
         thresholdUnit: thresholdUnit,
         thresholdHostField: thresholdHostField,
         thresholdHostNamespace: thresholdHostNamespace,
         thresholdHost: thresholdHost,
         thresholdNote: thresholdNote,
         maxOpenSeconds: maxOpenSeconds,
         reopenSeconds: reopenSeconds,
       );

  /// Returns a shallow copy of this [CorrelationRulePreview]
  /// with some or all fields replaced by the given arguments.
  @_isc.useResult
  @override
  CorrelationRulePreview copyWith({
    String? ruleId,
    int? priority,
    String? outcome,
    Object? failureCode = _Undefined,
    Object? missingSelector = _Undefined,
    List<_i0ehnxud.ConditionTrace>? conditions,
    Object? groupNamespace = _Undefined,
    Object? groupDigest = _Undefined,
    List<_i56gwpgu.CorrelationGroupPartPreview>? parts,
    int? thresholdCount,
    String? thresholdUnit,
    Object? thresholdHostField = _Undefined,
    Object? thresholdHostNamespace = _Undefined,
    _i56gwpgu.CorrelationGroupPartPreview? thresholdHost =
        const _UndefinedCorrelationRulePreview$thresholdHost(),
    Object? thresholdNote = _Undefined,
    Object? maxOpenSeconds = _Undefined,
    int? reopenSeconds,
  }) {
    return CorrelationRulePreview(
      ruleId: ruleId ?? this.ruleId,
      priority: priority ?? this.priority,
      outcome: outcome ?? this.outcome,
      failureCode: failureCode is String? ? failureCode : this.failureCode,
      missingSelector: missingSelector is String?
          ? missingSelector
          : this.missingSelector,
      conditions:
          conditions ?? this.conditions.map((e0) => e0.copyWith()).toList(),
      groupNamespace: groupNamespace is String?
          ? groupNamespace
          : this.groupNamespace,
      groupDigest: groupDigest is String? ? groupDigest : this.groupDigest,
      parts: parts ?? this.parts.map((e0) => e0.copyWith()).toList(),
      thresholdCount: thresholdCount ?? this.thresholdCount,
      thresholdUnit: thresholdUnit ?? this.thresholdUnit,
      thresholdHostField: thresholdHostField is String?
          ? thresholdHostField
          : this.thresholdHostField,
      thresholdHostNamespace: thresholdHostNamespace is String?
          ? thresholdHostNamespace
          : this.thresholdHostNamespace,
      thresholdHost: thresholdHost is _isc.UndefinedSentinel
          ? this.thresholdHost?.copyWith()
          : thresholdHost,
      thresholdNote: thresholdNote is String?
          ? thresholdNote
          : this.thresholdNote,
      maxOpenSeconds: maxOpenSeconds is int?
          ? maxOpenSeconds
          : this.maxOpenSeconds,
      reopenSeconds: reopenSeconds ?? this.reopenSeconds,
    );
  }
}
