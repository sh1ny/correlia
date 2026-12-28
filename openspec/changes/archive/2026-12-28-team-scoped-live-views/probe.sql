-- Planning probe only. Use psql -X in a fresh disposable PostgreSQL 16 database.
-- Default: local limits. -v mixed=1: retained history. -v quiet=1: hidden backlog.
-- Never run against an application database. The visibility function is database-local.
\set ON_ERROR_STOP 1
SELECT version(); SET jit=off; SHOW work_mem;
CREATE TEMP TABLE person(id uuid primary key, role text, active boolean);
INSERT INTO person SELECT md5(n::text)::uuid,'viewer',true FROM generate_series(1,20000)n;
CREATE TEMP TABLE team(key text primary key);
INSERT INTO team SELECT 't'||n FROM generate_series(0,999)n;
CREATE TEMP TABLE team_member(person_id uuid,team_id text,role text,primary key(person_id,team_id));
INSERT INTO team_member SELECT md5(n::text)::uuid,'t'||((n*17+j)%1000),case when j%2=0 then 'operator' else 'viewer' end FROM generate_series(1,20000)n CROSS JOIN LATERAL generate_series(0,case when n=1 then 49 else 4 end)j;
ALTER TABLE person ADD COLUMN email text;
CREATE TEMP TABLE incidents (
  id bigserial PRIMARY KEY,
  tenant text NOT NULL,
  rule_id text NOT NULL,
  group_digest text NOT NULL,
  lock_key bigint NOT NULL,
  group_namespace text,
  display_parts jsonb NOT NULL,
  status text NOT NULL CHECK (status IN ('open', 'resolved', 'closed')),
  admission_open boolean NOT NULL,
  admission_end text CHECK (admission_end IN ('cap', 'close')),
  opened_seconds bigint NOT NULL,
  opened_nanos integer NOT NULL,
  resolved_seconds bigint,
  resolved_nanos integer,
  closed_at timestamptz,
  closed_by text,
  snapshot_id text NOT NULL,
  threshold_unit text NOT NULL
    CHECK (threshold_unit IN ('distinct_active_alerts', 'distinct_hosts', 'observations')),
  threshold_count integer NOT NULL CHECK (threshold_count > 0),
  host_selector text,
  max_open_seconds integer CHECK (max_open_seconds > 0),
  reopen_seconds integer NOT NULL CHECK (reopen_seconds >= 0),
  active_members integer NOT NULL DEFAULT 0 CHECK (active_members >= 0),
  active_critical integer NOT NULL DEFAULT 0 CHECK (active_critical >= 0),
  active_error integer NOT NULL DEFAULT 0 CHECK (active_error >= 0),
  active_warning integer NOT NULL DEFAULT 0 CHECK (active_warning >= 0),
  active_info integer NOT NULL DEFAULT 0 CHECK (active_info >= 0),
  active_unknown integer NOT NULL DEFAULT 0 CHECK (active_unknown >= 0),
  distinct_hosts integer NOT NULL DEFAULT 0 CHECK (distinct_hosts >= 0),
  observation_count bigint NOT NULL DEFAULT 0 CHECK (observation_count >= 0),
  current_severity text,
  peak_severity text,
  crossed_seconds bigint,
  crossed_nanos integer,
  crossed_version bigint,
  owner_ref text,
  acknowledged_by text,
  acknowledged_at timestamptz,
  version bigint NOT NULL CHECK (version > 0),
  created_at timestamptz NOT NULL,
  updated_at timestamptz NOT NULL,
  CHECK (admission_open = (admission_end IS NULL)),
  CHECK ((crossed_seconds IS NULL) = (crossed_version IS NULL))
,
 team_id text, split_from_id bigint, merged_into_id bigint);
INSERT INTO incidents(id,tenant,rule_id,group_digest,lock_key,display_parts,status,admission_open,
 opened_seconds,opened_nanos,snapshot_id,threshold_unit,threshold_count,reopen_seconds,current_severity,
 crossed_seconds,crossed_version,version,created_at,updated_at,team_id)
SELECT n,'default','r',n::text,n,'[]',case when n%3=0 then 'resolved' else 'open' end,true,n,0,'s',
 'observations',1,0,'warning',case when n%11<>0 then n end,case when n%11<>0 then 1 end,4,now(),now(),
 case when n%101<>0 then 't'||(n%1000) end FROM generate_series(1,25000)n;
