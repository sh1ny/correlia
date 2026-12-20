/* AUTOMATICALLY GENERATED CODE DO NOT MODIFY */
/*   To generate run: "serverpod generate"    */

// ignore_for_file: implementation_imports
// ignore_for_file: library_private_types_in_public_api
// ignore_for_file: non_constant_identifier_names
// ignore_for_file: public_member_api_docs
// ignore_for_file: type_literal_in_constant_pattern
// ignore_for_file: use_super_parameters
// ignore_for_file: invalid_use_of_internal_member
// ignore_for_file: dead_code, unnecessary_type_check

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'package:correlia_client/src/protocol/session_summary.dart' as _iia8tv24;
import 'package:serverpod_client/serverpod_client.dart' as _isc;
import 'access_input_exception.dart' as _iyz49jbz;
import 'access_refused.dart' as _izvfz4io;
import 'access_refused_reason.dart' as _il2zoo25;
import 'access_unavailable.dart' as _i0d8csie;
import 'access_unavailable_reason.dart' as _icpfssac;
import 'action_trace.dart' as _ikn0wxo5;
import 'alert_snapshot.dart' as _iz3t21fy;
import 'alert_view.dart' as _i897ft9c;
import 'condition_trace.dart' as _i0ehnxud;
import 'console_access_denied_exception.dart' as _i25sduw2;
import 'console_actor.dart' as _idc37fao;
import 'console_incident_change.dart' as _ig74vgso;
import 'console_incident_feed.dart' as _i6cg2w3j;
import 'console_incident_member.dart' as _irvacncc;
import 'console_incident_member_refresh.dart' as _igb3pssa;
import 'console_incident_members.dart' as _isejapzu;
import 'console_incident_part.dart' as _il98gud7;
import 'console_incident_relation.dart' as _im3jblgo;
import 'console_incident_snapshot.dart' as _i5x8vg67;
import 'console_incident_view.dart' as _iot3u54s;
import 'correlation_group_part_preview.dart' as _i56gwpgu;
import 'correlation_preview.dart' as _i0wpsa5t;
import 'correlation_rule_preview.dart' as _iexlqsx2;
import 'feed_entry.dart' as _iywqxrq6;
import 'feed_page.dart' as _ijrqdfur;
import 'feed_wake_up.dart' as _ivrec9rl;
import 'icinga2_consumer_status.dart' as _i0zg1hdn;
import 'icinga2_consumer_sync.dart' as _id40rhfu;
import 'incident_action_result.dart' as _isa5z7yf;
import 'incident_console_exception.dart' as _invsc010;
import 'incident_operator_exception.dart' as _ia8fi2mr;
import 'incident_operator_note.dart' as _ihyy0mf2;
import 'incident_operator_notes_page.dart' as _inb7koqu;
import 'invalid_cursor_exception.dart' as _iil3cq3h;
import 'mapping_preview_diagnostic.dart' as _ibaui0zg;
import 'mapping_preview_event.dart' as _i20s3xik;
import 'mapping_preview_result.dart' as _ines6tzx;
import 'mapping_preview_validation_error.dart' as _i2ozkwub;
import 'matcher_failure_view.dart' as _ik186lp1;
import 'person_page.dart' as _id48nwxw;
import 'person_summary.dart' as _icw7xtub;
import 'queue/queue_failure.dart' as _i1399vez;
import 'queue/queue_failure_filter.dart' as _i3paal6y;
import 'queue/queue_failure_kind.dart' as _ijk6hojr;
import 'queue/queue_failure_page.dart' as _io00fnfh;
import 'queue/queue_maintenance_status.dart' as _ip4smbu4;
import 'queue/queue_operator_exception.dart' as _i9vx28ve;
import 'queue/queue_output_status.dart' as _ie72o327;
import 'queue/queue_replay_item.dart' as _i738ir7t;
import 'queue/queue_replay_result.dart' as _ikvpqw3q;
import 'queue/queue_status.dart' as _iylzdl71;
import 'rule_simulation_result.dart' as _i2oitrdy;
import 'rule_trace.dart' as _ingcfw9t;
import 'session_ended.dart' as _iujb78g5;
import 'session_summary.dart' as _iyev9wi0;
import 'sign_out_outcome.dart' as _ive8nofi;
import 'signed_in_person.dart' as _ikuwoq13;
import 'simulated_label.dart' as _i3ntsck3;
import 'simulated_link.dart' as _ieclo1rh;
import 'simulation_error.dart' as _izi5l5xj;
import 'stored_enrichment_error.dart' as _iy99nx4o;
export 'access_input_exception.dart';
export 'access_refused.dart';
export 'access_refused_reason.dart';
export 'access_unavailable.dart';
export 'access_unavailable_reason.dart';
export 'action_trace.dart';
export 'alert_snapshot.dart';
export 'alert_view.dart';
export 'condition_trace.dart';
export 'console_access_denied_exception.dart';
export 'console_actor.dart';
export 'console_incident_change.dart';
export 'console_incident_feed.dart';
export 'console_incident_member.dart';
export 'console_incident_member_refresh.dart';
export 'console_incident_members.dart';
export 'console_incident_part.dart';
export 'console_incident_relation.dart';
export 'console_incident_snapshot.dart';
export 'console_incident_view.dart';
export 'correlation_group_part_preview.dart';
export 'correlation_preview.dart';
export 'correlation_rule_preview.dart';
export 'feed_entry.dart';
export 'feed_page.dart';
export 'feed_wake_up.dart';
export 'icinga2_consumer_status.dart';
export 'icinga2_consumer_sync.dart';
export 'incident_action_result.dart';
export 'incident_console_exception.dart';
export 'incident_operator_exception.dart';
export 'incident_operator_note.dart';
export 'incident_operator_notes_page.dart';
export 'invalid_cursor_exception.dart';
export 'mapping_preview_diagnostic.dart';
export 'mapping_preview_event.dart';
export 'mapping_preview_result.dart';
export 'mapping_preview_validation_error.dart';
export 'matcher_failure_view.dart';
export 'person_page.dart';
export 'person_summary.dart';
export 'queue/queue_failure.dart';
export 'queue/queue_failure_filter.dart';
export 'queue/queue_failure_kind.dart';
export 'queue/queue_failure_page.dart';
export 'queue/queue_maintenance_status.dart';
export 'queue/queue_operator_exception.dart';
export 'queue/queue_output_status.dart';
export 'queue/queue_replay_item.dart';
export 'queue/queue_replay_result.dart';
export 'queue/queue_status.dart';
export 'rule_simulation_result.dart';
export 'rule_trace.dart';
export 'session_ended.dart';
export 'session_summary.dart';
export 'sign_out_outcome.dart';
export 'signed_in_person.dart';
export 'simulated_label.dart';
export 'simulated_link.dart';
export 'simulation_error.dart';
export 'stored_enrichment_error.dart';
export 'client.dart';

