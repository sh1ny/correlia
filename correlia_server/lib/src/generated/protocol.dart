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
import 'package:correlia_server/src/generated/session_summary.dart'
    as _icf6lhjc;
import 'package:serverpod/protocol.dart' as _isp;
import 'package:serverpod/serverpod.dart' as _is;
import 'access_budget.dart' as _in0c00mk;
import 'access_event.dart' as _icz1f65n;
import 'access_input_exception.dart' as _iyz49jbz;
import 'access_key_check.dart' as _i9hmqrku;
import 'access_refused.dart' as _izvfz4io;
import 'access_refused_reason.dart' as _il2zoo25;
import 'access_unavailable.dart' as _i0d8csie;
import 'access_unavailable_reason.dart' as _icpfssac;
import 'action_trace.dart' as _ikn0wxo5;
import 'alert.dart' as _iqmz6gj4;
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
import 'delivery_attempt.dart' as _ihd6gt0n;
import 'feed_entry.dart' as _iywqxrq6;
import 'feed_page.dart' as _ijrqdfur;
import 'feed_wake_up.dart' as _ivrec9rl;
import 'first_admin.dart' as _iwt9lq6v;
import 'icinga2_admitted_batch.dart' as _iyvfq7h8;
import 'icinga2_consumer_status.dart' as _i0zg1hdn;
import 'icinga2_consumer_sync.dart' as _id40rhfu;
import 'icinga2_stream_lease.dart' as _iwydjvnk;
import 'icinga2_stream_resync.dart' as _i6orwhmp;
import 'icinga2_stream_status.dart' as _iph5wq9a;
import 'incident_action_result.dart' as _isa5z7yf;
import 'incident_console_exception.dart' as _invsc010;
import 'incident_operator_exception.dart' as _ia8fi2mr;
import 'incident_operator_note.dart' as _ihyy0mf2;
import 'incident_operator_notes_page.dart' as _inb7koqu;
import 'ingest_active_config.dart' as _ibsgqcqa;
import 'ingest_config_snapshot.dart' as _iwupdujg;
import 'ingest_secret_commitment.dart' as _iupiayjd;
import 'ingest_source.dart' as _inhmna33;
import 'ingest_source_credential.dart' as _ib6287mr;
import 'invalid_cursor_exception.dart' as _iil3cq3h;
import 'mapping_preview_diagnostic.dart' as _ibaui0zg;
import 'mapping_preview_event.dart' as _i20s3xik;
import 'mapping_preview_result.dart' as _ines6tzx;
import 'mapping_preview_validation_error.dart' as _i2ozkwub;
import 'matcher_failure_view.dart' as _ik186lp1;
import 'observation_key.dart' as _ii70ink4;
import 'person.dart' as _iensfz4m;
import 'person_page.dart' as _id48nwxw;
import 'person_session.dart' as _iz9nwj2j;
import 'person_summary.dart' as _icw7xtub;
import 'pipeline_failure.dart' as _ir1rifdz;
import 'plugin_definition_health.dart' as _iqfe2rop;
import 'plugin_instance_status.dart' as _i5barlkw;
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
import 'secret_record.dart' as _ibz1p89x;
import 'session_ended.dart' as _iujb78g5;
import 'session_summary.dart' as _iyev9wi0;
import 'sign_in_code.dart' as _iy6eg0ya;
import 'sign_out_outcome.dart' as _ive8nofi;
import 'signed_in_person.dart' as _ikuwoq13;
import 'simulated_label.dart' as _i3ntsck3;
import 'simulated_link.dart' as _ieclo1rh;
import 'simulation_error.dart' as _izi5l5xj;
import 'stored_enrichment_error.dart' as _iy99nx4o;
import 'transport_key.dart' as _ix76ovok;
export 'access_budget.dart';
export 'access_event.dart';
export 'access_input_exception.dart';
export 'access_key_check.dart';
export 'access_refused.dart';
export 'access_refused_reason.dart';
export 'access_unavailable.dart';
export 'access_unavailable_reason.dart';
export 'action_trace.dart';
export 'alert.dart';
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
export 'delivery_attempt.dart';
export 'feed_entry.dart';
export 'feed_page.dart';
export 'feed_wake_up.dart';
export 'first_admin.dart';
export 'icinga2_admitted_batch.dart';
export 'icinga2_consumer_status.dart';
export 'icinga2_consumer_sync.dart';
export 'icinga2_stream_lease.dart';
export 'icinga2_stream_resync.dart';
export 'icinga2_stream_status.dart';
export 'incident_action_result.dart';
export 'incident_console_exception.dart';
export 'incident_operator_exception.dart';
export 'incident_operator_note.dart';
export 'incident_operator_notes_page.dart';
export 'ingest_active_config.dart';
export 'ingest_config_snapshot.dart';
export 'ingest_secret_commitment.dart';
export 'ingest_source.dart';
export 'ingest_source_credential.dart';
export 'invalid_cursor_exception.dart';
export 'mapping_preview_diagnostic.dart';
export 'mapping_preview_event.dart';
export 'mapping_preview_result.dart';
export 'mapping_preview_validation_error.dart';
export 'matcher_failure_view.dart';
export 'observation_key.dart';
export 'person.dart';
export 'person_page.dart';
export 'person_session.dart';
export 'person_summary.dart';
export 'pipeline_failure.dart';
export 'plugin_definition_health.dart';
export 'plugin_instance_status.dart';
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
export 'secret_record.dart';
export 'session_ended.dart';
export 'session_summary.dart';
export 'sign_in_code.dart';
export 'sign_out_outcome.dart';
export 'signed_in_person.dart';
export 'simulated_label.dart';
export 'simulated_link.dart';
export 'simulation_error.dart';
export 'stored_enrichment_error.dart';
export 'transport_key.dart';