CREATE TEMP TABLE incident_alerts(incident_id bigint,alert_id bigint not null,rule_id text,join_seq bigint, active boolean, primary key(incident_id,alert_id));
INSERT INTO incident_alerts SELECT 1+((n*23::bigint)%25000),1+((n*41::bigint)%90001),'r'||(n%4),n,n%3<>0 FROM generate_series(1,100196)n;
CREATE INDEX ON incident_alerts(alert_id,rule_id,join_seq desc);
ALTER TABLE incident_alerts ADD COLUMN left_after_close boolean DEFAULT false;
CREATE TEMP VIEW data AS SELECT n::bigint id,1::bigint version,'firing'::text status, (array['critical','warning','error','unknown','info'])[1+n%5] severity, repeat('x',64) summary,'source'::text source, timestamp '2026-01-01'+n*interval '1s' since, timestamp '2026-01-02' observed, null::text url,case when n%4=0 then null when n%4=1 then 'other' else 't'||(n%1000) end team_id FROM generate_series(1,120000)n;
CREATE TEMP TABLE alerts AS TABLE data;
ALTER TABLE alerts ADD PRIMARY KEY(id);
CREATE UNIQUE INDEX ON incident_alerts(alert_id,rule_id) WHERE active;
CREATE INDEX alerts_firing_id_idx ON alerts(id) WHERE status='firing';
CREATE TEMP TABLE activity AS SELECT n::bigint id,n::text::xid8 txid,now() occurred_at,
 case when n%2=0 then 'alert' else 'incident' end entity_kind,
 case when n%2=0 then 1+(n*41::bigint)%120000 else 1+(n/2)%25000 end entity_id,
 1::bigint entity_version,case when n%2=0 then 'created' else 'opened' end change_kind,
 null::bigint related_incident_id,null::text actor_ref FROM generate_series(1,100000)n;
CREATE INDEX activity_txid_id_idx ON activity(txid,id);
CREATE INDEX activity_entity_idx ON activity(entity_kind,entity_id);
CREATE FUNCTION public.correlia_console_visible(kind text) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
  SELECT kind IN ('opened','member_joined','member_rejoined','member_left',
    'severity_changed','resolved','reopened','admission_ended','threshold_crossed',
    'closed','acknowledged','unacknowledged','linked','merged_in','merged_out','split_opened','split_out')
$$;
CREATE INDEX activity_incident_console_visible_idx
  ON activity(entity_id,entity_version DESC,id DESC) INCLUDE (occurred_at)
  WHERE entity_kind='incident' AND correlia_console_visible(change_kind);
CREATE INDEX activity_incident_console_reopened_idx
  ON activity(entity_id)
  WHERE entity_kind='incident' AND change_kind='reopened';

ALTER TABLE incidents
  ADD COLUMN reopened_seconds bigint,
  ADD COLUMN reopened_nanos integer,
  ADD COLUMN prior_resolved_seconds bigint,
  ADD COLUMN prior_resolved_nanos integer,
  ADD COLUMN merged_member_count integer CHECK (merged_member_count >= 0),
  ADD COLUMN member_reorder_version bigint CHECK (member_reorder_version BETWEEN 1 AND version),
  ADD CHECK (num_nonnulls(reopened_seconds,reopened_nanos,prior_resolved_seconds,prior_resolved_nanos) IN (0,4));

CREATE TEMP TABLE matcher_failure(id bigint primary key,snapshot_id text,rule_id text,failure_count int);
VACUUM ANALYZE activity;
VACUUM ANALYZE person;
VACUUM ANALYZE incident_alerts;
CREATE TEMP VIEW caller AS SELECT md5('1')::uuid id,'viewer'::text role;
CREATE TEMP VIEW incident_feed AS
 SELECT a.*,case when (c.role='admin' OR p.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=p.team_id)) then p.id end peer
 FROM activity a JOIN incidents i ON i.id=a.entity_id CROSS JOIN caller c
 LEFT JOIN incidents p ON p.id=a.related_incident_id
 WHERE a.entity_kind='incident' AND i.tenant='default' AND i.crossed_version IS NOT NULL
 AND correlia_console_visible(a.change_kind) AND (c.role='admin' OR i.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=i.team_id))
 AND (a.change_kind<>'linked' OR (p.id IS NOT NULL AND (c.role='admin' OR p.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=p.team_id))));
