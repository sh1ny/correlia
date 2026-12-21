import 'dart:convert';

import '../plugin_generated/correlia/plugin/v1/plugin.pb.dart' as v1;

/// The first violated wire rule. Labels never contain plugin-provided text.
enum AnswerRule {
  size('answer exceeds 64 KiB'),
  kind('missing output kind'),
  name('empty name'),
  version('empty version'),
  errorClass('invalid error class'),
  infoCount('more than 8 information entries'),
  infoKey('invalid information key'),
  infoValue('information value exceeds 256 UTF-8 bytes'),
  acceptedClass('accepted with error class'),
  acceptedFields('accepted with field errors'),
  rejectedInfo('rejected with configuration information'),
  limits('non-positive delivery limits'),
  reason('health reason exceeds 256 UTF-8 bytes'),
  sequence('unknown or repeated sequence'),
  count('wrong result count'),
  unknown('unknown event id'),
  duplicate('repeated event id'),
  outcome('invalid delivery outcome');

  const AnswerRule(this.label);
  final String label;
}

final _errorClass = RegExp(r'^[a-z][a-z0-9_]{0,63}$');

AnswerRule? validateMetadataAnswer(v1.GetMetadataResponse answer) {
  if (answer.writeToBuffer().length > 65536) return AnswerRule.size;
  if (!answer.kinds.contains('output')) return AnswerRule.kind;
  if (answer.name.isEmpty) return AnswerRule.name;
  if (answer.version.isEmpty) return AnswerRule.version;
  return null;
}

AnswerRule? validateConfigureAnswer(v1.ConfigureResponse answer) {
  if (answer.writeToBuffer().length > 65536) return AnswerRule.size;
  if (answer.errorClass.isNotEmpty &&
      !_errorClass.hasMatch(answer.errorClass)) {
    return AnswerRule.errorClass;
  }
  final info = answer.configurationInfo;
  if (info.length > 8) return AnswerRule.infoCount;
  for (final entry in info.entries) {
    if (!_errorClass.hasMatch(entry.key)) return AnswerRule.infoKey;
    if (utf8.encode(entry.value).length > 256) return AnswerRule.infoValue;
  }
  if (!answer.accepted) return info.isEmpty ? null : AnswerRule.rejectedInfo;
  if (answer.errorClass.isNotEmpty) return AnswerRule.acceptedClass;
  if (answer.fieldErrors.isNotEmpty) return AnswerRule.acceptedFields;
  final limits = answer.limits;
  if (limits.maxEventsPerBatch <= 0 ||
      limits.maxBytesPerBatch.toInt() <= 0 ||
      limits.maxOutstandingBatches <= 0) {
    return AnswerRule.limits;
  }
  return null;
}

AnswerRule? validateHealthAnswer(v1.CheckHealthResponse answer) =>
    utf8.encode(answer.reason).length > 256 ? AnswerRule.reason : null;

/// [pending] is the batch indexed by the answer's sequence, or null if absent.
/// Return a result position rather than an untrusted event id for diagnostics.
({AnswerRule rule, int? position})? validateDeliverAnswer(
  v1.DeliverResponse answer,
  Map<String, Object?>? pending,
) {
  if (pending == null) return (rule: AnswerRule.sequence, position: null);
  if (pending.length != answer.results.length) {
    return (rule: AnswerRule.count, position: null);
  }
  final seen = <String>{};
  for (final (i, result) in answer.results.indexed) {
    if (!pending.containsKey(result.eventId)) {
      return (rule: AnswerRule.unknown, position: i);
    }
    if (!seen.add(result.eventId)) {
      return (rule: AnswerRule.duplicate, position: i);
    }
    final valid = switch (result.outcome) {
      v1.DeliveryOutcome.DELIVERY_OUTCOME_ACKNOWLEDGED =>
        result.errorClass.isEmpty,
      v1.DeliveryOutcome.DELIVERY_OUTCOME_RETRYABLE ||
      v1.DeliveryOutcome.DELIVERY_OUTCOME_REJECTED => _errorClass.hasMatch(
        result.errorClass,
      ),
      _ => null,
    };
    if (valid != true) {
      return (
        rule: valid == null ? AnswerRule.outcome : AnswerRule.errorClass,
        position: i,
      );
    }
  }
  return null;
}