class Protocol extends _is.DatabaseSerializationManager
    implements _is.DatabaseProtocolDeserializationProvider {
  Protocol._();

  factory Protocol() => _instance;

  static final Protocol _instance = Protocol._();

  @override
  _is.ProtocolDeserialization get deserializationMetadata =>
      _is.ProtocolDeserialization.cached(
        this,
        types: const [
          _is.getType<_in0c00mk.AccessBudget>,
          _is.getType<_icz1f65n.AccessEvent>,
          _is.getType<_iyz49jbz.AccessInputException>,
          _is.getType<_i9hmqrku.AccessKeyCheck>,
          _is.getType<_izvfz4io.AccessRefused>,
          _is.getType<_il2zoo25.AccessRefusedReason>,
          _is.getType<_i0d8csie.AccessUnavailable>,
          _is.getType<_icpfssac.AccessUnavailableReason>,
          _is.getType<_ikn0wxo5.ActionTrace>,
          _is.getType<_iqmz6gj4.AlertRow>,
          _is.getType<_iz3t21fy.AlertSnapshot>,
          _is.getType<_i897ft9c.AlertView>,
          _is.getType<_i0ehnxud.ConditionTrace>,
          _is.getType<_i25sduw2.ConsoleAccessDeniedException>,
          _is.getType<_idc37fao.ConsoleActor>,
          _is.getType<_ig74vgso.ConsoleIncidentChange>,
          _is.getType<_i6cg2w3j.ConsoleIncidentFeed>,
          _is.getType<_irvacncc.ConsoleIncidentMember>,
          _is.getType<_igb3pssa.ConsoleIncidentMemberRefresh>,
          _is.getType<_isejapzu.ConsoleIncidentMembers>,
          _is.getType<_il98gud7.ConsoleIncidentPart>,
          _is.getType<_im3jblgo.ConsoleIncidentRelation>,
          _is.getType<_i5x8vg67.ConsoleIncidentSnapshot>,
          _is.getType<_iot3u54s.ConsoleIncidentView>,
          _is.getType<_i56gwpgu.CorrelationGroupPartPreview>,
          _is.getType<_i0wpsa5t.CorrelationPreview>,
          _is.getType<_iexlqsx2.CorrelationRulePreview>,
          _is.getType<_ihd6gt0n.DeliveryAttempt>,
          _is.getType<_iywqxrq6.FeedEntry>,
          _is.getType<_ijrqdfur.FeedPage>,
          _is.getType<_ivrec9rl.FeedWakeUp>,
          _is.getType<_iwt9lq6v.FirstAdmin>,
          _is.getType<_iyvfq7h8.Icinga2AdmittedBatch>,
          _is.getType<_i0zg1hdn.Icinga2ConsumerStatus>,
          _is.getType<_id40rhfu.Icinga2ConsumerSync>,
          _is.getType<_iwydjvnk.Icinga2StreamLeaseRow>,
          _is.getType<_i6orwhmp.Icinga2StreamResyncRow>,
          _is.getType<_iph5wq9a.Icinga2StreamStatusRow>,
          _is.getType<_isa5z7yf.IncidentActionResult>,
          _is.getType<_invsc010.IncidentConsoleException>,
          _is.getType<_ia8fi2mr.IncidentOperatorException>,
          _is.getType<_ihyy0mf2.IncidentOperatorNote>,
          _is.getType<_inb7koqu.IncidentOperatorNotesPage>,
          _is.getType<_ibsgqcqa.IngestActiveConfig>,
          _is.getType<_iwupdujg.IngestConfigSnapshot>,
          _is.getType<_iupiayjd.IngestSecretCommitment>,
          _is.getType<_inhmna33.IngestSourceRow>,
          _is.getType<_ib6287mr.IngestSourceCredential>,
          _is.getType<_iil3cq3h.InvalidCursorException>,
          _is.getType<_ibaui0zg.MappingPreviewDiagnostic>,
          _is.getType<_i20s3xik.MappingPreviewEvent>,
          _is.getType<_ines6tzx.MappingPreviewResult>,
          _is.getType<_i2ozkwub.MappingPreviewValidationError>,
          _is.getType<_ik186lp1.MatcherFailureView>,
          _is.getType<_ii70ink4.ObservationKeyRow>,
          _is.getType<_iensfz4m.Person>,
          _is.getType<_id48nwxw.PersonPage>,
          _is.getType<_iz9nwj2j.PersonSession>,
          _is.getType<_icw7xtub.PersonSummary>,
          _is.getType<_ir1rifdz.PipelineFailure>,
          _is.getType<_iqfe2rop.PluginDefinitionHealth>,
          _is.getType<_i5barlkw.PluginInstanceStatus>,
          _is.getType<_i1399vez.QueueFailure>,
          _is.getType<_i3paal6y.QueueFailureFilter>,
          _is.getType<_ijk6hojr.QueueFailureKind>,
          _is.getType<_io00fnfh.QueueFailurePage>,
          _is.getType<_ip4smbu4.QueueMaintenanceStatus>,
          _is.getType<_i9vx28ve.QueueOperatorException>,
          _is.getType<_ie72o327.QueueOutputStatus>,
          _is.getType<_i738ir7t.QueueReplayItem>,
          _is.getType<_ikvpqw3q.QueueReplayResult>,
          _is.getType<_iylzdl71.QueueStatus>,
          _is.getType<_i2oitrdy.RuleSimulationResult>,
          _is.getType<_ingcfw9t.RuleTrace>,
          _is.getType<_ibz1p89x.SecretRecord>,
          _is.getType<_iujb78g5.SessionEnded>,
          _is.getType<_iyev9wi0.SessionSummary>,
          _is.getType<_iy6eg0ya.SignInCode>,
          _is.getType<_ive8nofi.SignOutOutcome>,
          _is.getType<_ikuwoq13.SignedInPerson>,
          _is.getType<_i3ntsck3.SimulatedLabel>,
          _is.getType<_ieclo1rh.SimulatedLink>,
          _is.getType<_izi5l5xj.SimulationError>,
          _is.getType<_iy99nx4o.StoredEnrichmentError>,
          _is.getType<_ix76ovok.TransportKey>,
          _is.getType<_in0c00mk.AccessBudget?>,
          _is.getType<_icz1f65n.AccessEvent?>,
          _is.getType<_iyz49jbz.AccessInputException?>,
          _is.getType<_i9hmqrku.AccessKeyCheck?>,
          _is.getType<_izvfz4io.AccessRefused?>,
          _is.getType<_il2zoo25.AccessRefusedReason?>,
          _is.getType<_i0d8csie.AccessUnavailable?>,
          _is.getType<_icpfssac.AccessUnavailableReason?>,
          _is.getType<_ikn0wxo5.ActionTrace?>,
          _is.getType<_iqmz6gj4.AlertRow?>,
          _is.getType<_iz3t21fy.AlertSnapshot?>,
          _is.getType<_i897ft9c.AlertView?>,
          _is.getType<_i0ehnxud.ConditionTrace?>,
          _is.getType<_i25sduw2.ConsoleAccessDeniedException?>,
          _is.getType<_idc37fao.ConsoleActor?>,
          _is.getType<_ig74vgso.ConsoleIncidentChange?>,
          _is.getType<_i6cg2w3j.ConsoleIncidentFeed?>,
          _is.getType<_irvacncc.ConsoleIncidentMember?>,
          _is.getType<_igb3pssa.ConsoleIncidentMemberRefresh?>,
          _is.getType<_isejapzu.ConsoleIncidentMembers?>,
          _is.getType<_il98gud7.ConsoleIncidentPart?>,
          _is.getType<_im3jblgo.ConsoleIncidentRelation?>,
          _is.getType<_i5x8vg67.ConsoleIncidentSnapshot?>,
          _is.getType<_iot3u54s.ConsoleIncidentView?>,
          _is.getType<_i56gwpgu.CorrelationGroupPartPreview?>,
          _is.getType<_i0wpsa5t.CorrelationPreview?>,
          _is.getType<_iexlqsx2.CorrelationRulePreview?>,
          _is.getType<_ihd6gt0n.DeliveryAttempt?>,
          _is.getType<_iywqxrq6.FeedEntry?>,
          _is.getType<_ijrqdfur.FeedPage?>,
          _is.getType<_ivrec9rl.FeedWakeUp?>,
          _is.getType<_iwt9lq6v.FirstAdmin?>,
          _is.getType<_iyvfq7h8.Icinga2AdmittedBatch?>,
          _is.getType<_i0zg1hdn.Icinga2ConsumerStatus?>,
          _is.getType<_id40rhfu.Icinga2ConsumerSync?>,
          _is.getType<_iwydjvnk.Icinga2StreamLeaseRow?>,
          _is.getType<_i6orwhmp.Icinga2StreamResyncRow?>,
          _is.getType<_iph5wq9a.Icinga2StreamStatusRow?>,
          _is.getType<_isa5z7yf.IncidentActionResult?>,
          _is.getType<_invsc010.IncidentConsoleException?>,
          _is.getType<_ia8fi2mr.IncidentOperatorException?>,
          _is.getType<_ihyy0mf2.IncidentOperatorNote?>,
          _is.getType<_inb7koqu.IncidentOperatorNotesPage?>,
          _is.getType<_ibsgqcqa.IngestActiveConfig?>,
          _is.getType<_iwupdujg.IngestConfigSnapshot?>,
          _is.getType<_iupiayjd.IngestSecretCommitment?>,
          _is.getType<_inhmna33.IngestSourceRow?>,
          _is.getType<_ib6287mr.IngestSourceCredential?>,
          _is.getType<_iil3cq3h.InvalidCursorException?>,
          _is.getType<_ibaui0zg.MappingPreviewDiagnostic?>,
          _is.getType<_i20s3xik.MappingPreviewEvent?>,
          _is.getType<_ines6tzx.MappingPreviewResult?>,
          _is.getType<_i2ozkwub.MappingPreviewValidationError?>,
          _is.getType<_ik186lp1.MatcherFailureView?>,
          _is.getType<_ii70ink4.ObservationKeyRow?>,
          _is.getType<_iensfz4m.Person?>,
          _is.getType<_id48nwxw.PersonPage?>,
          _is.getType<_iz9nwj2j.PersonSession?>,
          _is.getType<_icw7xtub.PersonSummary?>,
          _is.getType<_ir1rifdz.PipelineFailure?>,
          _is.getType<_iqfe2rop.PluginDefinitionHealth?>,
          _is.getType<_i5barlkw.PluginInstanceStatus?>,
          _is.getType<_i1399vez.QueueFailure?>,
          _is.getType<_i3paal6y.QueueFailureFilter?>,
          _is.getType<_ijk6hojr.QueueFailureKind?>,
          _is.getType<_io00fnfh.QueueFailurePage?>,
          _is.getType<_ip4smbu4.QueueMaintenanceStatus?>,
          _is.getType<_i9vx28ve.QueueOperatorException?>,
          _is.getType<_ie72o327.QueueOutputStatus?>,
          _is.getType<_i738ir7t.QueueReplayItem?>,
          _is.getType<_ikvpqw3q.QueueReplayResult?>,
          _is.getType<_iylzdl71.QueueStatus?>,
          _is.getType<_i2oitrdy.RuleSimulationResult?>,
          _is.getType<_ingcfw9t.RuleTrace?>,
          _is.getType<_ibz1p89x.SecretRecord?>,
          _is.getType<_iujb78g5.SessionEnded?>,
          _is.getType<_iyev9wi0.SessionSummary?>,
          _is.getType<_iy6eg0ya.SignInCode?>,
          _is.getType<_ive8nofi.SignOutOutcome?>,
          _is.getType<_ikuwoq13.SignedInPerson?>,
          _is.getType<_i3ntsck3.SimulatedLabel?>,
          _is.getType<_ieclo1rh.SimulatedLink?>,
          _is.getType<_izi5l5xj.SimulationError?>,
          _is.getType<_iy99nx4o.StoredEnrichmentError?>,
          _is.getType<_ix76ovok.TransportKey?>,
          _is.getType<List<_i897ft9c.AlertView>>,
          _is.getType<List<_ig74vgso.ConsoleIncidentChange>>,
          _is.getType<List<_iot3u54s.ConsoleIncidentView>>,
          _is.getType<List<String>>,
          _is.getType<List<_irvacncc.ConsoleIncidentMember>>,
          _is.getType<List<_im3jblgo.ConsoleIncidentRelation>>,
          _is.getType<List<_im3jblgo.ConsoleIncidentRelation>?>,
          _is.getType<List<_il98gud7.ConsoleIncidentPart>>,
          _is.getType<List<_iexlqsx2.CorrelationRulePreview>>,
          _is.getType<List<_i0ehnxud.ConditionTrace>>,
          _is.getType<List<_i56gwpgu.CorrelationGroupPartPreview>>,
          _is.getType<List<_iywqxrq6.FeedEntry>>,
          _is.getType<Map<String, int>>,
          _is.getType<List<_ihyy0mf2.IncidentOperatorNote>>,
          _is.getType<List<_i20s3xik.MappingPreviewEvent>>,
          _is.getType<List<_ibaui0zg.MappingPreviewDiagnostic>>,
          _is.getType<List<_icw7xtub.PersonSummary>>,
          _is.getType<List<_i1399vez.QueueFailure>>,
          _is.getType<List<_i738ir7t.QueueReplayItem>>,
          _is.getType<List<_ie72o327.QueueOutputStatus>>,
          _is.getType<List<_ip4smbu4.QueueMaintenanceStatus>>,
          _is.getType<List<_ingcfw9t.RuleTrace>>,
          _is.getType<List<_i3ntsck3.SimulatedLabel>>,
          _is.getType<List<_ieclo1rh.SimulatedLink>>,
          _is.getType<List<_i3ntsck3.SimulatedLabel>?>,
          _is.getType<List<_iy99nx4o.StoredEnrichmentError>>,
          _is.getType<List<_iy99nx4o.StoredEnrichmentError>?>,
          _is.getType<List<_ikn0wxo5.ActionTrace>>,
          _is.getType<List<String>>,
          _is.getType<List<String>?>,
          _is.getType<List<_icf6lhjc.SessionSummary>>,
        ],
        modules: const [_isp.Protocol.new],
        classNames: const [
          'AccessBudget',
          'AccessEvent',
          'AccessInputException',
          'AccessKeyCheck',
          'AccessRefused',
          'AccessRefusedReason',
          'AccessUnavailable',
          'AccessUnavailableReason',
          'ActionTrace',
          'AlertRow',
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
          'DeliveryAttempt',
          'FeedEntry',
          'FeedPage',
          'FeedWakeUp',
          'FirstAdmin',
          'Icinga2AdmittedBatch',
          'Icinga2ConsumerStatus',
          'Icinga2ConsumerSync',
          'Icinga2StreamLeaseRow',
          'Icinga2StreamResyncRow',
          'Icinga2StreamStatusRow',
          'IncidentActionResult',
          'IncidentConsoleException',
          'IncidentOperatorException',
          'IncidentOperatorNote',
          'IncidentOperatorNotesPage',
          'IngestActiveConfig',
          'IngestConfigSnapshot',
          'IngestSecretCommitment',
          'IngestSourceRow',
          'IngestSourceCredential',
          'InvalidCursorException',
          'MappingPreviewDiagnostic',
          'MappingPreviewEvent',
          'MappingPreviewResult',
          'MappingPreviewValidationError',
          'MatcherFailureView',
          'ObservationKeyRow',
          'Person',
          'PersonPage',
          'PersonSession',
          'PersonSummary',
          'PipelineFailure',
          'PluginDefinitionHealth',
          'PluginInstanceStatus',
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
          'SecretRecord',
          'SessionEnded',
          'SessionSummary',
          'SignInCode',
          'SignOutOutcome',
          'SignedInPerson',
          'SimulatedLabel',
          'SimulatedLink',
          'SimulationError',
          'StoredEnrichmentError',
          'TransportKey',
        ],
      );

  static List<_isp.TableDefinition> get targetTableDefinitions => [
    _isp.TableDefinition(
      name: 'access_budget',
      dartName: 'AccessBudget',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'name',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'windowStart',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'used',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'access_budget_name_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'name',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'access_event',
      dartName: 'AccessEvent',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'occurredAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'kind',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'actorRef',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'subjectPersonId',
          columnType: _isp.ColumnType.bigint,
          isNullable: true,
          dartType: 'int?',
        ),
        _isp.ColumnDefinition(
          name: 'subjectSessionId',
          columnType: _isp.ColumnType.bigint,
          isNullable: true,
          dartType: 'int?',
        ),
        _isp.ColumnDefinition(
          name: 'eventCount',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'detail',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'access_event_subject_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'subjectPersonId',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'occurredAt',
            ),
          ],
          type: 'btree',
          isUnique: false,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'access_key_check',
      dartName: 'AccessKeyCheck',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'slot',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'checkHmac',
          columnType: _isp.ColumnType.bytea,
          isNullable: false,
          dartType: 'dart:typed_data:ByteData',
        ),
        _isp.ColumnDefinition(
          name: 'rotation',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'consoleOrigin',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'installationId',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'access_key_check_slot_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'slot',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'alerts',
      dartName: 'AlertRow',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'tenant',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'fingerprint',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'status',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'severity',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'summary',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'sourceInstance',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'firingSince',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'generatorUrl',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'fenceEffectiveSeconds',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'fenceEffectiveNanos',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'fenceObservedSeconds',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'fenceObservedNanos',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'fenceEventId',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'lastObservedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'version',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'createdAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'updatedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'alerts_tenant_fingerprint_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'tenant',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'fingerprint',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'delivery_attempts',
      dartName: 'DeliveryAttempt',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'outboxCreatedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'deliveryId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'attemptNumber',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'claimId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'startedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'finishedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'outcome',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'errorClass',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'delivery_attempt_identity_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'outboxCreatedAt',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'deliveryId',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'attemptNumber',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'first_admin',
      dartName: 'FirstAdmin',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'slot',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'tokenDigest',
          columnType: _isp.ColumnType.bytea,
          isNullable: true,
          dartType: 'dart:typed_data:ByteData?',
        ),
        _isp.ColumnDefinition(
          name: 'generation',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'tokenRotation',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'tokenWriterId',
          columnType: _isp.ColumnType.bytea,
          isNullable: true,
          dartType: 'dart:typed_data:ByteData?',
        ),
        _isp.ColumnDefinition(
          name: 'claimId',
          columnType: _isp.ColumnType.bigint,
          isNullable: true,
          dartType: 'int?',
        ),
        _isp.ColumnDefinition(
          name: 'claimChallenge',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'claimEmail',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'claimHmac',
          columnType: _isp.ColumnType.bytea,
          isNullable: true,
          dartType: 'dart:typed_data:ByteData?',
        ),
        _isp.ColumnDefinition(
          name: 'claimExpiresAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'claimWrongTries',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'claimLastAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'claimHourCount',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'claimHourStart',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'first_admin_slot_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'slot',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'icinga2_admitted_batch',
      dartName: 'Icinga2AdmittedBatch',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'sourceId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'batchId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'admittedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'icinga2_admitted_batch_source_id_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'sourceId',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'batchId',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'icinga2_admitted_batch_expiry_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'admittedAt',
            ),
          ],
          type: 'btree',
          isUnique: false,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'icinga2_stream_lease',
      dartName: 'Icinga2StreamLeaseRow',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'sourceId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'holder',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'generation',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'expiresAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'icinga2_stream_lease__sourceId__unique_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'sourceId',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'icinga2_stream_resync',
      dartName: 'Icinga2StreamResyncRow',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'sourceId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'requestSeq',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
          columnDefault: '0',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'icinga2_stream_resync__sourceId__unique_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'sourceId',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'icinga2_stream_status',
      dartName: 'Icinga2StreamStatusRow',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'sourceId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'state',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'connectionId',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'connectionSeq',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
          columnDefault: '0',
        ),
        _isp.ColumnDefinition(
          name: 'connectedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'lastEventAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'gapCount',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
          columnDefault: '0',
        ),
        _isp.ColumnDefinition(
          name: 'lastGapSeq',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
          columnDefault: '0',
        ),
        _isp.ColumnDefinition(
          name: 'lastGapAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'oversizeLines',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
          columnDefault: '0',
        ),
        _isp.ColumnDefinition(
          name: 'lagMs',
          columnType: _isp.ColumnType.bigint,
          isNullable: true,
          dartType: 'int?',
        ),
        _isp.ColumnDefinition(
          name: 'lastErrorClass',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'servedResyncSeq',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
          columnDefault: '0',
        ),
        _isp.ColumnDefinition(
          name: 'syncTimeoutsInARow',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
          columnDefault: '0',
        ),
        _isp.ColumnDefinition(
          name: 'currentSyncId',
          columnType: _isp.ColumnType.uuid,
          isNullable: true,
          dartType: 'UuidValue?',
        ),
        _isp.ColumnDefinition(
          name: 'lastSyncId',
          columnType: _isp.ColumnType.uuid,
          isNullable: true,
          dartType: 'UuidValue?',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'icinga2_stream_status__sourceId__unique_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'sourceId',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'ingest_active_config',
      dartName: 'IngestActiveConfig',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'singleton',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'snapshotId',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'ingest_active_config__singleton__unique_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'singleton',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'ingest_config_snapshot',
      dartName: 'IngestConfigSnapshot',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'snapshotId',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'revision',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'publicJson',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'ingest_config_snapshot__snapshotId__unique_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'snapshotId',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'ingest_config_snapshot__revision__unique_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'revision',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'ingest_secret_commitment',
      dartName: 'IngestSecretCommitment',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'reference',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'digest',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'ingest_secret_commitment__reference__unique_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'reference',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'ingest_source',
      dartName: 'IngestSourceRow',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'sourceId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'kind',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
          columnDefault: '\'alertmanager\'',
        ),
        _isp.ColumnDefinition(
          name: 'mode',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
          columnDefault: '\'webhook\'',
        ),
        _isp.ColumnDefinition(
          name: 'enabled',
          columnType: _isp.ColumnType.boolean,
          isNullable: false,
          dartType: 'bool',
        ),
        _isp.ColumnDefinition(
          name: 'allowPathToken',
          columnType: _isp.ColumnType.boolean,
          isNullable: false,
          dartType: 'bool',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'ingest_source__sourceId__unique_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'sourceId',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'ingest_source_credential',
      dartName: 'IngestSourceCredential',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'sourceId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'reference',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'type',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'digest',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'notBefore',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'notAfter',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'ingest_source_credential_source_ref',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'sourceId',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'reference',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'observation_keys',
      dartName: 'ObservationKeyRow',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'eventId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'fingerprint',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'sourceTime',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'firstSeenAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'disposition',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'observation_keys__eventId__unique_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'eventId',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'person',
      dartName: 'Person',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'email',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'emailKey',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'emailSort',
          columnType: _isp.ColumnType.bytea,
          isNullable: false,
          dartType: 'dart:typed_data:ByteData',
        ),
        _isp.ColumnDefinition(
          name: 'displayName',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'nameSort',
          columnType: _isp.ColumnType.bytea,
          isNullable: false,
          dartType: 'dart:typed_data:ByteData',
        ),
        _isp.ColumnDefinition(
          name: 'role',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'state',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'invitedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'lastSignInAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'codeChallenge',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'codeLastAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'codeHourCount',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'codeHourStart',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'person_email_key_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'emailKey',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'person_email_sort_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'emailSort',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'id',
            ),
          ],
          type: 'btree',
          isUnique: false,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'person_name_sort_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'nameSort',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'id',
            ),
          ],
          type: 'btree',
          isUnique: false,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'person_state_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'state',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'id',
            ),
          ],
          type: 'btree',
          isUnique: false,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'person_role_state_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'role',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'state',
            ),
          ],
          type: 'btree',
          isUnique: false,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'person_session',
      dartName: 'PersonSession',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'personId',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'tokenDigest',
          columnType: _isp.ColumnType.bytea,
          isNullable: false,
          dartType: 'dart:typed_data:ByteData',
        ),
        _isp.ColumnDefinition(
          name: 'handle',
          columnType: _isp.ColumnType.bytea,
          isNullable: false,
          dartType: 'dart:typed_data:ByteData',
        ),
        _isp.ColumnDefinition(
          name: 'createdAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'lastUsedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'endedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'endReason',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'browser',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
      ],
      foreignKeys: [
        _isp.ForeignKeyDefinition(
          constraintName: 'person_session_fk_0',
          columns: ['personId'],
          referenceTable: 'person',
          referenceTableSchema: 'public',
          referenceColumns: ['id'],
          onUpdate: _isp.ForeignKeyAction.noAction,
          onDelete: _isp.ForeignKeyAction.restrict,
          matchType: null,
        ),
      ],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'person_session_token_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'tokenDigest',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'person_session_handle_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'handle',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'person_session_person_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'personId',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'endedAt',
            ),
          ],
          type: 'btree',
          isUnique: false,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'person_session_idle_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'endedAt',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'lastUsedAt',
            ),
          ],
          type: 'btree',
          isUnique: false,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'person_session_absolute_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'endedAt',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'createdAt',
            ),
          ],
          type: 'btree',
          isUnique: false,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'person_session_ended_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'endedAt',
            ),
          ],
          type: 'btree',
          isUnique: false,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'pipeline_failures',
      dartName: 'PipelineFailure',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'rawObservedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'rawId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'configSnapshotId',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'errorClass',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'fieldPath',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'createdAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
      ],
      foreignKeys: [],
      indexes: [],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'plugin_definition_health',
      dartName: 'PluginDefinitionHealth',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'hostInstanceId',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'outputId',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'definitionDigest',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'failureTimes',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'backoffStep',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'nextStartAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'circuit',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'nextProbeAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: true,
          dartType: 'DateTime?',
        ),
        _isp.ColumnDefinition(
          name: 'lastErrorClass',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'plugin_definition_health_owner_definition_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'hostInstanceId',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'outputId',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'definitionDigest',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'plugin_instance_status',
      dartName: 'PluginInstanceStatus',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'hostInstanceId',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'outputId',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'definitionDigest',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'state',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'pluginName',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'pluginVersion',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'pid',
          columnType: _isp.ColumnType.bigint,
          isNullable: true,
          dartType: 'int?',
        ),
        _isp.ColumnDefinition(
          name: 'restartCount',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'crashesInWindow',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'lastErrorClass',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'lastPluginErrorClass',
          columnType: _isp.ColumnType.text,
          isNullable: true,
          dartType: 'String?',
        ),
        _isp.ColumnDefinition(
          name: 'version',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'heartbeatAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'plugin_instance_status_owner_definition_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'hostInstanceId',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'outputId',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'definitionDigest',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'secret_record',
      dartName: 'SecretRecord',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'reference',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'algorithm',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'nonce',
          columnType: _isp.ColumnType.bytea,
          isNullable: false,
          dartType: 'dart:typed_data:ByteData',
        ),
        _isp.ColumnDefinition(
          name: 'ciphertext',
          columnType: _isp.ColumnType.bytea,
          isNullable: false,
          dartType: 'dart:typed_data:ByteData',
        ),
        _isp.ColumnDefinition(
          name: 'commitment',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'keyCommitment',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'createdAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'secret_record__reference__unique_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'reference',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'sign_in_code',
      dartName: 'SignInCode',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'personId',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'challenge',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
        _isp.ColumnDefinition(
          name: 'codeHmac',
          columnType: _isp.ColumnType.bytea,
          isNullable: false,
          dartType: 'dart:typed_data:ByteData',
        ),
        _isp.ColumnDefinition(
          name: 'expiresAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'wrongTries',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int',
        ),
      ],
      foreignKeys: [
        _isp.ForeignKeyDefinition(
          constraintName: 'sign_in_code_fk_0',
          columns: ['personId'],
          referenceTable: 'person',
          referenceTableSchema: 'public',
          referenceColumns: ['id'],
          onUpdate: _isp.ForeignKeyAction.noAction,
          onDelete: _isp.ForeignKeyAction.restrict,
          matchType: null,
        ),
      ],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'sign_in_code_person_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'personId',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
        _isp.IndexDefinition(
          indexName: 'sign_in_code_expiry_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'expiresAt',
            ),
          ],
          type: 'btree',
          isUnique: false,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    _isp.TableDefinition(
      name: 'transport_keys',
      dartName: 'TransportKey',
      schema: 'public',
      module: 'correlia',
      columns: [
        _isp.ColumnDefinition(
          name: 'id',
          columnType: _isp.ColumnType.bigint,
          isNullable: false,
          dartType: 'int?',
          columnDefault: 'serial',
        ),
        _isp.ColumnDefinition(
          name: 'sourceId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
        _isp.ColumnDefinition(
          name: 'key',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'bodySha256',
          columnType: _isp.ColumnType.text,
          isNullable: false,
          dartType: 'String',
        ),
        _isp.ColumnDefinition(
          name: 'firstSeenAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'expiresAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'rawObservedAt',
          columnType: _isp.ColumnType.timestampWithoutTimeZone,
          isNullable: false,
          dartType: 'DateTime',
        ),
        _isp.ColumnDefinition(
          name: 'rawId',
          columnType: _isp.ColumnType.uuid,
          isNullable: false,
          dartType: 'UuidValue',
        ),
      ],
      foreignKeys: [],
      indexes: [
        _isp.IndexDefinition(
          indexName: 'transport_source_key_idx',
          tableSpace: null,
          elements: [
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'sourceId',
            ),
            _isp.IndexElementDefinition(
              type: _isp.IndexElementDefinitionType.column,
              definition: 'key',
            ),
          ],
          type: 'btree',
          isUnique: true,
          isPrimary: false,
        ),
      ],
      managed: true,
    ),
    ..._isp.Protocol.targetTableDefinitions,
  ];

  static String? getClassNameFromObjectJson(dynamic data) =>
      _is.ProtocolDeserialization.readClassName(data);

  @override
  T deserialize<T>(
    dynamic data, [
    Type? t,
  ]) {
    t ??= T;
    final rawDataClassName = _is.ProtocolDeserialization.readClassName(data);
    final dataClassName = rawDataClassName;
    if (dataClassName != null && dataClassName != getClassNameForType(t)) {
      try {
        return deserializeByClassName({
          'className': dataClassName,
          'data': data,
        });
      } on _is.DeserializationClassNameNotFoundException catch (_) {
        // If the className is not recognized (e.g., older client receiving
        // data with a new subtype), fall back to deserializing without the
        // className, using the expected type T.
      }
    }

    if (t == _in0c00mk.AccessBudget) {
      return _in0c00mk.AccessBudget.fromJson(data) as T;
    }
    if (t == _icz1f65n.AccessEvent) {
      return _icz1f65n.AccessEvent.fromJson(data) as T;
    }
    if (t == _iyz49jbz.AccessInputException) {
      return _iyz49jbz.AccessInputException.fromJson(data) as T;
    }
    if (t == _i9hmqrku.AccessKeyCheck) {
      return _i9hmqrku.AccessKeyCheck.fromJson(data) as T;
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
    if (t == _iqmz6gj4.AlertRow) {
      return _iqmz6gj4.AlertRow.fromJson(data) as T;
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
    if (t == _ihd6gt0n.DeliveryAttempt) {
      return _ihd6gt0n.DeliveryAttempt.fromJson(data) as T;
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
    if (t == _iwt9lq6v.FirstAdmin) {
      return _iwt9lq6v.FirstAdmin.fromJson(data) as T;
    }
    if (t == _iyvfq7h8.Icinga2AdmittedBatch) {
      return _iyvfq7h8.Icinga2AdmittedBatch.fromJson(data) as T;
    }
    if (t == _i0zg1hdn.Icinga2ConsumerStatus) {
      return _i0zg1hdn.Icinga2ConsumerStatus.fromJson(data) as T;
    }
    if (t == _id40rhfu.Icinga2ConsumerSync) {
      return _id40rhfu.Icinga2ConsumerSync.fromJson(data) as T;
    }
    if (t == _iwydjvnk.Icinga2StreamLeaseRow) {
      return _iwydjvnk.Icinga2StreamLeaseRow.fromJson(data) as T;
    }
    if (t == _i6orwhmp.Icinga2StreamResyncRow) {
      return _i6orwhmp.Icinga2StreamResyncRow.fromJson(data) as T;
    }
    if (t == _iph5wq9a.Icinga2StreamStatusRow) {
      return _iph5wq9a.Icinga2StreamStatusRow.fromJson(data) as T;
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
    if (t == _ibsgqcqa.IngestActiveConfig) {
      return _ibsgqcqa.IngestActiveConfig.fromJson(data) as T;
    }
    if (t == _iwupdujg.IngestConfigSnapshot) {
      return _iwupdujg.IngestConfigSnapshot.fromJson(data) as T;
    }
    if (t == _iupiayjd.IngestSecretCommitment) {
      return _iupiayjd.IngestSecretCommitment.fromJson(data) as T;
    }
    if (t == _inhmna33.IngestSourceRow) {
      return _inhmna33.IngestSourceRow.fromJson(data) as T;
    }
    if (t == _ib6287mr.IngestSourceCredential) {
      return _ib6287mr.IngestSourceCredential.fromJson(data) as T;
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
    if (t == _ii70ink4.ObservationKeyRow) {
      return _ii70ink4.ObservationKeyRow.fromJson(data) as T;
    }
    if (t == _iensfz4m.Person) {
      return _iensfz4m.Person.fromJson(data) as T;
    }
    if (t == _id48nwxw.PersonPage) {
      return _id48nwxw.PersonPage.fromJson(data) as T;
    }
    if (t == _iz9nwj2j.PersonSession) {
      return _iz9nwj2j.PersonSession.fromJson(data) as T;
    }
    if (t == _icw7xtub.PersonSummary) {
      return _icw7xtub.PersonSummary.fromJson(data) as T;
    }
    if (t == _ir1rifdz.PipelineFailure) {
      return _ir1rifdz.PipelineFailure.fromJson(data) as T;
    }
    if (t == _iqfe2rop.PluginDefinitionHealth) {
      return _iqfe2rop.PluginDefinitionHealth.fromJson(data) as T;
    }
    if (t == _i5barlkw.PluginInstanceStatus) {
      return _i5barlkw.PluginInstanceStatus.fromJson(data) as T;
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
    if (t == _ibz1p89x.SecretRecord) {
      return _ibz1p89x.SecretRecord.fromJson(data) as T;
    }
    if (t == _iujb78g5.SessionEnded) {
      return _iujb78g5.SessionEnded.fromJson(data) as T;
    }
    if (t == _iyev9wi0.SessionSummary) {
      return _iyev9wi0.SessionSummary.fromJson(data) as T;
    }
    if (t == _iy6eg0ya.SignInCode) {
      return _iy6eg0ya.SignInCode.fromJson(data) as T;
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
    if (t == _ix76ovok.TransportKey) {
      return _ix76ovok.TransportKey.fromJson(data) as T;
    }
    if (t == _is.getType<_in0c00mk.AccessBudget?>()) {
      return (data != null ? _in0c00mk.AccessBudget.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_icz1f65n.AccessEvent?>()) {
      return (data != null ? _icz1f65n.AccessEvent.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_iyz49jbz.AccessInputException?>()) {
      return (data != null
              ? _iyz49jbz.AccessInputException.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i9hmqrku.AccessKeyCheck?>()) {
      return (data != null ? _i9hmqrku.AccessKeyCheck.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_izvfz4io.AccessRefused?>()) {
      return (data != null ? _izvfz4io.AccessRefused.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_il2zoo25.AccessRefusedReason?>()) {
      return (data != null
              ? _il2zoo25.AccessRefusedReason.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i0d8csie.AccessUnavailable?>()) {
      return (data != null ? _i0d8csie.AccessUnavailable.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_icpfssac.AccessUnavailableReason?>()) {
      return (data != null
              ? _icpfssac.AccessUnavailableReason.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_ikn0wxo5.ActionTrace?>()) {
      return (data != null ? _ikn0wxo5.ActionTrace.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_iqmz6gj4.AlertRow?>()) {
      return (data != null ? _iqmz6gj4.AlertRow.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_iz3t21fy.AlertSnapshot?>()) {
      return (data != null ? _iz3t21fy.AlertSnapshot.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_i897ft9c.AlertView?>()) {
      return (data != null ? _i897ft9c.AlertView.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_i0ehnxud.ConditionTrace?>()) {
      return (data != null ? _i0ehnxud.ConditionTrace.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_i25sduw2.ConsoleAccessDeniedException?>()) {
      return (data != null
              ? _i25sduw2.ConsoleAccessDeniedException.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_idc37fao.ConsoleActor?>()) {
      return (data != null ? _idc37fao.ConsoleActor.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_ig74vgso.ConsoleIncidentChange?>()) {
      return (data != null
              ? _ig74vgso.ConsoleIncidentChange.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i6cg2w3j.ConsoleIncidentFeed?>()) {
      return (data != null
              ? _i6cg2w3j.ConsoleIncidentFeed.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_irvacncc.ConsoleIncidentMember?>()) {
      return (data != null
              ? _irvacncc.ConsoleIncidentMember.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_igb3pssa.ConsoleIncidentMemberRefresh?>()) {
      return (data != null
              ? _igb3pssa.ConsoleIncidentMemberRefresh.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_isejapzu.ConsoleIncidentMembers?>()) {
      return (data != null
              ? _isejapzu.ConsoleIncidentMembers.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_il98gud7.ConsoleIncidentPart?>()) {
      return (data != null
              ? _il98gud7.ConsoleIncidentPart.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_im3jblgo.ConsoleIncidentRelation?>()) {
      return (data != null
              ? _im3jblgo.ConsoleIncidentRelation.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i5x8vg67.ConsoleIncidentSnapshot?>()) {
      return (data != null
              ? _i5x8vg67.ConsoleIncidentSnapshot.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_iot3u54s.ConsoleIncidentView?>()) {
      return (data != null
              ? _iot3u54s.ConsoleIncidentView.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i56gwpgu.CorrelationGroupPartPreview?>()) {
      return (data != null
              ? _i56gwpgu.CorrelationGroupPartPreview.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i0wpsa5t.CorrelationPreview?>()) {
      return (data != null ? _i0wpsa5t.CorrelationPreview.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_iexlqsx2.CorrelationRulePreview?>()) {
      return (data != null
              ? _iexlqsx2.CorrelationRulePreview.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_ihd6gt0n.DeliveryAttempt?>()) {
      return (data != null ? _ihd6gt0n.DeliveryAttempt.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_iywqxrq6.FeedEntry?>()) {
      return (data != null ? _iywqxrq6.FeedEntry.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_ijrqdfur.FeedPage?>()) {
      return (data != null ? _ijrqdfur.FeedPage.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_ivrec9rl.FeedWakeUp?>()) {
      return (data != null ? _ivrec9rl.FeedWakeUp.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_iwt9lq6v.FirstAdmin?>()) {
      return (data != null ? _iwt9lq6v.FirstAdmin.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_iyvfq7h8.Icinga2AdmittedBatch?>()) {
      return (data != null
              ? _iyvfq7h8.Icinga2AdmittedBatch.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i0zg1hdn.Icinga2ConsumerStatus?>()) {
      return (data != null
              ? _i0zg1hdn.Icinga2ConsumerStatus.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_id40rhfu.Icinga2ConsumerSync?>()) {
      return (data != null
              ? _id40rhfu.Icinga2ConsumerSync.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_iwydjvnk.Icinga2StreamLeaseRow?>()) {
      return (data != null
              ? _iwydjvnk.Icinga2StreamLeaseRow.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i6orwhmp.Icinga2StreamResyncRow?>()) {
      return (data != null
              ? _i6orwhmp.Icinga2StreamResyncRow.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_iph5wq9a.Icinga2StreamStatusRow?>()) {
      return (data != null
              ? _iph5wq9a.Icinga2StreamStatusRow.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_isa5z7yf.IncidentActionResult?>()) {
      return (data != null
              ? _isa5z7yf.IncidentActionResult.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_invsc010.IncidentConsoleException?>()) {
      return (data != null
              ? _invsc010.IncidentConsoleException.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_ia8fi2mr.IncidentOperatorException?>()) {
      return (data != null
              ? _ia8fi2mr.IncidentOperatorException.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_ihyy0mf2.IncidentOperatorNote?>()) {
      return (data != null
              ? _ihyy0mf2.IncidentOperatorNote.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_inb7koqu.IncidentOperatorNotesPage?>()) {
      return (data != null
              ? _inb7koqu.IncidentOperatorNotesPage.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_ibsgqcqa.IngestActiveConfig?>()) {
      return (data != null ? _ibsgqcqa.IngestActiveConfig.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_iwupdujg.IngestConfigSnapshot?>()) {
      return (data != null
              ? _iwupdujg.IngestConfigSnapshot.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_iupiayjd.IngestSecretCommitment?>()) {
      return (data != null
              ? _iupiayjd.IngestSecretCommitment.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_inhmna33.IngestSourceRow?>()) {
      return (data != null ? _inhmna33.IngestSourceRow.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_ib6287mr.IngestSourceCredential?>()) {
      return (data != null
              ? _ib6287mr.IngestSourceCredential.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_iil3cq3h.InvalidCursorException?>()) {
      return (data != null
              ? _iil3cq3h.InvalidCursorException.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_ibaui0zg.MappingPreviewDiagnostic?>()) {
      return (data != null
              ? _ibaui0zg.MappingPreviewDiagnostic.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i20s3xik.MappingPreviewEvent?>()) {
      return (data != null
              ? _i20s3xik.MappingPreviewEvent.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_ines6tzx.MappingPreviewResult?>()) {
      return (data != null
              ? _ines6tzx.MappingPreviewResult.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i2ozkwub.MappingPreviewValidationError?>()) {
      return (data != null
              ? _i2ozkwub.MappingPreviewValidationError.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_ik186lp1.MatcherFailureView?>()) {
      return (data != null ? _ik186lp1.MatcherFailureView.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_ii70ink4.ObservationKeyRow?>()) {
      return (data != null ? _ii70ink4.ObservationKeyRow.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_iensfz4m.Person?>()) {
      return (data != null ? _iensfz4m.Person.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_id48nwxw.PersonPage?>()) {
      return (data != null ? _id48nwxw.PersonPage.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_iz9nwj2j.PersonSession?>()) {
      return (data != null ? _iz9nwj2j.PersonSession.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_icw7xtub.PersonSummary?>()) {
      return (data != null ? _icw7xtub.PersonSummary.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_ir1rifdz.PipelineFailure?>()) {
      return (data != null ? _ir1rifdz.PipelineFailure.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_iqfe2rop.PluginDefinitionHealth?>()) {
      return (data != null
              ? _iqfe2rop.PluginDefinitionHealth.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i5barlkw.PluginInstanceStatus?>()) {
      return (data != null
              ? _i5barlkw.PluginInstanceStatus.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i1399vez.QueueFailure?>()) {
      return (data != null ? _i1399vez.QueueFailure.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_i3paal6y.QueueFailureFilter?>()) {
      return (data != null ? _i3paal6y.QueueFailureFilter.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_ijk6hojr.QueueFailureKind?>()) {
      return (data != null ? _ijk6hojr.QueueFailureKind.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_io00fnfh.QueueFailurePage?>()) {
      return (data != null ? _io00fnfh.QueueFailurePage.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_ip4smbu4.QueueMaintenanceStatus?>()) {
      return (data != null
              ? _ip4smbu4.QueueMaintenanceStatus.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_i9vx28ve.QueueOperatorException?>()) {
      return (data != null
              ? _i9vx28ve.QueueOperatorException.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_ie72o327.QueueOutputStatus?>()) {
      return (data != null ? _ie72o327.QueueOutputStatus.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_i738ir7t.QueueReplayItem?>()) {
      return (data != null ? _i738ir7t.QueueReplayItem.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_ikvpqw3q.QueueReplayResult?>()) {
      return (data != null ? _ikvpqw3q.QueueReplayResult.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_iylzdl71.QueueStatus?>()) {
      return (data != null ? _iylzdl71.QueueStatus.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_i2oitrdy.RuleSimulationResult?>()) {
      return (data != null
              ? _i2oitrdy.RuleSimulationResult.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_ingcfw9t.RuleTrace?>()) {
      return (data != null ? _ingcfw9t.RuleTrace.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_ibz1p89x.SecretRecord?>()) {
      return (data != null ? _ibz1p89x.SecretRecord.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_iujb78g5.SessionEnded?>()) {
      return (data != null ? _iujb78g5.SessionEnded.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_iyev9wi0.SessionSummary?>()) {
      return (data != null ? _iyev9wi0.SessionSummary.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_iy6eg0ya.SignInCode?>()) {
      return (data != null ? _iy6eg0ya.SignInCode.fromJson(data) : null) as T;
    }
    if (t == _is.getType<_ive8nofi.SignOutOutcome?>()) {
      return (data != null ? _ive8nofi.SignOutOutcome.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_ikuwoq13.SignedInPerson?>()) {
      return (data != null ? _ikuwoq13.SignedInPerson.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_i3ntsck3.SimulatedLabel?>()) {
      return (data != null ? _i3ntsck3.SimulatedLabel.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_ieclo1rh.SimulatedLink?>()) {
      return (data != null ? _ieclo1rh.SimulatedLink.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_izi5l5xj.SimulationError?>()) {
      return (data != null ? _izi5l5xj.SimulationError.fromJson(data) : null)
          as T;
    }
    if (t == _is.getType<_iy99nx4o.StoredEnrichmentError?>()) {
      return (data != null
              ? _iy99nx4o.StoredEnrichmentError.fromJson(data)
              : null)
          as T;
    }
    if (t == _is.getType<_ix76ovok.TransportKey?>()) {
      return (data != null ? _ix76ovok.TransportKey.fromJson(data) : null) as T;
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
    if (t == _is.getType<List<_im3jblgo.ConsoleIncidentRelation>?>()) {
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
    if (t == _is.getType<List<_i3ntsck3.SimulatedLabel>?>()) {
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
    if (t == _is.getType<List<_iy99nx4o.StoredEnrichmentError>?>()) {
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
    if (t == _is.getType<List<String>?>()) {
      return (data != null
              ? (data as List).map((e) => deserialize<String>(e)).toList()
              : null)
          as T;
    }
    if (t == List<_icf6lhjc.SessionSummary>) {
      return (data as List)
              .map((e) => deserialize<_icf6lhjc.SessionSummary>(e))
              .toList()
          as T;
    }
    final modules = deserializationMetadata.modulesForDeserialization(
      t,
      className: rawDataClassName,
    );
    for (final module in modules) {
      try {
        return module.deserialize<T>(data, t);
      } on _is.DeserializationTypeNotFoundException catch (_) {}
    }

    return super.deserialize<T>(data, t);
  }

  static String? getClassNameForType(Type type) {
    return switch (type) {
      _in0c00mk.AccessBudget => 'AccessBudget',
      _icz1f65n.AccessEvent => 'AccessEvent',
      _iyz49jbz.AccessInputException => 'AccessInputException',
      _i9hmqrku.AccessKeyCheck => 'AccessKeyCheck',
      _izvfz4io.AccessRefused => 'AccessRefused',
      _il2zoo25.AccessRefusedReason => 'AccessRefusedReason',
      _i0d8csie.AccessUnavailable => 'AccessUnavailable',
      _icpfssac.AccessUnavailableReason => 'AccessUnavailableReason',
      _ikn0wxo5.ActionTrace => 'ActionTrace',
      _iqmz6gj4.AlertRow => 'AlertRow',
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
      _ihd6gt0n.DeliveryAttempt => 'DeliveryAttempt',
      _iywqxrq6.FeedEntry => 'FeedEntry',
      _ijrqdfur.FeedPage => 'FeedPage',
      _ivrec9rl.FeedWakeUp => 'FeedWakeUp',
      _iwt9lq6v.FirstAdmin => 'FirstAdmin',
      _iyvfq7h8.Icinga2AdmittedBatch => 'Icinga2AdmittedBatch',
      _i0zg1hdn.Icinga2ConsumerStatus => 'Icinga2ConsumerStatus',
      _id40rhfu.Icinga2ConsumerSync => 'Icinga2ConsumerSync',
      _iwydjvnk.Icinga2StreamLeaseRow => 'Icinga2StreamLeaseRow',
      _i6orwhmp.Icinga2StreamResyncRow => 'Icinga2StreamResyncRow',
      _iph5wq9a.Icinga2StreamStatusRow => 'Icinga2StreamStatusRow',
      _isa5z7yf.IncidentActionResult => 'IncidentActionResult',
      _invsc010.IncidentConsoleException => 'IncidentConsoleException',
      _ia8fi2mr.IncidentOperatorException => 'IncidentOperatorException',
      _ihyy0mf2.IncidentOperatorNote => 'IncidentOperatorNote',
      _inb7koqu.IncidentOperatorNotesPage => 'IncidentOperatorNotesPage',
      _ibsgqcqa.IngestActiveConfig => 'IngestActiveConfig',
      _iwupdujg.IngestConfigSnapshot => 'IngestConfigSnapshot',
      _iupiayjd.IngestSecretCommitment => 'IngestSecretCommitment',
      _inhmna33.IngestSourceRow => 'IngestSourceRow',
      _ib6287mr.IngestSourceCredential => 'IngestSourceCredential',
      _iil3cq3h.InvalidCursorException => 'InvalidCursorException',
      _ibaui0zg.MappingPreviewDiagnostic => 'MappingPreviewDiagnostic',
      _i20s3xik.MappingPreviewEvent => 'MappingPreviewEvent',
      _ines6tzx.MappingPreviewResult => 'MappingPreviewResult',
      _i2ozkwub.MappingPreviewValidationError =>
        'MappingPreviewValidationError',
      _ik186lp1.MatcherFailureView => 'MatcherFailureView',
      _ii70ink4.ObservationKeyRow => 'ObservationKeyRow',
      _iensfz4m.Person => 'Person',
      _id48nwxw.PersonPage => 'PersonPage',
      _iz9nwj2j.PersonSession => 'PersonSession',
      _icw7xtub.PersonSummary => 'PersonSummary',
      _ir1rifdz.PipelineFailure => 'PipelineFailure',
      _iqfe2rop.PluginDefinitionHealth => 'PluginDefinitionHealth',
      _i5barlkw.PluginInstanceStatus => 'PluginInstanceStatus',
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
      _ibz1p89x.SecretRecord => 'SecretRecord',
      _iujb78g5.SessionEnded => 'SessionEnded',
      _iyev9wi0.SessionSummary => 'SessionSummary',
      _iy6eg0ya.SignInCode => 'SignInCode',
      _ive8nofi.SignOutOutcome => 'SignOutOutcome',
      _ikuwoq13.SignedInPerson => 'SignedInPerson',
      _i3ntsck3.SimulatedLabel => 'SimulatedLabel',
      _ieclo1rh.SimulatedLink => 'SimulatedLink',
      _izi5l5xj.SimulationError => 'SimulationError',
      _iy99nx4o.StoredEnrichmentError => 'StoredEnrichmentError',
      _ix76ovok.TransportKey => 'TransportKey',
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
      case _in0c00mk.AccessBudget():
        return 'AccessBudget';
      case _icz1f65n.AccessEvent():
        return 'AccessEvent';
      case _iyz49jbz.AccessInputException():
        return 'AccessInputException';
      case _i9hmqrku.AccessKeyCheck():
        return 'AccessKeyCheck';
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
      case _iqmz6gj4.AlertRow():
        return 'AlertRow';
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
      case _ihd6gt0n.DeliveryAttempt():
        return 'DeliveryAttempt';
      case _iywqxrq6.FeedEntry():
        return 'FeedEntry';
      case _ijrqdfur.FeedPage():
        return 'FeedPage';
      case _ivrec9rl.FeedWakeUp():
        return 'FeedWakeUp';
      case _iwt9lq6v.FirstAdmin():
        return 'FirstAdmin';
      case _iyvfq7h8.Icinga2AdmittedBatch():
        return 'Icinga2AdmittedBatch';
      case _i0zg1hdn.Icinga2ConsumerStatus():
        return 'Icinga2ConsumerStatus';
      case _id40rhfu.Icinga2ConsumerSync():
        return 'Icinga2ConsumerSync';
      case _iwydjvnk.Icinga2StreamLeaseRow():
        return 'Icinga2StreamLeaseRow';
      case _i6orwhmp.Icinga2StreamResyncRow():
        return 'Icinga2StreamResyncRow';
      case _iph5wq9a.Icinga2StreamStatusRow():
        return 'Icinga2StreamStatusRow';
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
      case _ibsgqcqa.IngestActiveConfig():
        return 'IngestActiveConfig';
      case _iwupdujg.IngestConfigSnapshot():
        return 'IngestConfigSnapshot';
      case _iupiayjd.IngestSecretCommitment():
        return 'IngestSecretCommitment';
      case _inhmna33.IngestSourceRow():
        return 'IngestSourceRow';
      case _ib6287mr.IngestSourceCredential():
        return 'IngestSourceCredential';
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
      case _ii70ink4.ObservationKeyRow():
        return 'ObservationKeyRow';
      case _iensfz4m.Person():
        return 'Person';
      case _id48nwxw.PersonPage():
        return 'PersonPage';
      case _iz9nwj2j.PersonSession():
        return 'PersonSession';
      case _icw7xtub.PersonSummary():
        return 'PersonSummary';
      case _ir1rifdz.PipelineFailure():
        return 'PipelineFailure';
      case _iqfe2rop.PluginDefinitionHealth():
        return 'PluginDefinitionHealth';
      case _i5barlkw.PluginInstanceStatus():
        return 'PluginInstanceStatus';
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
      case _ibz1p89x.SecretRecord():
        return 'SecretRecord';
      case _iujb78g5.SessionEnded():
        return 'SessionEnded';
      case _iyev9wi0.SessionSummary():
        return 'SessionSummary';
      case _iy6eg0ya.SignInCode():
        return 'SignInCode';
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
      case _ix76ovok.TransportKey():
        return 'TransportKey';
    }
    className = _isp.Protocol().getClassNameForObject(data);
    if (className != null) {
      return className.contains('.') ? className : 'serverpod.$className';
    }
    return null;
  }

  @override
  dynamic deserializeByClassName(Map<String, dynamic> data) {
    var dataClassName = data['className'];
    if (dataClassName is! String) {
      return super.deserializeByClassName(data);
    }
    if (dataClassName == 'AccessBudget') {
      return deserialize<_in0c00mk.AccessBudget>(data['data']);
    }
    if (dataClassName == 'AccessEvent') {
      return deserialize<_icz1f65n.AccessEvent>(data['data']);
    }
    if (dataClassName == 'AccessInputException') {
      return deserialize<_iyz49jbz.AccessInputException>(data['data']);
    }
    if (dataClassName == 'AccessKeyCheck') {
      return deserialize<_i9hmqrku.AccessKeyCheck>(data['data']);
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
    if (dataClassName == 'AlertRow') {
      return deserialize<_iqmz6gj4.AlertRow>(data['data']);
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
    if (dataClassName == 'DeliveryAttempt') {
      return deserialize<_ihd6gt0n.DeliveryAttempt>(data['data']);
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
    if (dataClassName == 'FirstAdmin') {
      return deserialize<_iwt9lq6v.FirstAdmin>(data['data']);
    }
    if (dataClassName == 'Icinga2AdmittedBatch') {
      return deserialize<_iyvfq7h8.Icinga2AdmittedBatch>(data['data']);
    }
    if (dataClassName == 'Icinga2ConsumerStatus') {
      return deserialize<_i0zg1hdn.Icinga2ConsumerStatus>(data['data']);
    }
    if (dataClassName == 'Icinga2ConsumerSync') {
      return deserialize<_id40rhfu.Icinga2ConsumerSync>(data['data']);
    }
    if (dataClassName == 'Icinga2StreamLeaseRow') {
      return deserialize<_iwydjvnk.Icinga2StreamLeaseRow>(data['data']);
    }
    if (dataClassName == 'Icinga2StreamResyncRow') {
      return deserialize<_i6orwhmp.Icinga2StreamResyncRow>(data['data']);
    }
    if (dataClassName == 'Icinga2StreamStatusRow') {
      return deserialize<_iph5wq9a.Icinga2StreamStatusRow>(data['data']);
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
    if (dataClassName == 'IngestActiveConfig') {
      return deserialize<_ibsgqcqa.IngestActiveConfig>(data['data']);
    }
    if (dataClassName == 'IngestConfigSnapshot') {
      return deserialize<_iwupdujg.IngestConfigSnapshot>(data['data']);
    }
    if (dataClassName == 'IngestSecretCommitment') {
      return deserialize<_iupiayjd.IngestSecretCommitment>(data['data']);
    }
    if (dataClassName == 'IngestSourceRow') {
      return deserialize<_inhmna33.IngestSourceRow>(data['data']);
    }
    if (dataClassName == 'IngestSourceCredential') {
      return deserialize<_ib6287mr.IngestSourceCredential>(data['data']);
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
    if (dataClassName == 'ObservationKeyRow') {
      return deserialize<_ii70ink4.ObservationKeyRow>(data['data']);
    }
    if (dataClassName == 'Person') {
      return deserialize<_iensfz4m.Person>(data['data']);
    }
    if (dataClassName == 'PersonPage') {
      return deserialize<_id48nwxw.PersonPage>(data['data']);
    }
    if (dataClassName == 'PersonSession') {
      return deserialize<_iz9nwj2j.PersonSession>(data['data']);
    }
    if (dataClassName == 'PersonSummary') {
      return deserialize<_icw7xtub.PersonSummary>(data['data']);
    }
    if (dataClassName == 'PipelineFailure') {
      return deserialize<_ir1rifdz.PipelineFailure>(data['data']);
    }
    if (dataClassName == 'PluginDefinitionHealth') {
      return deserialize<_iqfe2rop.PluginDefinitionHealth>(data['data']);
    }
    if (dataClassName == 'PluginInstanceStatus') {
      return deserialize<_i5barlkw.PluginInstanceStatus>(data['data']);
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
    if (dataClassName == 'SecretRecord') {
      return deserialize<_ibz1p89x.SecretRecord>(data['data']);
    }
    if (dataClassName == 'SessionEnded') {
      return deserialize<_iujb78g5.SessionEnded>(data['data']);
    }
    if (dataClassName == 'SessionSummary') {
      return deserialize<_iyev9wi0.SessionSummary>(data['data']);
    }
    if (dataClassName == 'SignInCode') {
      return deserialize<_iy6eg0ya.SignInCode>(data['data']);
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
    if (dataClassName == 'TransportKey') {
      return deserialize<_ix76ovok.TransportKey>(data['data']);
    }
    if (dataClassName.startsWith('serverpod.')) {
      return _isp.Protocol().deserializeByClassName({
        ...data,
        'className': dataClassName.substring(10),
      });
    }
    return super.deserializeByClassName(data);
  }

  @override
  _is.Table? getTableForType(Type t) {
    {
      var table = _isp.Protocol().getTableForType(t);
      if (table != null) {
        return table;
      }
    }
    switch (t) {
      case _in0c00mk.AccessBudget:
        return _in0c00mk.AccessBudget.t;
      case _icz1f65n.AccessEvent:
        return _icz1f65n.AccessEvent.t;
      case _i9hmqrku.AccessKeyCheck:
        return _i9hmqrku.AccessKeyCheck.t;
      case _iqmz6gj4.AlertRow:
        return _iqmz6gj4.AlertRow.t;
      case _ihd6gt0n.DeliveryAttempt:
        return _ihd6gt0n.DeliveryAttempt.t;
      case _iwt9lq6v.FirstAdmin:
        return _iwt9lq6v.FirstAdmin.t;
      case _iyvfq7h8.Icinga2AdmittedBatch:
        return _iyvfq7h8.Icinga2AdmittedBatch.t;
      case _iwydjvnk.Icinga2StreamLeaseRow:
        return _iwydjvnk.Icinga2StreamLeaseRow.t;
      case _i6orwhmp.Icinga2StreamResyncRow:
        return _i6orwhmp.Icinga2StreamResyncRow.t;
      case _iph5wq9a.Icinga2StreamStatusRow:
        return _iph5wq9a.Icinga2StreamStatusRow.t;
      case _ibsgqcqa.IngestActiveConfig:
        return _ibsgqcqa.IngestActiveConfig.t;
      case _iwupdujg.IngestConfigSnapshot:
        return _iwupdujg.IngestConfigSnapshot.t;
      case _iupiayjd.IngestSecretCommitment:
        return _iupiayjd.IngestSecretCommitment.t;
      case _inhmna33.IngestSourceRow:
        return _inhmna33.IngestSourceRow.t;
      case _ib6287mr.IngestSourceCredential:
        return _ib6287mr.IngestSourceCredential.t;
      case _ii70ink4.ObservationKeyRow:
        return _ii70ink4.ObservationKeyRow.t;
      case _iensfz4m.Person:
        return _iensfz4m.Person.t;
      case _iz9nwj2j.PersonSession:
        return _iz9nwj2j.PersonSession.t;
      case _ir1rifdz.PipelineFailure:
        return _ir1rifdz.PipelineFailure.t;
      case _iqfe2rop.PluginDefinitionHealth:
        return _iqfe2rop.PluginDefinitionHealth.t;
      case _i5barlkw.PluginInstanceStatus:
        return _i5barlkw.PluginInstanceStatus.t;
      case _ibz1p89x.SecretRecord:
        return _ibz1p89x.SecretRecord.t;
      case _iy6eg0ya.SignInCode:
        return _iy6eg0ya.SignInCode.t;
      case _ix76ovok.TransportKey:
        return _ix76ovok.TransportKey.t;
    }
    return null;
  }

  @override
  List<_isp.TableDefinition> getTargetTableDefinitions() =>
      targetTableDefinitions;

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
    try {
      return _isp.Protocol().mapRecordToJson(record);
    } catch (_) {}
    throw Exception('Unsupported record type ${record.runtimeType}');
  }
}