CREATE TEMP VIEW alert_feed AS
 SELECT a.*,f.snapshot_id,f.rule_id,f.failure_count FROM activity a CROSS JOIN caller c
 LEFT JOIN matcher_failure f ON a.entity_kind='matcher_failure' AND f.id=a.entity_id
 WHERE CASE a.entity_kind WHEN 'alert' THEN (
 SELECT coalesce(t.readable,(c.role='admin' OR k.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=k.team_id)))
 FROM alerts x LEFT JOIN LATERAL (
 SELECT ia.alert_id,bool_or((c.role='admin' OR i.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=i.team_id))) readable FROM incident_alerts ia
 JOIN incidents i ON i.id=ia.incident_id WHERE ia.alert_id=x.id AND i.crossed_version IS NOT NULL
 AND i.team_id IS NOT NULL GROUP BY ia.alert_id) t ON true
 LEFT JOIN (SELECT key team_id FROM team) k ON k.team_id=x.team_id
 WHERE x.id=a.entity_id)
 WHEN 'incident' THEN EXISTS (SELECT 1 FROM incidents i LEFT JOIN incidents p ON p.id=a.related_incident_id
 WHERE i.id=a.entity_id AND i.tenant='default' AND (c.role='admin' OR i.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=i.team_id))
 AND (a.change_kind<>'linked' OR (p.id IS NOT NULL AND (c.role='admin' OR p.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=p.team_id)))))
 ELSE c.role='admin' END;
CREATE TEMP VIEW reload AS
 SELECT a.id,version,status,severity,summary,source,since,observed,url,count(*) over() total
 FROM alerts a CROSS JOIN caller c LEFT JOIN (
 SELECT ia.alert_id,bool_or((c.role='admin' OR i.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=i.team_id))) readable FROM incident_alerts ia
 JOIN alerts f ON f.id=ia.alert_id AND f.status='firing' JOIN incidents i ON i.id=ia.incident_id CROSS JOIN caller c
 WHERE i.crossed_version IS NOT NULL AND i.team_id IS NOT NULL GROUP BY ia.alert_id) t ON t.alert_id=a.id
 LEFT JOIN (SELECT key team_id FROM team) k ON k.team_id=a.team_id
 WHERE a.status='firing' AND coalesce(t.readable,(c.role='admin' OR k.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=k.team_id)))
 ORDER BY CASE severity WHEN 'critical' THEN 0 WHEN 'error' THEN 1 WHEN 'warning' THEN 2 WHEN 'unknown' THEN 3 WHEN 'info' THEN 4 ELSE 3 END,since DESC NULLS LAST,a.id LIMIT 500;
CREATE TEMP VIEW open_ids AS SELECT i.id FROM incidents i CROSS JOIN caller c
 WHERE (c.role='admin' OR i.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=i.team_id)) AND tenant='default' AND status='open' AND crossed_version IS NOT NULL
 ORDER BY CASE current_severity WHEN 'critical' THEN 0
  WHEN 'error' THEN 1 WHEN 'warning' THEN 2 WHEN 'unknown' THEN 3
  WHEN 'info' THEN 4 ELSE 5 END,opened_seconds DESC,opened_nanos DESC,i.id LIMIT 500;
