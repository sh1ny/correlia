import 'package:correlia_server/src/incident/lock_key.dart';

/// SQL for a firing alert as releases before team assignment stored it.
String oldAlert(String fingerprint) =>
    '''
INSERT INTO alerts (tenant,fingerprint,status,severity,summary,"sourceInstance",
  "firingSince","fenceEffectiveSeconds","fenceEffectiveNanos","fenceObservedSeconds",
  "fenceObservedNanos","fenceEventId","lastObservedAt",version,"createdAt","updatedAt")
VALUES ('default','$fingerprint','firing','warning','old','test',correlia_now(),0,0,0,0,
  '00000000-0000-4000-8000-000000000001',correlia_now(),1,correlia_now(),correlia_now());
''';

/// SQL for [oldAlert] in an open incident of rule `r`, with its activity.
String oldIncident(String fingerprint) =>
    '''
${oldAlert(fingerprint)}
WITH alert AS (SELECT id FROM alerts WHERE fingerprint='$fingerprint'),
incident AS (
  INSERT INTO incidents (tenant,rule_id,group_digest,lock_key,display_parts,status,
    admission_open,opened_seconds,opened_nanos,snapshot_id,threshold_unit,threshold_count,
    reopen_seconds,active_members,active_warning,observation_count,current_severity,
    peak_severity,version,created_at,updated_at)
  SELECT 'default','r','$fingerprint',
    ${groupLockKey(tenant: 'default', ruleId: 'r', groupDigest: fingerprint)},'[]','open',true,0,0,'old',
    'distinct_active_alerts',10,300,1,1,1,'warning','warning',1,correlia_now(),correlia_now()
  FROM alert RETURNING id
), member AS (
  INSERT INTO incident_alerts (incident_id,alert_id,rule_id,active,severity,
    first_joined_seconds,first_joined_nanos,last_joined_seconds,last_joined_nanos,join_seq,
    first_placement_version)
  SELECT i.id,a.id,'r',true,'warning',0,0,0,0,nextval('incident_join_seq'),1
  FROM incident i, alert a
)
INSERT INTO activity (occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
SELECT correlia_now(),'alert',id,1,'created','pipeline' FROM alert
UNION ALL SELECT correlia_now(),'incident',id,1,'opened','pipeline' FROM incident;
''';
