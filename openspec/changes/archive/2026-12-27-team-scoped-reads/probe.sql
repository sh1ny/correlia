\set ON_ERROR_STOP 1
SELECT version(); SET jit=off; SHOW work_mem;
CREATE TEMP TABLE person(id uuid primary key, role text, active boolean);
INSERT INTO person SELECT md5(n::text)::uuid,'viewer',true FROM generate_series(1,20000)n;
CREATE TEMP TABLE team(key text primary key);
INSERT INTO team SELECT 't'||n FROM generate_series(0,999)n;
CREATE TEMP TABLE team_member(person_id uuid,team_id text,role text,primary key(person_id,team_id));
INSERT INTO team_member SELECT md5(n::text)::uuid,'t'||((n*17+j)%1000),case when j%2=0 then 'operator' else 'viewer' end FROM generate_series(1,20000)n CROSS JOIN LATERAL generate_series(0,case when n=1 then 49 else 4 end)j;
CREATE TEMP TABLE incidents(id bigint primary key,team_id text,crossed_version bigint);
INSERT INTO incidents SELECT n,case when n%101<>0 then 't'||(n%1000) end,case when n%11<>0 then 1 end FROM generate_series(1,25000)n;

CREATE TEMP TABLE incident_alerts(incident_id bigint,alert_id bigint not null,rule_id text,join_seq bigint, active boolean, primary key(incident_id,alert_id));
INSERT INTO incident_alerts SELECT 1+((n*23::bigint)%25000),1+((n*41::bigint)%90001),'r'||(n%4),n,n%3<>0 FROM generate_series(1,100196)n;
CREATE INDEX ON incident_alerts(alert_id,rule_id,join_seq desc);
CREATE TEMP TABLE activity AS SELECT n AS id,n%25000+1 AS entity_id FROM generate_series(1,100000)n;
CREATE TEMP VIEW data AS SELECT n::bigint id,1::bigint version,'firing'::text status, (array['critical','warning','error','unknown','info'])[1+n%5] severity, repeat('x',64) summary,'source'::text source, timestamp '2026-01-01'+n*interval '1s' since, timestamp '2026-01-02' observed, null::text url,case when n%4=0 then null when n%4=1 then 'other' else 't'||(n%1000) end team_id FROM generate_series(1,120000)n;
CREATE TEMP TABLE alerts AS TABLE data;
ALTER TABLE alerts ADD PRIMARY KEY(id);
CREATE UNIQUE INDEX ON incident_alerts(alert_id,rule_id) WHERE active;
ANALYZE alerts; ANALYZE incidents; ANALYZE incident_alerts; ANALYZE team; ANALYZE team_member; ANALYZE person;

CREATE TEMP TABLE samples(scenario text, variant text, indexed bool, page int, readable int, ids text, p50 numeric, p95 numeric, plan json);
CREATE FUNCTION pg_temp.measure(s text, v text, idx bool) RETURNS void LANGUAGE plpgsql AS $$
DECLARE q text; p json; times float[]='{}'; n int; t int; h text;
BEGIN
 IF v='today' THEN q=$base$SELECT id,version,status,severity,summary,source,since,observed,url,count(*) over() total FROM alerts a WHERE status='firing'
$base$;
 ELSE q=format($scope$WITH caller AS MATERIALIZED (SELECT id,role FROM person WHERE id=md5('1')::uuid and active), assigned AS (
 SELECT ia.alert_id,bool_or(c.role='admin' OR i.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=i.team_id)) AS ok
 FROM incident_alerts ia JOIN incidents i ON i.id=ia.incident_id CROSS JOIN caller c %s
 WHERE %s i.crossed_version IS NOT NULL AND i.team_id IS NOT NULL GROUP BY ia.alert_id)