CREATE TEMP TABLE results(label text,kind text,rows_seen int,p50 numeric,p95 numeric);
CREATE FUNCTION pg_temp.run(label text,kind text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE queries text[]; page text; ids bigint[]; n int; q text; plan json; elapsed float; times float[]='{}';
BEGIN
 queries:=ARRAY[$q$SELECT id,role,(SELECT json_agg(json_build_array(team_id,role) ORDER BY team_id COLLATE "C")
 FROM team_member WHERE person_id=p.id) FROM person p WHERE id=md5('1')::uuid AND active$q$];
 IF kind='reload' THEN
   queries:=queries||ARRAY['SELECT * FROM reload']; SELECT count(*) INTO n FROM reload;
 ELSE
   page:=format($q$SELECT * FROM %I WHERE (txid,id)>('0'::xid8,0) AND txid<'99901'::xid8 ORDER BY txid,id LIMIT 201$q$,kind);
   queries:=queries||ARRAY[page,format($q$SELECT EXISTS(SELECT FROM %I WHERE txid>='99901'::xid8)$q$,kind)];
   EXECUTE 'SELECT count(*) FROM ('||page||') x' INTO n;
   IF kind='incident_feed' THEN
     SELECT array_agg(id) INTO ids FROM (SELECT id FROM open_ids UNION SELECT entity_id FROM
       (SELECT * FROM incident_feed WHERE txid<'99901'::xid8 ORDER BY txid,id LIMIT 200) x) y;
     IF (SELECT count(*) FROM open_ids)<>500 THEN RAISE EXCEPTION 'needs ended fill'; END IF;
     queries:=queries||ARRAY[$q$SELECT count(*) FILTER(WHERE crossed_version IS NOT NULL AND status='open'),
        count(*) FILTER(WHERE crossed_version IS NOT NULL AND status<>'open'),
        count(*) FILTER(WHERE crossed_version IS NULL AND status='open'),
        count(*) FILTER(WHERE crossed_version IS NULL AND status='resolved')
        FROM incidents i CROSS JOIN caller c WHERE (c.role='admin' OR i.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=i.team_id)) AND tenant='default'$q$,
        'SELECT * FROM open_ids',format($q$SELECT i.id,i.version,i.status,i.rule_id,i.snapshot_id,i.group_namespace,i.display_parts::text,
        i.current_severity,i.peak_severity,i.acknowledged_at,i.active_members,
        i.opened_seconds,i.opened_nanos,i.resolved_seconds,i.resolved_nanos,i.closed_at,
        i.reopened_seconds,i.reopened_nanos,i.prior_resolved_seconds,i.prior_resolved_nanos,
        i.reopen_seconds,i.max_open_seconds,i.admission_end,
        CASE WHEN (c.role='admin' OR origin.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=origin.team_id)) THEN i.split_from_id END AS split_from_id,
        CASE WHEN (c.role='admin' OR target.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=target.team_id)) THEN i.merged_into_id END AS merged_into_id,
        CASE WHEN (c.role='admin' OR target.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=target.team_id)) THEN i.merged_member_count END AS merged_member_count,
        v.occurred_at AS last_change,
        COALESCE(owner.email,i.owner_ref) AS owner,owner.active IS FALSE AS owner_removed,
        COALESCE(closer.email,i.closed_by) AS closed_by,closer.active IS FALSE AS closed_by_removed,
        COALESCE(splitter.email,split.actor_ref) AS split_by,splitter.active IS FALSE AS split_by_removed,
        (i.reopened_seconds IS NOT NULL OR EXISTS (SELECT 1 FROM activity a
          WHERE a.entity_kind='incident' AND a.entity_id=i.id AND a.change_kind='reopened')) AS was_reopened,
        members.total AS members,
        CASE WHEN i.status='closed' AND i.merged_into_id IS NULL THEN members.at_close END AS firing_at_close,
        (i.status='resolved' AND i.resolved_seconds IS NOT NULL
          AND i.split_from_id IS NULL AND i.reopen_seconds>0 AND i.admission_open
          AND NOT EXISTS (SELECT 1 FROM incidents newer
            WHERE (newer.tenant,newer.rule_id,newer.group_digest)=(i.tenant,i.rule_id,i.group_digest)
              AND ((newer.split_from_id IS NULL AND newer.id>i.id)
                   OR (newer.status='open' AND newer.admission_open)))) AS can_reopen
      FROM incidents i LEFT JOIN LATERAL (SELECT occurred_at FROM activity
  WHERE entity_kind='incident' AND entity_id=i.id AND correlia_console_visible(change_kind)
  ORDER BY entity_version DESC,id DESC LIMIT 1) v ON true
      CROSS JOIN LATERAL (SELECT count(*) AS total,
        count(*) FILTER(WHERE m.active OR m.left_after_close) AS at_close
        FROM incident_alerts m WHERE m.incident_id=i.id) members
      LEFT JOIN LATERAL (SELECT actor_ref FROM activity a
        WHERE i.split_from_id IS NOT NULL AND a.entity_kind='incident' AND a.entity_id=i.id
          AND a.change_kind='split_opened' AND a.entity_version=1 LIMIT 1) split ON true
      LEFT JOIN person owner ON 'person:'||owner.id::text=i.owner_ref
      LEFT JOIN person closer ON 'person:'||closer.id::text=i.closed_by
      LEFT JOIN person splitter ON 'person:'||splitter.id::text=split.actor_ref AND i.status='open'
      LEFT JOIN incidents origin ON origin.id=i.split_from_id
      LEFT JOIN incidents target ON target.id=i.merged_into_id
      CROSS JOIN caller c WHERE (c.role='admin' OR i.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=i.team_id)) AND
        i.tenant='default' AND i.id=ANY(%L::bigint[]) AND i.crossed_version IS NOT NULL