class Protocol extends _isc.SerializationManager
    implements _isc.ProtocolDeserializationProvider {
  Protocol._();

  factory Protocol() => _instance;

  static final Protocol _instance = Protocol._();

  @override
  _isc.ProtocolDeserialization get deserializationMetadata =>
      _isc.ProtocolDeserialization.cached(
        this,
        types: const [
          _isc.getType<_iyz49jbz.AccessInputException>,
          _isc.getType<_izvfz4io.AccessRefused>,
          _isc.getType<_il2zoo25.AccessRefusedReason>,
          _isc.getType<_i0d8csie.AccessUnavailable>,
          _isc.getType<_icpfssac.AccessUnavailableReason>,
          _isc.getType<_ikn0wxo5.ActionTrace>,
          _isc.getType<_iz3t21fy.AlertSnapshot>,
          _isc.getType<_i897ft9c.AlertView>,
          _isc.getType<_i0ehnxud.ConditionTrace>,
          _isc.getType<_i25sduw2.ConsoleAccessDeniedException>,
          _isc.getType<_idc37fao.ConsoleActor>,
          _isc.getType<_ig74vgso.ConsoleIncidentChange>,
          _isc.getType<_i6cg2w3j.ConsoleIncidentFeed>,
          _isc.getType<_irvacncc.ConsoleIncidentMember>,
          _isc.getType<_igb3pssa.ConsoleIncidentMemberRefresh>,
          _isc.getType<_isejapzu.ConsoleIncidentMembers>,
          _isc.getType<_il98gud7.ConsoleIncidentPart>,
          _isc.getType<_im3jblgo.ConsoleIncidentRelation>,
          _isc.getType<_i5x8vg67.ConsoleIncidentSnapshot>,
          _isc.getType<_iot3u54s.ConsoleIncidentView>,
          _isc.getType<_i56gwpgu.CorrelationGroupPartPreview>,
          _isc.getType<_i0wpsa5t.CorrelationPreview>,
          _isc.getType<_iexlqsx2.CorrelationRulePreview>,
          _isc.getType<_iywqxrq6.FeedEntry>,
          _isc.getType<_ijrqdfur.FeedPage>,
          _isc.getType<_ivrec9rl.FeedWakeUp>,
          _isc.getType<_i0zg1hdn.Icinga2ConsumerStatus>,
          _isc.getType<_id40rhfu.Icinga2ConsumerSync>,
          _isc.getType<_isa5z7yf.IncidentActionResult>,
          _isc.getType<_invsc010.IncidentConsoleException>,
          _isc.getType<_ia8fi2mr.IncidentOperatorException>,
          _isc.getType<_ihyy0mf2.IncidentOperatorNote>,
          _isc.getType<_inb7koqu.IncidentOperatorNotesPage>,
          _isc.getType<_iil3cq3h.InvalidCursorException>,
          _isc.getType<_ibaui0zg.MappingPreviewDiagnostic>,
          _isc.getType<_i20s3xik.MappingPreviewEvent>,
          _isc.getType<_ines6tzx.MappingPreviewResult>,
          _isc.getType<_i2ozkwub.MappingPreviewValidationError>,
          _isc.getType<_ik186lp1.MatcherFailureView>,
          _isc.getType<_id48nwxw.PersonPage>,
          _isc.getType<_icw7xtub.PersonSummary>,
          _isc.getType<_i1399vez.QueueFailure>,
          _isc.getType<_i3paal6y.QueueFailureFilter>,
          _isc.getType<_ijk6hojr.QueueFailureKind>,
          _isc.getType<_io00fnfh.QueueFailurePage>,
          _isc.getType<_ip4smbu4.QueueMaintenanceStatus>,
          _isc.getType<_i9vx28ve.QueueOperatorException>,
          _isc.getType<_ie72o327.QueueOutputStatus>,
          _isc.getType<_i738ir7t.QueueReplayItem>,
          _isc.getType<_ikvpqw3q.QueueReplayResult>,
          _isc.getType<_iylzdl71.QueueStatus>,
          _isc.getType<_i2oitrdy.RuleSimulationResult>,
          _isc.getType<_ingcfw9t.RuleTrace>,
          _isc.getType<_iujb78g5.SessionEnded>,
          _isc.getType<_iyev9wi0.SessionSummary>,
          _isc.getType<_ive8nofi.SignOutOutcome>,
          _isc.getType<_ikuwoq13.SignedInPerson>,
          _isc.getType<_i3ntsck3.SimulatedLabel>,
          _isc.getType<_ieclo1rh.SimulatedLink>,
          _isc.getType<_izi5l5xj.SimulationError>,
          _isc.getType<_iy99nx4o.StoredEnrichmentError>,
          _isc.getType<_iyz49jbz.AccessInputException?>,
          _isc.getType<_izvfz4io.AccessRefused?>,
          _isc.getType<_il2zoo25.AccessRefusedReason?>,
          _isc.getType<_i0d8csie.AccessUnavailable?>,
          _isc.getType<_icpfssac.AccessUnavailableReason?>,
          _isc.getType<_ikn0wxo5.ActionTrace?>,
          _isc.getType<_iz3t21fy.AlertSnapshot?>,
          _isc.getType<_i897ft9c.AlertView?>,
          _isc.getType<_i0ehnxud.ConditionTrace?>,
          _isc.getType<_i25sduw2.ConsoleAccessDeniedException?>,
          _isc.getType<_idc37fao.ConsoleActor?>,
          _isc.getType<_ig74vgso.ConsoleIncidentChange?>,
          _isc.getType<_i6cg2w3j.ConsoleIncidentFeed?>,
          _isc.getType<_irvacncc.ConsoleIncidentMember?>,
          _isc.getType<_igb3pssa.ConsoleIncidentMemberRefresh?>,
          _isc.getType<_isejapzu.ConsoleIncidentMembers?>,
          _isc.getType<_il98gud7.ConsoleIncidentPart?>,
          _isc.getType<_im3jblgo.ConsoleIncidentRelation?>,
          _isc.getType<_i5x8vg67.ConsoleIncidentSnapshot?>,
          _isc.getType<_iot3u54s.ConsoleIncidentView?>,
          _isc.getType<_i56gwpgu.CorrelationGroupPartPreview?>,
          _isc.getType<_i0wpsa5t.CorrelationPreview?>,
          _isc.getType<_iexlqsx2.CorrelationRulePreview?>,
          _isc.getType<_iywqxrq6.FeedEntry?>,
          _isc.getType<_ijrqdfur.FeedPage?>,
          _isc.getType<_ivrec9rl.FeedWakeUp?>,
          _isc.getType<_i0zg1hdn.Icinga2ConsumerStatus?>,
          _isc.getType<_id40rhfu.Icinga2ConsumerSync?>,
          _isc.getType<_isa5z7yf.IncidentActionResult?>,
          _isc.getType<_invsc010.IncidentConsoleException?>,
          _isc.getType<_ia8fi2mr.IncidentOperatorException?>,
          _isc.getType<_ihyy0mf2.IncidentOperatorNote?>,
          _isc.getType<_inb7koqu.IncidentOperatorNotesPage?>,
          _isc.getType<_iil3cq3h.InvalidCursorException?>,
          _isc.getType<_ibaui0zg.MappingPreviewDiagnostic?>,
          _isc.getType<_i20s3xik.MappingPreviewEvent?>,
          _isc.getType<_ines6tzx.MappingPreviewResult?>,
          _isc.getType<_i2ozkwub.MappingPreviewValidationError?>,
          _isc.getType<_ik186lp1.MatcherFailureView?>,
          _isc.getType<_id48nwxw.PersonPage?>,
          _isc.getType<_icw7xtub.PersonSummary?>,
          _isc.getType<_i1399vez.QueueFailure?>,
          _isc.getType<_i3paal6y.QueueFailureFilter?>,
          _isc.getType<_ijk6hojr.QueueFailureKind?>,
          _isc.getType<_io00fnfh.QueueFailurePage?>,
          _isc.getType<_ip4smbu4.QueueMaintenanceStatus?>,
          _isc.getType<_i9vx28ve.QueueOperatorException?>,
          _isc.getType<_ie72o327.QueueOutputStatus?>,
          _isc.getType<_i738ir7t.QueueReplayItem?>,
          _isc.getType<_ikvpqw3q.QueueReplayResult?>,
          _isc.getType<_iylzdl71.QueueStatus?>,
          _isc.getType<_i2oitrdy.RuleSimulationResult?>,
          _isc.getType<_ingcfw9t.RuleTrace?>,
          _isc.getType<_iujb78g5.SessionEnded?>,
          _isc.getType<_iyev9wi0.SessionSummary?>,
          _isc.getType<_ive8nofi.SignOutOutcome?>,
          _isc.getType<_ikuwoq13.SignedInPerson?>,
          _isc.getType<_i3ntsck3.SimulatedLabel?>,
          _isc.getType<_ieclo1rh.SimulatedLink?>,
          _isc.getType<_izi5l5xj.SimulationError?>,
          _isc.getType<_iy99nx4o.StoredEnrichmentError?>,
          _isc.getType<List<_i897ft9c.AlertView>>,
          _isc.getType<List<_ig74vgso.ConsoleIncidentChange>>,
          _isc.getType<List<_iot3u54s.ConsoleIncidentView>>,
          _isc.getType<List<String>>,
          _isc.getType<List<_irvacncc.ConsoleIncidentMember>>,
          _isc.getType<List<_im3jblgo.ConsoleIncidentRelation>>,
          _isc.getType<List<_im3jblgo.ConsoleIncidentRelation>?>,
          _isc.getType<List<_il98gud7.ConsoleIncidentPart>>,
          _isc.getType<List<_iexlqsx2.CorrelationRulePreview>>,
          _isc.getType<List<_i0ehnxud.ConditionTrace>>,
          _isc.getType<List<_i56gwpgu.CorrelationGroupPartPreview>>,
          _isc.getType<List<_iywqxrq6.FeedEntry>>,
          _isc.getType<Map<String, int>>,
          _isc.getType<List<_ihyy0mf2.IncidentOperatorNote>>,
          _isc.getType<List<_i20s3xik.MappingPreviewEvent>>,
          _isc.getType<List<_ibaui0zg.MappingPreviewDiagnostic>>,
          _isc.getType<List<_icw7xtub.PersonSummary>>,
          _isc.getType<List<_i1399vez.QueueFailure>>,
          _isc.getType<List<_i738ir7t.QueueReplayItem>>,
          _isc.getType<List<_ie72o327.QueueOutputStatus>>,
          _isc.getType<List<_ip4smbu4.QueueMaintenanceStatus>>,
          _isc.getType<List<_ingcfw9t.RuleTrace>>,
          _isc.getType<List<_i3ntsck3.SimulatedLabel>>,
          _isc.getType<List<_ieclo1rh.SimulatedLink>>,
          _isc.getType<List<_i3ntsck3.SimulatedLabel>?>,
          _isc.getType<List<_iy99nx4o.StoredEnrichmentError>>,
          _isc.getType<List<_iy99nx4o.StoredEnrichmentError>?>,
          _isc.getType<List<_ikn0wxo5.ActionTrace>>,
          _isc.getType<List<String>>,
          _isc.getType<List<String>?>,
          _isc.getType<List<_iia8tv24.SessionSummary>>,
        ],
        modules: const [],
        classNames: const [
          'AccessInputException',
          'AccessRefused',
          'AccessRefusedReason',
          'AccessUnavailable',
          'AccessUnavailableReason',
          'ActionTrace',
          'AlertSnapshot',
          'AlertView',
          'ConditionTrace',
          'ConsoleAccessDeniedException',
          'ConsoleActor',
          'ConsoleIncidentChange',
          'ConsoleIncidentFeed',
          'ConsoleIncidentMember',
          'ConsoleIncidentMemberRefresh',
          'ConsoleIncidentMembers',
          'ConsoleIncidentPart',
          'ConsoleIncidentRelation',
          'ConsoleIncidentSnapshot',
          'ConsoleIncidentView',
          'CorrelationGroupPartPreview',
          'CorrelationPreview',
          'CorrelationRulePreview',
          'FeedEntry',
          'FeedPage',
          'FeedWakeUp',
          'Icinga2ConsumerStatus',
          'Icinga2ConsumerSync',
          'IncidentActionResult',
          'IncidentConsoleException',
          'IncidentOperatorException',
          'IncidentOperatorNote',
          'IncidentOperatorNotesPage',
          'InvalidCursorException',
          'MappingPreviewDiagnostic',
          'MappingPreviewEvent',
          'MappingPreviewResult',
          'MappingPreviewValidationError',
          'MatcherFailureView',
          'PersonPage',
          'PersonSummary',
          'QueueFailure',
          'QueueFailureFilter',
          'QueueFailureKind',
          'QueueFailurePage',
          'QueueMaintenanceStatus',
          'QueueOperatorException',
          'QueueOutputStatus',
          'QueueReplayItem',
          'QueueReplayResult',
          'QueueStatus',
          'RuleSimulationResult',
          'RuleTrace',
          'SessionEnded',
          'SessionSummary',
          'SignOutOutcome',
          'SignedInPerson',
          'SimulatedLabel',
          'SimulatedLink',
          'SimulationError',
          'StoredEnrichmentError',
        ],
      );

  static String? getClassNameFromObjectJson(dynamic data) =>
      _isc.ProtocolDeserialization.readClassName(data);

  @override
  T deserialize<T>(
    dynamic data, [
    Type? t,
  ]) {
    t ??= T;
    final rawDataClassName = _isc.ProtocolDeserialization.readClassName(data);
    final dataClassName = rawDataClassName;
    if (dataClassName != null && dataClassName != getClassNameForType(t)) {
      try {
        return deserializeByClassName({
          'className': dataClassName,
          'data': data,
        });
      } on _isc.DeserializationClassNameNotFoundException catch (_) {
        // If the className is not recognized (e.g., older client receiving
        // data with a new subtype), fall back to deserializing without the
        // className, using the expected type T.
      }
    }

    if (t == _iyz49jbz.AccessInputException) {
      return _iyz49jbz.AccessInputException.fromJson(data) as T;
    }
    if (t == _izvfz4io.AccessRefused) {
      return _izvfz4io.AccessRefused.fromJson(data) as T;
    }
    if (t == _il2zoo25.AccessRefusedReason) {
      return _il2zoo25.AccessRefusedReason.fromJson(data) as T;
    }
    if (t == _i0d8csie.AccessUnavailable) {
      return _i0d8csie.AccessUnavailable.fromJson(data) as T;
    }
    if (t == _icpfssac.AccessUnavailableReason) {
      return _icpfssac.AccessUnavailableReason.fromJson(data) as T;
    }
    if (t == _ikn0wxo5.ActionTrace) {
      return _ikn0wxo5.ActionTrace.fromJson(data) as T;
    }
    if (t == _iz3t21fy.AlertSnapshot) {
      return _iz3t21fy.AlertSnapshot.fromJson(data) as T;
    }
    if (t == _i897ft9c.AlertView) {
      return _i897ft9c.AlertView.fromJson(data) as T;
    }
    if (t == _i0ehnxud.ConditionTrace) {
      return _i0ehnxud.ConditionTrace.fromJson(data) as T;
    }
    if (t == _i25sduw2.ConsoleAccessDeniedException) {
      return _i25sduw2.ConsoleAccessDeniedException.fromJson(data) as T;
    }
    if (t == _idc37fao.ConsoleActor) {
      return _idc37fao.ConsoleActor.fromJson(data) as T;
    }
    if (t == _ig74vgso.ConsoleIncidentChange) {
      return _ig74vgso.ConsoleIncidentChange.fromJson(data) as T;
    }
    if (t == _i6cg2w3j.ConsoleIncidentFeed) {
      return _i6cg2w3j.ConsoleIncidentFeed.fromJson(data) as T;
    }
    if (t == _irvacncc.ConsoleIncidentMember) {
      return _irvacncc.ConsoleIncidentMember.fromJson(data) as T;
    }
    if (t == _igb3pssa.ConsoleIncidentMemberRefresh) {
      return _igb3pssa.ConsoleIncidentMemberRefresh.fromJson(data) as T;
    }
    if (t == _isejapzu.ConsoleIncidentMembers) {
      return _isejapzu.ConsoleIncidentMembers.fromJson(data) as T;
    }
    if (t == _il98gud7.ConsoleIncidentPart) {
      return _il98gud7.ConsoleIncidentPart.fromJson(data) as T;
    }
    if (t == _im3jblgo.ConsoleIncidentRelation) {
      return _im3jblgo.ConsoleIncidentRelation.fromJson(data) as T;
    }
    if (t == _i5x8vg67.ConsoleIncidentSnapshot) {
      return _i5x8vg67.ConsoleIncidentSnapshot.fromJson(data) as T;
    }
    if (t == _iot3u54s.ConsoleIncidentView) {
      return _iot3u54s.ConsoleIncidentView.fromJson(data) as T;
    }
    if (t == _i56gwpgu.CorrelationGroupPartPreview) {
      return _i56gwpgu.CorrelationGroupPartPreview.fromJson(data) as T;
    }
    if (t == _i0wpsa5t.CorrelationPreview) {
      return _i0wpsa5t.CorrelationPreview.fromJson(data) as T;
    }
    if (t == _iexlqsx2.CorrelationRulePreview) {
      return _iexlqsx2.CorrelationRulePreview.fromJson(data) as T;
    }
    if (t == _iywqxrq6.FeedEntry) {
      return _iywqxrq6.FeedEntry.fromJson(data) as T;
    }
    if (t == _ijrqdfur.FeedPage) {
      return _ijrqdfur.FeedPage.fromJson(data) as T;
    }
    if (t == _ivrec9rl.FeedWakeUp) {
      return _ivrec9rl.FeedWakeUp.fromJson(data) as T;
    }
    if (t == _i0zg1hdn.Icinga2ConsumerStatus) {
      return _i0zg1hdn.Icinga2ConsumerStatus.fromJson(data) as T;
    }
    if (t == _id40rhfu.Icinga2ConsumerSync) {
      return _id40rhfu.Icinga2ConsumerSync.fromJson(data) as T;
    }
    if (t == _isa5z7yf.IncidentActionResult) {
      return _isa5z7yf.IncidentActionResult.fromJson(data) as T;
    }
    if (t == _invsc010.IncidentConsoleException) {
      return _invsc010.IncidentConsoleException.fromJson(data) as T;
    }
    if (t == _ia8fi2mr.IncidentOperatorException) {
      return _ia8fi2mr.IncidentOperatorException.fromJson(data) as T;
    }
    if (t == _ihyy0mf2.IncidentOperatorNote) {
      return _ihyy0mf2.IncidentOperatorNote.fromJson(data) as T;
    }
    if (t == _inb7koqu.IncidentOperatorNotesPage) {
      return _inb7koqu.IncidentOperatorNotesPage.fromJson(data) as T;
    }
    if (t == _iil3cq3h.InvalidCursorException) {
      return _iil3cq3h.InvalidCursorException.fromJson(data) as T;
    }
    if (t == _ibaui0zg.MappingPreviewDiagnostic) {
      return _ibaui0zg.MappingPreviewDiagnostic.fromJson(data) as T;
    }
    if (t == _i20s3xik.MappingPreviewEvent) {
      return _i20s3xik.MappingPreviewEvent.fromJson(data) as T;
    }
    if (t == _ines6tzx.MappingPreviewResult) {
      return _ines6tzx.MappingPreviewResult.fromJson(data) as T;
    }
    if (t == _i2ozkwub.MappingPreviewValidationError) {
      return _i2ozkwub.MappingPreviewValidationError.fromJson(data) as T;
    }
    if (t == _ik186lp1.MatcherFailureView) {
      return _ik186lp1.MatcherFailureView.fromJson(data) as T;
    }
    if (t == _id48nwxw.PersonPage) {
      return _id48nwxw.PersonPage.fromJson(data) as T;
    }
    if (t == _icw7xtub.PersonSummary) {
      return _icw7xtub.PersonSummary.fromJson(data) as T;
    }
    if (t == _i1399vez.QueueFailure) {
      return _i1399vez.QueueFailure.fromJson(data) as T;
    }
    if (t == _i3paal6y.QueueFailureFilter) {
      return _i3paal6y.QueueFailureFilter.fromJson(data) as T;
    }
    if (t == _ijk6hojr.QueueFailureKind) {
      return _ijk6hojr.QueueFailureKind.fromJson(data) as T;
    }
    if (t == _io00fnfh.QueueFailurePage) {
      return _io00fnfh.QueueFailurePage.fromJson(data) as T;
    }
    if (t == _ip4smbu4.QueueMaintenanceStatus) {
      return _ip4smbu4.QueueMaintenanceStatus.fromJson(data) as T;
    }
    if (t == _i9vx28ve.QueueOperatorException) {
      return _i9vx28ve.QueueOperatorException.fromJson(data) as T;
    }
    if (t == _ie72o327.QueueOutputStatus) {
      return _ie72o327.QueueOutputStatus.fromJson(data) as T;
    }
    if (t == _i738ir7t.QueueReplayItem) {
      return _i738ir7t.QueueReplayItem.fromJson(data) as T;
    }
    if (t == _ikvpqw3q.QueueReplayResult) {
      return _ikvpqw3q.QueueReplayResult.fromJson(data) as T;
    }
    if (t == _iylzdl71.QueueStatus) {
      return _iylzdl71.QueueStatus.fromJson(data) as T;
    }
    if (t == _i2oitrdy.RuleSimulationResult) {
      return _i2oitrdy.RuleSimulationResult.fromJson(data) as T;
    }
    if (t == _ingcfw9t.RuleTrace) {
      return _ingcfw9t.RuleTrace.fromJson(data) as T;
    }
    if (t == _iujb78g5.SessionEnded) {
      return _iujb78g5.SessionEnded.fromJson(data) as T;
    }
    if (t == _iyev9wi0.SessionSummary) {
      return _iyev9wi0.SessionSummary.fromJson(data) as T;
    }
    if (t == _ive8nofi.SignOutOutcome) {
      return _ive8nofi.SignOutOutcome.fromJson(data) as T;
    }
    if (t == _ikuwoq13.SignedInPerson) {
      return _ikuwoq13.SignedInPerson.fromJson(data) as T;
    }
    if (t == _i3ntsck3.SimulatedLabel) {
      return _i3ntsck3.SimulatedLabel.fromJson(data) as T;
    }
    if (t == _ieclo1rh.SimulatedLink) {
      return _ieclo1rh.SimulatedLink.fromJson(data) as T;
    }
    if (t == _izi5l5xj.SimulationError) {
      return _izi5l5xj.SimulationError.fromJson(data) as T;
    }
    if (t == _iy99nx4o.StoredEnrichmentError) {
      return _iy99nx4o.StoredEnrichmentError.fromJson(data) as T;
    }
    if (t == _isc.getType<_iyz49jbz.AccessInputException?>()) {
      return (data != null
              ? _iyz49jbz.AccessInputException.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_izvfz4io.AccessRefused?>()) {
      return (data != null ? _izvfz4io.AccessRefused.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_il2zoo25.AccessRefusedReason?>()) {
      return (data != null
              ? _il2zoo25.AccessRefusedReason.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_i0d8csie.AccessUnavailable?>()) {
      return (data != null ? _i0d8csie.AccessUnavailable.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_icpfssac.AccessUnavailableReason?>()) {
      return (data != null
              ? _icpfssac.AccessUnavailableReason.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_ikn0wxo5.ActionTrace?>()) {
      return (data != null ? _ikn0wxo5.ActionTrace.fromJson(data) : null) as T;
    }
    if (t == _isc.getType<_iz3t21fy.AlertSnapshot?>()) {
      return (data != null ? _iz3t21fy.AlertSnapshot.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_i897ft9c.AlertView?>()) {
      return (data != null ? _i897ft9c.AlertView.fromJson(data) : null) as T;
    }
    if (t == _isc.getType<_i0ehnxud.ConditionTrace?>()) {
      return (data != null ? _i0ehnxud.ConditionTrace.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_i25sduw2.ConsoleAccessDeniedException?>()) {
      return (data != null
              ? _i25sduw2.ConsoleAccessDeniedException.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_idc37fao.ConsoleActor?>()) {
      return (data != null ? _idc37fao.ConsoleActor.fromJson(data) : null) as T;
    }
    if (t == _isc.getType<_ig74vgso.ConsoleIncidentChange?>()) {
      return (data != null
              ? _ig74vgso.ConsoleIncidentChange.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_i6cg2w3j.ConsoleIncidentFeed?>()) {
      return (data != null
              ? _i6cg2w3j.ConsoleIncidentFeed.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_irvacncc.ConsoleIncidentMember?>()) {
      return (data != null
              ? _irvacncc.ConsoleIncidentMember.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_igb3pssa.ConsoleIncidentMemberRefresh?>()) {
      return (data != null
              ? _igb3pssa.ConsoleIncidentMemberRefresh.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_isejapzu.ConsoleIncidentMembers?>()) {
      return (data != null
              ? _isejapzu.ConsoleIncidentMembers.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_il98gud7.ConsoleIncidentPart?>()) {
      return (data != null
              ? _il98gud7.ConsoleIncidentPart.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_im3jblgo.ConsoleIncidentRelation?>()) {
      return (data != null
              ? _im3jblgo.ConsoleIncidentRelation.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_i5x8vg67.ConsoleIncidentSnapshot?>()) {
      return (data != null
              ? _i5x8vg67.ConsoleIncidentSnapshot.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_iot3u54s.ConsoleIncidentView?>()) {
      return (data != null
              ? _iot3u54s.ConsoleIncidentView.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_i56gwpgu.CorrelationGroupPartPreview?>()) {
      return (data != null
              ? _i56gwpgu.CorrelationGroupPartPreview.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_i0wpsa5t.CorrelationPreview?>()) {
      return (data != null ? _i0wpsa5t.CorrelationPreview.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_iexlqsx2.CorrelationRulePreview?>()) {
      return (data != null
              ? _iexlqsx2.CorrelationRulePreview.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_iywqxrq6.FeedEntry?>()) {
      return (data != null ? _iywqxrq6.FeedEntry.fromJson(data) : null) as T;
    }
    if (t == _isc.getType<_ijrqdfur.FeedPage?>()) {
      return (data != null ? _ijrqdfur.FeedPage.fromJson(data) : null) as T;
    }
    if (t == _isc.getType<_ivrec9rl.FeedWakeUp?>()) {
      return (data != null ? _ivrec9rl.FeedWakeUp.fromJson(data) : null) as T;
    }
    if (t == _isc.getType<_i0zg1hdn.Icinga2ConsumerStatus?>()) {
      return (data != null
              ? _i0zg1hdn.Icinga2ConsumerStatus.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_id40rhfu.Icinga2ConsumerSync?>()) {
      return (data != null
              ? _id40rhfu.Icinga2ConsumerSync.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_isa5z7yf.IncidentActionResult?>()) {
      return (data != null
              ? _isa5z7yf.IncidentActionResult.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_invsc010.IncidentConsoleException?>()) {
      return (data != null
              ? _invsc010.IncidentConsoleException.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_ia8fi2mr.IncidentOperatorException?>()) {
      return (data != null
              ? _ia8fi2mr.IncidentOperatorException.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_ihyy0mf2.IncidentOperatorNote?>()) {
      return (data != null
              ? _ihyy0mf2.IncidentOperatorNote.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_inb7koqu.IncidentOperatorNotesPage?>()) {
      return (data != null
              ? _inb7koqu.IncidentOperatorNotesPage.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_iil3cq3h.InvalidCursorException?>()) {
      return (data != null
              ? _iil3cq3h.InvalidCursorException.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_ibaui0zg.MappingPreviewDiagnostic?>()) {
      return (data != null
              ? _ibaui0zg.MappingPreviewDiagnostic.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_i20s3xik.MappingPreviewEvent?>()) {
      return (data != null
              ? _i20s3xik.MappingPreviewEvent.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_ines6tzx.MappingPreviewResult?>()) {
      return (data != null
              ? _ines6tzx.MappingPreviewResult.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_i2ozkwub.MappingPreviewValidationError?>()) {
      return (data != null
              ? _i2ozkwub.MappingPreviewValidationError.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_ik186lp1.MatcherFailureView?>()) {
      return (data != null ? _ik186lp1.MatcherFailureView.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_id48nwxw.PersonPage?>()) {
      return (data != null ? _id48nwxw.PersonPage.fromJson(data) : null) as T;
    }
    if (t == _isc.getType<_icw7xtub.PersonSummary?>()) {
      return (data != null ? _icw7xtub.PersonSummary.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_i1399vez.QueueFailure?>()) {
      return (data != null ? _i1399vez.QueueFailure.fromJson(data) : null) as T;
    }
    if (t == _isc.getType<_i3paal6y.QueueFailureFilter?>()) {
      return (data != null ? _i3paal6y.QueueFailureFilter.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_ijk6hojr.QueueFailureKind?>()) {
      return (data != null ? _ijk6hojr.QueueFailureKind.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_io00fnfh.QueueFailurePage?>()) {
      return (data != null ? _io00fnfh.QueueFailurePage.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_ip4smbu4.QueueMaintenanceStatus?>()) {
      return (data != null
              ? _ip4smbu4.QueueMaintenanceStatus.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_i9vx28ve.QueueOperatorException?>()) {
      return (data != null
              ? _i9vx28ve.QueueOperatorException.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_ie72o327.QueueOutputStatus?>()) {
      return (data != null ? _ie72o327.QueueOutputStatus.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_i738ir7t.QueueReplayItem?>()) {
      return (data != null ? _i738ir7t.QueueReplayItem.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_ikvpqw3q.QueueReplayResult?>()) {
      return (data != null ? _ikvpqw3q.QueueReplayResult.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_iylzdl71.QueueStatus?>()) {
      return (data != null ? _iylzdl71.QueueStatus.fromJson(data) : null) as T;
    }
    if (t == _isc.getType<_i2oitrdy.RuleSimulationResult?>()) {
      return (data != null
              ? _i2oitrdy.RuleSimulationResult.fromJson(data)
              : null)
          as T;
    }
    if (t == _isc.getType<_ingcfw9t.RuleTrace?>()) {
      return (data != null ? _ingcfw9t.RuleTrace.fromJson(data) : null) as T;
    }
    if (t == _isc.getType<_iujb78g5.SessionEnded?>()) {
      return (data != null ? _iujb78g5.SessionEnded.fromJson(data) : null) as T;
    }
    if (t == _isc.getType<_iyev9wi0.SessionSummary?>()) {
      return (data != null ? _iyev9wi0.SessionSummary.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_ive8nofi.SignOutOutcome?>()) {
      return (data != null ? _ive8nofi.SignOutOutcome.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_ikuwoq13.SignedInPerson?>()) {
      return (data != null ? _ikuwoq13.SignedInPerson.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_i3ntsck3.SimulatedLabel?>()) {
      return (data != null ? _i3ntsck3.SimulatedLabel.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_ieclo1rh.SimulatedLink?>()) {
      return (data != null ? _ieclo1rh.SimulatedLink.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_izi5l5xj.SimulationError?>()) {
      return (data != null ? _izi5l5xj.SimulationError.fromJson(data) : null)
          as T;
    }
    if (t == _isc.getType<_iy99nx4o.StoredEnrichmentError?>()) {
      return (data != null
              ? _iy99nx4o.StoredEnrichmentError.fromJson(data)
              : null)
          as T;
    }
    if (t == List<_i897ft9c.AlertView>) {
      return (data as List)
              .map((e) => deserialize<_i897ft9c.AlertView>(e))
              .toList()
          as T;
    }
    if (t == List<_ig74vgso.ConsoleIncidentChange>) {
      return (data as List)
              .map((e) => deserialize<_ig74vgso.ConsoleIncidentChange>(e))
              .toList()
          as T;
    }
    if (t == List<_iot3u54s.ConsoleIncidentView>) {
      return (data as List)
              .map((e) => deserialize<_iot3u54s.ConsoleIncidentView>(e))
              .toList()
          as T;
    }
    if (t == List<String>) {
      return (data as List).map((e) => deserialize<String>(e)).toList() as T;
    }
    if (t == List<_irvacncc.ConsoleIncidentMember>) {
      return (data as List)
              .map((e) => deserialize<_irvacncc.ConsoleIncidentMember>(e))
              .toList()
          as T;
    }
    if (t == List<_im3jblgo.ConsoleIncidentRelation>) {
      return (data as List)
              .map((e) => deserialize<_im3jblgo.ConsoleIncidentRelation>(e))
              .toList()
          as T;
    }
    if (t == _isc.getType<List<_im3jblgo.ConsoleIncidentRelation>?>()) {
      return (data != null
              ? (data as List)
                    .map(
                      (e) => deserialize<_im3jblgo.ConsoleIncidentRelation>(e),
                    )
                    .toList()
              : null)
          as T;
    }
    if (t == List<_il98gud7.ConsoleIncidentPart>) {
      return (data as List)
              .map((e) => deserialize<_il98gud7.ConsoleIncidentPart>(e))
              .toList()
          as T;
    }
    if (t == List<_iexlqsx2.CorrelationRulePreview>) {
      return (data as List)
              .map((e) => deserialize<_iexlqsx2.CorrelationRulePreview>(e))
              .toList()
          as T;
    }
    if (t == List<_i0ehnxud.ConditionTrace>) {
      return (data as List)
              .map((e) => deserialize<_i0ehnxud.ConditionTrace>(e))
              .toList()
          as T;
    }
    if (t == List<_i56gwpgu.CorrelationGroupPartPreview>) {
      return (data as List)
              .map((e) => deserialize<_i56gwpgu.CorrelationGroupPartPreview>(e))
              .toList()
          as T;
    }
    if (t == List<_iywqxrq6.FeedEntry>) {
      return (data as List)
              .map((e) => deserialize<_iywqxrq6.FeedEntry>(e))
              .toList()
          as T;
    }
    if (t == Map<String, int>) {
      return (data as Map).map(
            (k, v) => MapEntry(deserialize<String>(k), deserialize<int>(v)),
          )
          as T;
    }
    if (t == List<_ihyy0mf2.IncidentOperatorNote>) {
      return (data as List)
              .map((e) => deserialize<_ihyy0mf2.IncidentOperatorNote>(e))
              .toList()
          as T;
    }
    if (t == List<_i20s3xik.MappingPreviewEvent>) {
      return (data as List)
              .map((e) => deserialize<_i20s3xik.MappingPreviewEvent>(e))
              .toList()
          as T;
    }
    if (t == List<_ibaui0zg.MappingPreviewDiagnostic>) {
      return (data as List)
              .map((e) => deserialize<_ibaui0zg.MappingPreviewDiagnostic>(e))
              .toList()
          as T;
    }
    if (t == List<_icw7xtub.PersonSummary>) {
      return (data as List)
              .map((e) => deserialize<_icw7xtub.PersonSummary>(e))
              .toList()
          as T;
    }
    if (t == List<_i1399vez.QueueFailure>) {
      return (data as List)
              .map((e) => deserialize<_i1399vez.QueueFailure>(e))
              .toList()
          as T;
    }
    if (t == List<_i738ir7t.QueueReplayItem>) {
      return (data as List)
              .map((e) => deserialize<_i738ir7t.QueueReplayItem>(e))
              .toList()
          as T;
    }
    if (t == List<_ie72o327.QueueOutputStatus>) {
      return (data as List)
              .map((e) => deserialize<_ie72o327.QueueOutputStatus>(e))
              .toList()
          as T;
    }
    if (t == List<_ip4smbu4.QueueMaintenanceStatus>) {
      return (data as List)
              .map((e) => deserialize<_ip4smbu4.QueueMaintenanceStatus>(e))
              .toList()
          as T;
    }
    if (t == List<_ingcfw9t.RuleTrace>) {
      return (data as List)
              .map((e) => deserialize<_ingcfw9t.RuleTrace>(e))
              .toList()
          as T;
    }
    if (t == List<_i3ntsck3.SimulatedLabel>) {
      return (data as List)
              .map((e) => deserialize<_i3ntsck3.SimulatedLabel>(e))
              .toList()
          as T;
    }
    if (t == List<_ieclo1rh.SimulatedLink>) {
      return (data as List)
              .map((e) => deserialize<_ieclo1rh.SimulatedLink>(e))
              .toList()
          as T;
    }
    if (t == _isc.getType<List<_i3ntsck3.SimulatedLabel>?>()) {
      return (data != null
              ? (data as List)
                    .map((e) => deserialize<_i3ntsck3.SimulatedLabel>(e))
                    .toList()
              : null)
          as T;
    }
    if (t == List<_iy99nx4o.StoredEnrichmentError>) {
      return (data as List)
              .map((e) => deserialize<_iy99nx4o.StoredEnrichmentError>(e))
              .toList()
          as T;
    }
    if (t == _isc.getType<List<_iy99nx4o.StoredEnrichmentError>?>()) {
      return (data != null
              ? (data as List)
                    .map((e) => deserialize<_iy99nx4o.StoredEnrichmentError>(e))
                    .toList()
              : null)
          as T;
    }
    if (t == List<_ikn0wxo5.ActionTrace>) {
      return (data as List)
              .map((e) => deserialize<_ikn0wxo5.ActionTrace>(e))
              .toList()
          as T;
    }
    if (t == List<String>) {
      return (data as List).map((e) => deserialize<String>(e)).toList() as T;
    }
    if (t == _isc.getType<List<String>?>()) {
      return (data != null
              ? (data as List).map((e) => deserialize<String>(e)).toList()
              : null)
          as T;
    }
    if (t == List<_iia8tv24.SessionSummary>) {
      return (data as List)
              .map((e) => deserialize<_iia8tv24.SessionSummary>(e))
              .toList()
          as T;
    }
    return super.deserialize<T>(data, t);
  }

  static String? getClassNameForType(Type type) {
    return switch (type) {
      _iyz49jbz.AccessInputException => 'AccessInputException',
      _izvfz4io.AccessRefused => 'AccessRefused',
      _il2zoo25.AccessRefusedReason => 'AccessRefusedReason',
      _i0d8csie.AccessUnavailable => 'AccessUnavailable',
      _icpfssac.AccessUnavailableReason => 'AccessUnavailableReason',
      _ikn0wxo5.ActionTrace => 'ActionTrace',
      _iz3t21fy.AlertSnapshot => 'AlertSnapshot',
      _i897ft9c.AlertView => 'AlertView',
      _i0ehnxud.ConditionTrace => 'ConditionTrace',
      _i25sduw2.ConsoleAccessDeniedException => 'ConsoleAccessDeniedException',
      _idc37fao.ConsoleActor => 'ConsoleActor',
      _ig74vgso.ConsoleIncidentChange => 'ConsoleIncidentChange',
      _i6cg2w3j.ConsoleIncidentFeed => 'ConsoleIncidentFeed',
      _irvacncc.ConsoleIncidentMember => 'ConsoleIncidentMember',
      _igb3pssa.ConsoleIncidentMemberRefresh => 'ConsoleIncidentMemberRefresh',
      _isejapzu.ConsoleIncidentMembers => 'ConsoleIncidentMembers',
      _il98gud7.ConsoleIncidentPart => 'ConsoleIncidentPart',
      _im3jblgo.ConsoleIncidentRelation => 'ConsoleIncidentRelation',
      _i5x8vg67.ConsoleIncidentSnapshot => 'ConsoleIncidentSnapshot',
      _iot3u54s.ConsoleIncidentView => 'ConsoleIncidentView',
      _i56gwpgu.CorrelationGroupPartPreview => 'CorrelationGroupPartPreview',
      _i0wpsa5t.CorrelationPreview => 'CorrelationPreview',
      _iexlqsx2.CorrelationRulePreview => 'CorrelationRulePreview',
      _iywqxrq6.FeedEntry => 'FeedEntry',
      _ijrqdfur.FeedPage => 'FeedPage',
      _ivrec9rl.FeedWakeUp => 'FeedWakeUp',
      _i0zg1hdn.Icinga2ConsumerStatus => 'Icinga2ConsumerStatus',
      _id40rhfu.Icinga2ConsumerSync => 'Icinga2ConsumerSync',
      _isa5z7yf.IncidentActionResult => 'IncidentActionResult',
      _invsc010.IncidentConsoleException => 'IncidentConsoleException',
      _ia8fi2mr.IncidentOperatorException => 'IncidentOperatorException',
      _ihyy0mf2.IncidentOperatorNote => 'IncidentOperatorNote',
      _inb7koqu.IncidentOperatorNotesPage => 'IncidentOperatorNotesPage',
      _iil3cq3h.InvalidCursorException => 'InvalidCursorException',
      _ibaui0zg.MappingPreviewDiagnostic => 'MappingPreviewDiagnostic',
      _i20s3xik.MappingPreviewEvent => 'MappingPreviewEvent',
      _ines6tzx.MappingPreviewResult => 'MappingPreviewResult',
      _i2ozkwub.MappingPreviewValidationError =>
        'MappingPreviewValidationError',
      _ik186lp1.MatcherFailureView => 'MatcherFailureView',
      _id48nwxw.PersonPage => 'PersonPage',
      _icw7xtub.PersonSummary => 'PersonSummary',
      _i1399vez.QueueFailure => 'QueueFailure',
      _i3paal6y.QueueFailureFilter => 'QueueFailureFilter',
      _ijk6hojr.QueueFailureKind => 'QueueFailureKind',
      _io00fnfh.QueueFailurePage => 'QueueFailurePage',
      _ip4smbu4.QueueMaintenanceStatus => 'QueueMaintenanceStatus',
      _i9vx28ve.QueueOperatorException => 'QueueOperatorException',
      _ie72o327.QueueOutputStatus => 'QueueOutputStatus',
      _i738ir7t.QueueReplayItem => 'QueueReplayItem',
      _ikvpqw3q.QueueReplayResult => 'QueueReplayResult',
      _iylzdl71.QueueStatus => 'QueueStatus',
      _i2oitrdy.RuleSimulationResult => 'RuleSimulationResult',
      _ingcfw9t.RuleTrace => 'RuleTrace',
      _iujb78g5.SessionEnded => 'SessionEnded',
      _iyev9wi0.SessionSummary => 'SessionSummary',
      _ive8nofi.SignOutOutcome => 'SignOutOutcome',
      _ikuwoq13.SignedInPerson => 'SignedInPerson',
      _i3ntsck3.SimulatedLabel => 'SimulatedLabel',
      _ieclo1rh.SimulatedLink => 'SimulatedLink',
      _izi5l5xj.SimulationError => 'SimulationError',
      _iy99nx4o.StoredEnrichmentError => 'StoredEnrichmentError',
      _ => null,
    };
  }

  @override
  String? getClassNameForObject(Object? data) {
    String? className = super.getClassNameForObject(data);
    if (className != null) return className;

    if (data is Map<String, dynamic> && data['__className__'] is String) {
      return (data['__className__'] as String).replaceFirst('correlia.', '');
    }

    switch (data) {
      case _iyz49jbz.AccessInputException():
        return 'AccessInputException';
      case _izvfz4io.AccessRefused():
        return 'AccessRefused';
      case _il2zoo25.AccessRefusedReason():
        return 'AccessRefusedReason';
      case _i0d8csie.AccessUnavailable():
        return 'AccessUnavailable';
      case _icpfssac.AccessUnavailableReason():
        return 'AccessUnavailableReason';
      case _ikn0wxo5.ActionTrace():
        return 'ActionTrace';
      case _iz3t21fy.AlertSnapshot():
        return 'AlertSnapshot';
      case _i897ft9c.AlertView():
        return 'AlertView';
      case _i0ehnxud.ConditionTrace():
        return 'ConditionTrace';
      case _i25sduw2.ConsoleAccessDeniedException():
        return 'ConsoleAccessDeniedException';
      case _idc37fao.ConsoleActor():
        return 'ConsoleActor';
      case _ig74vgso.ConsoleIncidentChange():
        return 'ConsoleIncidentChange';
      case _i6cg2w3j.ConsoleIncidentFeed():
        return 'ConsoleIncidentFeed';
      case _irvacncc.ConsoleIncidentMember():
        return 'ConsoleIncidentMember';
      case _igb3pssa.ConsoleIncidentMemberRefresh():
        return 'ConsoleIncidentMemberRefresh';
      case _isejapzu.ConsoleIncidentMembers():
        return 'ConsoleIncidentMembers';
      case _il98gud7.ConsoleIncidentPart():
        return 'ConsoleIncidentPart';
      case _im3jblgo.ConsoleIncidentRelation():
        return 'ConsoleIncidentRelation';
      case _i5x8vg67.ConsoleIncidentSnapshot():
        return 'ConsoleIncidentSnapshot';
      case _iot3u54s.ConsoleIncidentView():
        return 'ConsoleIncidentView';
      case _i56gwpgu.CorrelationGroupPartPreview():
        return 'CorrelationGroupPartPreview';
      case _i0wpsa5t.CorrelationPreview():
        return 'CorrelationPreview';
      case _iexlqsx2.CorrelationRulePreview():
        return 'CorrelationRulePreview';
      case _iywqxrq6.FeedEntry():
        return 'FeedEntry';
      case _ijrqdfur.FeedPage():
        return 'FeedPage';
      case _ivrec9rl.FeedWakeUp():
        return 'FeedWakeUp';
      case _i0zg1hdn.Icinga2ConsumerStatus():
        return 'Icinga2ConsumerStatus';
      case _id40rhfu.Icinga2ConsumerSync():
        return 'Icinga2ConsumerSync';
      case _isa5z7yf.IncidentActionResult():
        return 'IncidentActionResult';
      case _invsc010.IncidentConsoleException():
        return 'IncidentConsoleException';
      case _ia8fi2mr.IncidentOperatorException():
        return 'IncidentOperatorException';
      case _ihyy0mf2.IncidentOperatorNote():
        return 'IncidentOperatorNote';
      case _inb7koqu.IncidentOperatorNotesPage():
        return 'IncidentOperatorNotesPage';
      case _iil3cq3h.InvalidCursorException():
        return 'InvalidCursorException';
      case _ibaui0zg.MappingPreviewDiagnostic():
        return 'MappingPreviewDiagnostic';
      case _i20s3xik.MappingPreviewEvent():
        return 'MappingPreviewEvent';
      case _ines6tzx.MappingPreviewResult():
        return 'MappingPreviewResult';
      case _i2ozkwub.MappingPreviewValidationError():
        return 'MappingPreviewValidationError';
      case _ik186lp1.MatcherFailureView():
        return 'MatcherFailureView';
      case _id48nwxw.PersonPage():
        return 'PersonPage';
      case _icw7xtub.PersonSummary():
        return 'PersonSummary';
      case _i1399vez.QueueFailure():
        return 'QueueFailure';
      case _i3paal6y.QueueFailureFilter():
        return 'QueueFailureFilter';
      case _ijk6hojr.QueueFailureKind():
        return 'QueueFailureKind';
      case _io00fnfh.QueueFailurePage():
        return 'QueueFailurePage';
      case _ip4smbu4.QueueMaintenanceStatus():
        return 'QueueMaintenanceStatus';
      case _i9vx28ve.QueueOperatorException():
        return 'QueueOperatorException';
      case _ie72o327.QueueOutputStatus():
        return 'QueueOutputStatus';
      case _i738ir7t.QueueReplayItem():
        return 'QueueReplayItem';
      case _ikvpqw3q.QueueReplayResult():
        return 'QueueReplayResult';
      case _iylzdl71.QueueStatus():
        return 'QueueStatus';
      case _i2oitrdy.RuleSimulationResult():
        return 'RuleSimulationResult';
      case _ingcfw9t.RuleTrace():
        return 'RuleTrace';
      case _iujb78g5.SessionEnded():
        return 'SessionEnded';
      case _iyev9wi0.SessionSummary():
        return 'SessionSummary';
      case _ive8nofi.SignOutOutcome():
        return 'SignOutOutcome';
      case _ikuwoq13.SignedInPerson():
        return 'SignedInPerson';
      case _i3ntsck3.SimulatedLabel():
        return 'SimulatedLabel';
      case _ieclo1rh.SimulatedLink():
        return 'SimulatedLink';
      case _izi5l5xj.SimulationError():
        return 'SimulationError';
      case _iy99nx4o.StoredEnrichmentError():
        return 'StoredEnrichmentError';
    }
    return null;
  }

  @override
  dynamic deserializeByClassName(Map<String, dynamic> data) {
    var dataClassName = data['className'];
    if (dataClassName is! String) {
      return super.deserializeByClassName(data);
    }
    if (dataClassName == 'AccessInputException') {
      return deserialize<_iyz49jbz.AccessInputException>(data['data']);
    }
    if (dataClassName == 'AccessRefused') {
      return deserialize<_izvfz4io.AccessRefused>(data['data']);
    }
    if (dataClassName == 'AccessRefusedReason') {
      return deserialize<_il2zoo25.AccessRefusedReason>(data['data']);
    }
    if (dataClassName == 'AccessUnavailable') {
      return deserialize<_i0d8csie.AccessUnavailable>(data['data']);
    }
    if (dataClassName == 'AccessUnavailableReason') {
      return deserialize<_icpfssac.AccessUnavailableReason>(data['data']);
    }
    if (dataClassName == 'ActionTrace') {
      return deserialize<_ikn0wxo5.ActionTrace>(data['data']);
    }
    if (dataClassName == 'AlertSnapshot') {
      return deserialize<_iz3t21fy.AlertSnapshot>(data['data']);
    }
    if (dataClassName == 'AlertView') {
      return deserialize<_i897ft9c.AlertView>(data['data']);
    }
    if (dataClassName == 'ConditionTrace') {
      return deserialize<_i0ehnxud.ConditionTrace>(data['data']);
    }
    if (dataClassName == 'ConsoleAccessDeniedException') {
      return deserialize<_i25sduw2.ConsoleAccessDeniedException>(data['data']);
    }
    if (dataClassName == 'ConsoleActor') {
      return deserialize<_idc37fao.ConsoleActor>(data['data']);
    }
    if (dataClassName == 'ConsoleIncidentChange') {
      return deserialize<_ig74vgso.ConsoleIncidentChange>(data['data']);
    }
    if (dataClassName == 'ConsoleIncidentFeed') {
      return deserialize<_i6cg2w3j.ConsoleIncidentFeed>(data['data']);
    }
    if (dataClassName == 'ConsoleIncidentMember') {
      return deserialize<_irvacncc.ConsoleIncidentMember>(data['data']);
    }
    if (dataClassName == 'ConsoleIncidentMemberRefresh') {
      return deserialize<_igb3pssa.ConsoleIncidentMemberRefresh>(data['data']);
    }
    if (dataClassName == 'ConsoleIncidentMembers') {
      return deserialize<_isejapzu.ConsoleIncidentMembers>(data['data']);
    }
    if (dataClassName == 'ConsoleIncidentPart') {
      return deserialize<_il98gud7.ConsoleIncidentPart>(data['data']);
    }
    if (dataClassName == 'ConsoleIncidentRelation') {
      return deserialize<_im3jblgo.ConsoleIncidentRelation>(data['data']);
    }
    if (dataClassName == 'ConsoleIncidentSnapshot') {
      return deserialize<_i5x8vg67.ConsoleIncidentSnapshot>(data['data']);
    }
    if (dataClassName == 'ConsoleIncidentView') {
      return deserialize<_iot3u54s.ConsoleIncidentView>(data['data']);
    }
    if (dataClassName == 'CorrelationGroupPartPreview') {
      return deserialize<_i56gwpgu.CorrelationGroupPartPreview>(data['data']);
    }
    if (dataClassName == 'CorrelationPreview') {
      return deserialize<_i0wpsa5t.CorrelationPreview>(data['data']);
    }
    if (dataClassName == 'CorrelationRulePreview') {
      return deserialize<_iexlqsx2.CorrelationRulePreview>(data['data']);
    }
    if (dataClassName == 'FeedEntry') {
      return deserialize<_iywqxrq6.FeedEntry>(data['data']);
    }
    if (dataClassName == 'FeedPage') {
      return deserialize<_ijrqdfur.FeedPage>(data['data']);
    }
    if (dataClassName == 'FeedWakeUp') {
      return deserialize<_ivrec9rl.FeedWakeUp>(data['data']);
    }
    if (dataClassName == 'Icinga2ConsumerStatus') {
      return deserialize<_i0zg1hdn.Icinga2ConsumerStatus>(data['data']);
    }
    if (dataClassName == 'Icinga2ConsumerSync') {
      return deserialize<_id40rhfu.Icinga2ConsumerSync>(data['data']);
    }
    if (dataClassName == 'IncidentActionResult') {
      return deserialize<_isa5z7yf.IncidentActionResult>(data['data']);
    }
    if (dataClassName == 'IncidentConsoleException') {
      return deserialize<_invsc010.IncidentConsoleException>(data['data']);
    }
    if (dataClassName == 'IncidentOperatorException') {
      return deserialize<_ia8fi2mr.IncidentOperatorException>(data['data']);
    }
    if (dataClassName == 'IncidentOperatorNote') {
      return deserialize<_ihyy0mf2.IncidentOperatorNote>(data['data']);
    }
    if (dataClassName == 'IncidentOperatorNotesPage') {
      return deserialize<_inb7koqu.IncidentOperatorNotesPage>(data['data']);
    }
    if (dataClassName == 'InvalidCursorException') {
      return deserialize<_iil3cq3h.InvalidCursorException>(data['data']);
    }
    if (dataClassName == 'MappingPreviewDiagnostic') {
      return deserialize<_ibaui0zg.MappingPreviewDiagnostic>(data['data']);
    }
    if (dataClassName == 'MappingPreviewEvent') {
      return deserialize<_i20s3xik.MappingPreviewEvent>(data['data']);
    }
    if (dataClassName == 'MappingPreviewResult') {
      return deserialize<_ines6tzx.MappingPreviewResult>(data['data']);
    }
    if (dataClassName == 'MappingPreviewValidationError') {
      return deserialize<_i2ozkwub.MappingPreviewValidationError>(data['data']);
    }
    if (dataClassName == 'MatcherFailureView') {
      return deserialize<_ik186lp1.MatcherFailureView>(data['data']);
    }
    if (dataClassName == 'PersonPage') {
      return deserialize<_id48nwxw.PersonPage>(data['data']);
    }
    if (dataClassName == 'PersonSummary') {
      return deserialize<_icw7xtub.PersonSummary>(data['data']);
    }
    if (dataClassName == 'QueueFailure') {
      return deserialize<_i1399vez.QueueFailure>(data['data']);
    }
    if (dataClassName == 'QueueFailureFilter') {
      return deserialize<_i3paal6y.QueueFailureFilter>(data['data']);
    }
    if (dataClassName == 'QueueFailureKind') {
      return deserialize<_ijk6hojr.QueueFailureKind>(data['data']);
    }
    if (dataClassName == 'QueueFailurePage') {
      return deserialize<_io00fnfh.QueueFailurePage>(data['data']);
    }
    if (dataClassName == 'QueueMaintenanceStatus') {
      return deserialize<_ip4smbu4.QueueMaintenanceStatus>(data['data']);
    }
    if (dataClassName == 'QueueOperatorException') {
      return deserialize<_i9vx28ve.QueueOperatorException>(data['data']);
    }
    if (dataClassName == 'QueueOutputStatus') {
      return deserialize<_ie72o327.QueueOutputStatus>(data['data']);
    }
    if (dataClassName == 'QueueReplayItem') {
      return deserialize<_i738ir7t.QueueReplayItem>(data['data']);
    }
    if (dataClassName == 'QueueReplayResult') {
      return deserialize<_ikvpqw3q.QueueReplayResult>(data['data']);
    }
    if (dataClassName == 'QueueStatus') {
      return deserialize<_iylzdl71.QueueStatus>(data['data']);
    }
    if (dataClassName == 'RuleSimulationResult') {
      return deserialize<_i2oitrdy.RuleSimulationResult>(data['data']);
    }
    if (dataClassName == 'RuleTrace') {
      return deserialize<_ingcfw9t.RuleTrace>(data['data']);
    }
    if (dataClassName == 'SessionEnded') {
      return deserialize<_iujb78g5.SessionEnded>(data['data']);
    }
    if (dataClassName == 'SessionSummary') {
      return deserialize<_iyev9wi0.SessionSummary>(data['data']);
    }
    if (dataClassName == 'SignOutOutcome') {
      return deserialize<_ive8nofi.SignOutOutcome>(data['data']);
    }
    if (dataClassName == 'SignedInPerson') {
      return deserialize<_ikuwoq13.SignedInPerson>(data['data']);
    }
    if (dataClassName == 'SimulatedLabel') {
      return deserialize<_i3ntsck3.SimulatedLabel>(data['data']);
    }
    if (dataClassName == 'SimulatedLink') {
      return deserialize<_ieclo1rh.SimulatedLink>(data['data']);
    }
    if (dataClassName == 'SimulationError') {
      return deserialize<_izi5l5xj.SimulationError>(data['data']);
    }
    if (dataClassName == 'StoredEnrichmentError') {
      return deserialize<_iy99nx4o.StoredEnrichmentError>(data['data']);
    }
    return super.deserializeByClassName(data);
  }

  @override
  String getModuleName() => 'correlia';

  /// Maps any `Record`s known to this [Protocol] to their JSON representation
  ///
  /// Throws in case the record type is not known.
  ///
  /// This method will return `null` (only) for `null` inputs.
  Map<String, dynamic>? mapRecordToJson(Record? record) {
    if (record == null) {
      return null;
    }
    throw Exception('Unsupported record type ${record.runtimeType}');
  }
}