SELECT a.id,version,status,severity,summary,source,since,observed,url,count(*) over() total FROM alerts a CROSS JOIN caller c
LEFT JOIN assigned s ON s.alert_id=a.id LEFT JOIN (SELECT key AS team_id FROM team) k ON k.team_id=a.team_id
WHERE status='firing' AND coalesce(s.ok,(c.role='admin' OR k.team_id IS NULL OR EXISTS (SELECT 1 FROM team_member m WHERE m.person_id=c.id AND m.team_id=k.team_id)))
$scope$,
  CASE WHEN v LIKE 'firing%' THEN 'JOIN alerts f ON f.id=ia.alert_id AND f.status=''firing''' ELSE '' END,
  CASE WHEN v LIKE '%guard' THEN 'EXISTS (SELECT FROM team) AND' ELSE '' END);
 END IF;
 q=q||$order$ORDER BY CASE severity WHEN 'critical' THEN 0 WHEN 'error' THEN 1 WHEN 'warning' THEN 2 WHEN 'unknown' THEN 3 WHEN 'info' THEN 4 ELSE 3 END,since DESC NULLS LAST,a.id LIMIT 500$order$;
 EXECUTE 'SELECT count(*),max(total),md5(string_agg(id::text, '','')) FROM ('||q||') x' INTO n,t,h;
 FOR j IN 1..30 LOOP
  EXECUTE 'EXPLAIN (ANALYZE,TIMING OFF,FORMAT JSON) '||q INTO p;
  times=array_append(times,(p->0->>'Execution Time')::float);
 END LOOP;
 EXECUTE 'EXPLAIN (ANALYZE,TIMING OFF,BUFFERS,FORMAT JSON) '||q INTO p;
 INSERT INTO samples SELECT s,v,idx,n,t,h,round(percentile_cont(.50) within group(order by ms)::numeric,2),round(percentile_cont(.95) within group(order by ms)::numeric,2),p FROM unnest(times) ms;
END $$;
CREATE FUNCTION pg_temp.matrix(s text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM pg_temp.measure(s,'today',false);
 PERFORM pg_temp.measure(s,'all',false);
 PERFORM pg_temp.measure(s,'all-guard',false);
 CREATE INDEX proposed ON incidents(team_id,id);
 PERFORM pg_temp.measure(s,'all',true);
 PERFORM pg_temp.measure(s,'all-guard',true);
 DROP INDEX proposed;
END $$;
-- Default: compare both shapes. Pass -v matrix=1 for the original guard/index matrix.
\if :{?matrix}
SELECT pg_temp.matrix('teams');
\else
SELECT pg_temp.measure('teams','all',false);
SELECT pg_temp.measure('teams','firing',false);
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
ANALYZE alerts; ANALYZE incident_alerts; ANALYZE incidents; ANALYZE team; ANALYZE team_member; ANALYZE person;
SELECT status,count(*),min(id),max(id) FROM alerts GROUP BY status;
SELECT count(*) FROM incident_alerts;
SELECT pg_temp.measure('mixed','all',false);
SELECT pg_temp.measure('mixed','firing',false);
TRUNCATE incident_alerts;
INSERT INTO incident_alerts SELECT 1+((n*23::bigint)%25000),1+((n*41::bigint)%90001),'r'||(n%4),n,n%3<>0 FROM generate_series(1,100196)n;
ANALYZE incident_alerts;
\endif
TRUNCATE team,team_member,incidents,alerts;
INSERT INTO incidents SELECT n,null,case when n%11<>0 then 1 end FROM generate_series(1,25000)n;
INSERT INTO alerts SELECT id,version,status,severity,summary,source,since,observed,url,null FROM data;
ANALYZE alerts; ANALYZE incidents; ANALYZE team; ANALYZE team_member;
\if :{?matrix}
SELECT pg_temp.matrix('none');
\else
SELECT pg_temp.measure('none','all',false);
SELECT pg_temp.measure('none','firing',false);
\endif
DO $$ BEGIN
 IF EXISTS (SELECT FROM samples WHERE page<>500 OR readable IS DISTINCT FROM
     CASE WHEN scenario='none' OR variant='today' THEN 120000 ELSE 24073 END) OR
 EXISTS (SELECT FROM samples WHERE variant<>'today' GROUP BY scenario HAVING count(DISTINCT ids)<>1) OR
 (SELECT count(DISTINCT ids) FROM samples WHERE scenario='none' OR variant='today')<>1 THEN RAISE EXCEPTION 'inconsistent pages'; END IF;
END $$;
SELECT scenario,variant,indexed,page,readable,p50,p95 FROM samples;
SELECT row_to_json(s) FROM samples s;