$q$,ids)];
   ELSE
     SELECT array_agg(distinct entity_id) INTO ids FROM
       (SELECT * FROM alert_feed WHERE txid<'99901'::xid8 ORDER BY txid,id LIMIT 200) x WHERE entity_kind='alert';
     queries:=queries||ARRAY[format('SELECT * FROM alerts WHERE id=ANY(%L::bigint[])',ids)];
   END IF;
 END IF;
 FOR j IN 0..30 LOOP
   elapsed:=0;
   FOREACH q IN ARRAY queries LOOP
     EXECUTE 'EXPLAIN (ANALYZE,TIMING OFF,FORMAT JSON) '||q INTO plan;
     IF j=0 THEN RAISE NOTICE 'plan % % %',label,kind,plan->0->'Plan'; END IF;
     elapsed:=elapsed+(plan->0->>'Execution Time')::float;
   END LOOP;
   IF j>0 THEN times:=array_append(times,elapsed); END IF;
 END LOOP;
 INSERT INTO results SELECT label,kind,n,round(percentile_cont(.50) within group(order by ms)::numeric,2),
 round(percentile_cont(.95) within group(order by ms)::numeric,2) FROM unnest(times) ms;
END $$;
\if :{?mixed}
-- Monotone remapping puts seven or eight resolved IDs between firing IDs.
CREATE FUNCTION pg_temp.live_id(n bigint) RETURNS bigint LANGUAGE sql IMMUTABLE AS
 'SELECT 1+(n-1)*1019803/119999';
CREATE TEMP TABLE resolved AS SELECT j+((j*119999::bigint+899803)/899804) AS id, j+120000 AS n
 FROM generate_series(1,899804) j;
TRUNCATE alerts,incident_alerts;
INSERT INTO alerts
 SELECT pg_temp.live_id(id) AS id,version,status,severity,summary,source,since,observed,url,team_id FROM data
 UNION ALL SELECT id,1,'resolved','info',repeat('x',64),'source',timestamp '2026-01-01',timestamp '2026-01-02',null,null FROM resolved
 ORDER BY id;
INSERT INTO incident_alerts SELECT 1+((n*23::bigint)%25000),pg_temp.live_id(1+((n*41::bigint)%90001)),'r'||(n%4),n,n%3<>0 FROM generate_series(1,100196)n;
INSERT INTO incident_alerts SELECT 1+((n*23)%25000),id,'r'||(n%4),n-19804,false FROM resolved;
UPDATE activity SET entity_id=pg_temp.live_id(entity_id) WHERE entity_kind='alert';
VACUUM ANALYZE activity;
VACUUM ANALYZE incident_alerts;
VACUUM ANALYZE incidents;
ANALYZE team; ANALYZE team_member;
REINDEX INDEX alerts_firing_id_idx;
VACUUM ANALYZE alerts;
SELECT pg_temp.run('mixed120',kind) FROM (VALUES ('incident_feed'),('alert_feed'),('reload')) v(kind);
UPDATE alerts SET status='resolved' WHERE status='firing' AND id NOT IN
 (SELECT pg_temp.live_id(1+60*j+(17*j)%60) FROM generate_series(0,1999) j);
REINDEX INDEX alerts_firing_id_idx;
VACUUM ANALYZE alerts;
SELECT pg_temp.run('mixed2',kind) FROM (VALUES ('incident_feed'),('alert_feed'),('reload')) v(kind);
TABLE results;
\elif :{?quiet}
UPDATE incidents SET team_id='t999'; UPDATE alerts SET team_id='t999';
VACUUM ANALYZE alerts;
VACUUM ANALYZE incidents;
ANALYZE team; ANALYZE team_member;
SELECT pg_temp.run('foreign100k','alert_feed');
TABLE results;
\else
SELECT regexp_split_to_table(format($cmd$%s
 UPDATE alerts SET status=CASE WHEN %s=120000 OR (id-1)%%60=((id-1)/60*17)%%60 THEN 'firing' ELSE 'resolved' END;
 REINDEX INDEX alerts_firing_id_idx;
 VACUUM ANALYZE alerts;
 VACUUM ANALYZE incidents;
 ANALYZE team; ANALYZE team_member;
 SELECT pg_temp.run(%L,kind) FROM (VALUES ('incident_feed'),('alert_feed'),('reload')) v(kind);$cmd$,
 case when ord=3 then 'TRUNCATE team_member,team; UPDATE incidents SET team_id=null; UPDATE alerts SET team_id=null;' else '' end,
 firing,label),';') FROM (VALUES (1,2000,'teams2'),(2,120000,'teams120'),(3,2000,'none2'),(4,120000,'none120')) cases(ord,firing,label)
 ORDER BY ord
\gexec
TABLE results;
\endif
