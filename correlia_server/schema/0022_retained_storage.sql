-- Offline seed. Payload tables and schema version commit together.
LOCK TABLE raw_inbox, events, outbox IN ACCESS EXCLUSIVE MODE;

CREATE FUNCTION correlia_completion_allowance() RETURNS bigint LANGUAGE sql IMMUTABLE
RETURN 16777216::bigint; -- pipelineFanoutLimit in pipeline.dart

ALTER TABLE pipeline_disk_sample
  ADD COLUMN retained_bytes bigint NOT NULL DEFAULT 0 CHECK (retained_bytes >= 0),
  ADD COLUMN reserved_bytes bigint NOT NULL DEFAULT 0 CHECK (reserved_bytes >= 0),
  ADD COLUMN materialized_total numeric NOT NULL DEFAULT 0,
  ADD COLUMN sample_baseline numeric NOT NULL DEFAULT 0,
  ADD COLUMN sample_generation bigint NOT NULL DEFAULT 0;

CREATE TABLE pipeline_storage_child (
  child oid PRIMARY KEY,
  parent text NOT NULL,
  retained_bytes bigint NOT NULL CHECK (retained_bytes >= 0),
  reserved_bytes bigint NOT NULL CHECK (reserved_bytes >= 0)
);
CREATE INDEX pipeline_storage_child_parent ON pipeline_storage_child(parent);
INSERT INTO pipeline_storage_child
SELECT * FROM (
  SELECT tableoid,'raw_inbox',sum(octet_length(body)),
    count(*) FILTER (WHERE status='pending')*correlia_completion_allowance()
  FROM raw_inbox GROUP BY tableoid
  UNION ALL SELECT tableoid,'events',sum(octet_length(payload)),0 FROM events GROUP BY tableoid
  UNION ALL SELECT tableoid,'outbox',sum(octet_length(payload)),0 FROM outbox GROUP BY tableoid
) AS stored(child,parent,retained,reserved)
WHERE retained<>0 OR reserved<>0;
UPDATE pipeline_disk_sample SET sampled_at='-infinity',database_bytes=0,
  (retained_bytes,reserved_bytes)=(SELECT coalesce(sum(retained_bytes),0),coalesce(sum(reserved_bytes),0)
    FROM pipeline_storage_child);

CREATE TABLE pipeline_storage_unsettled (writer xid8 PRIMARY KEY);
CREATE TABLE pipeline_storage_delta (
  writer xid8 NOT NULL,
  child oid NOT NULL,
  parent text NOT NULL,
  work_at timestamptz NOT NULL,
  work_id uuid NOT NULL,
  disposition text NOT NULL,
  old_bytes integer NOT NULL,
  new_bytes integer NOT NULL,
  old_pending boolean NOT NULL,
  new_pending boolean NOT NULL,
  PRIMARY KEY(writer,child,work_at,work_id,disposition)
);

CREATE FUNCTION correlia_storage_commit_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM pipeline_storage_unsettled WHERE writer=NEW.writer) THEN
    RAISE EXCEPTION USING ERRCODE='CR002',MESSAGE='retained storage write was not settled';
  END IF;
  RETURN NULL;
END;
$$;
CREATE CONSTRAINT TRIGGER storage_commit_guard AFTER INSERT ON pipeline_storage_unsettled
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION correlia_storage_commit_guard();

CREATE FUNCTION correlia_storage_stage() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  writer_id xid8;
  p text := TG_ARGV[0];
  at timestamptz;
  id uuid;
  kind text := '';
  before_bytes int := 0;
  after_bytes int := 0;
  before_pending boolean := false;
  after_pending boolean := false;
BEGIN
  IF p='raw_inbox' THEN
    IF TG_OP<>'INSERT' THEN
      at := OLD.observed_at;
      id := OLD.raw_id;
      before_bytes := octet_length(OLD.body);
      before_pending := OLD.status='pending';
    END IF;
    IF TG_OP<>'DELETE' THEN
      at := NEW.observed_at;
      id := NEW.raw_id;
      after_bytes := octet_length(NEW.body);
      after_pending := NEW.status='pending';
    END IF;
  ELSE
    IF TG_OP<>'INSERT' THEN
      before_bytes := octet_length(OLD.payload);
      IF p='events' THEN
        at := OLD.observed_at;
        id := OLD.event_id;
        kind := OLD.disposition;
      ELSE
        at := OLD.created_at;
        id := OLD.delivery_id;
      END IF;
    END IF;
    IF TG_OP<>'DELETE' THEN
      after_bytes := octet_length(NEW.payload);
      IF p='events' THEN
        at := NEW.observed_at;
        id := NEW.event_id;
        kind := NEW.disposition;
      ELSE
        at := NEW.created_at;
        id := NEW.delivery_id;
      END IF;
    END IF;
  END IF;
  IF before_bytes=after_bytes AND before_pending=after_pending THEN RETURN NULL; END IF;
  writer_id := pg_current_xact_id();
  INSERT INTO pipeline_storage_unsettled VALUES (writer_id) ON CONFLICT DO NOTHING;
  INSERT INTO pipeline_storage_delta VALUES
    (writer_id,TG_RELID,p,at,id,kind,before_bytes,after_bytes,before_pending,after_pending)
  ON CONFLICT (writer,child,work_at,work_id,disposition) DO UPDATE
    SET new_bytes=excluded.new_bytes,new_pending=excluded.new_pending;
  RETURN NULL;
END;
$$;

CREATE FUNCTION correlia_storage_identity_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION USING ERRCODE='23000',MESSAGE='retained storage identity is immutable';
END;
$$;
CREATE TRIGGER storage_identity BEFORE UPDATE OF observed_at,raw_id ON raw_inbox
  FOR EACH ROW WHEN ((OLD.observed_at,OLD.raw_id) IS DISTINCT FROM (NEW.observed_at,NEW.raw_id))
  EXECUTE FUNCTION correlia_storage_identity_guard();
CREATE TRIGGER storage_identity BEFORE UPDATE OF observed_at,event_id,disposition ON events
  FOR EACH ROW WHEN ((OLD.observed_at,OLD.event_id,OLD.disposition) IS DISTINCT FROM
    (NEW.observed_at,NEW.event_id,NEW.disposition)) EXECUTE FUNCTION correlia_storage_identity_guard();
CREATE TRIGGER storage_identity BEFORE UPDATE OF created_at,delivery_id ON outbox
  FOR EACH ROW WHEN ((OLD.created_at,OLD.delivery_id) IS DISTINCT FROM (NEW.created_at,NEW.delivery_id))
  EXECUTE FUNCTION correlia_storage_identity_guard();
CREATE TRIGGER storage_stage AFTER INSERT OR DELETE OR UPDATE OF body,status ON raw_inbox
  FOR EACH ROW EXECUTE FUNCTION correlia_storage_stage('raw_inbox');
CREATE TRIGGER storage_stage AFTER INSERT OR DELETE OR UPDATE OF payload ON events
  FOR EACH ROW EXECUTE FUNCTION correlia_storage_stage('events');
CREATE TRIGGER storage_stage AFTER INSERT OR DELETE OR UPDATE OF payload ON outbox
  FOR EACH ROW EXECUTE FUNCTION correlia_storage_stage('outbox');

CREATE FUNCTION correlia_measure_database() RETURNS bigint LANGUAGE sql VOLATILE
RETURN pg_database_size(current_database());

-- Do not hold the account lock while measuring. The ticket captures the debit
-- baseline before measuring, not the debit observed at publication time.
CREATE FUNCTION correlia_storage_measure() RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  a pipeline_disk_sample;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pipeline_queue_policy WHERE disk_budget_bytes IS NOT NULL)
    THEN RETURN NULL; END IF;
  SELECT * INTO a FROM pipeline_disk_sample WHERE singleton=1;
  IF a.sampled_at > correlia_now()-interval '1 second'
    OR NOT pg_try_advisory_xact_lock(1129271903) THEN RETURN NULL; END IF;
  SELECT * INTO a FROM pipeline_disk_sample WHERE singleton=1;
  IF a.sampled_at > correlia_now()-interval '1 second' THEN RETURN NULL; END IF;
  RETURN jsonb_build_array(a.sample_generation,a.materialized_total,
    correlia_measure_database(),correlia_now())::text;
END;
$$;

-- The publication transaction takes the same fence as its final lock. An
-- admission sees either the previous policy or the newly committed policy.
CREATE FUNCTION correlia_storage_fence_policy() RETURNS void LANGUAGE sql AS $$
  SELECT 1 FROM pipeline_disk_sample WHERE singleton=1 FOR UPDATE
$$;

CREATE FUNCTION correlia_storage_settle(p_mode text,p_ticket jsonb DEFAULT NULL)
RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE
  writer_id xid8 := pg_current_xact_id_if_assigned();
  a pipeline_disk_sample;
  retained_delta bigint;
  reserved_delta bigint;
  growth bigint;
  raw_growth bigint;
  threshold numeric;
  use_sample boolean;
  delta record;
BEGIN
  IF p_mode NOT IN ('accept','process','reclaim') THEN
    RAISE EXCEPTION 'invalid storage settlement mode';
  END IF;
  IF p_ticket IS NULL AND NOT EXISTS (
    SELECT 1 FROM pipeline_storage_unsettled WHERE writer=writer_id
  ) THEN RETURN true; END IF;
  SELECT coalesce(sum(new_bytes-old_bytes),0),
    coalesce(sum(new_pending::int-old_pending::int),0)*correlia_completion_allowance(),
    coalesce(sum(greatest(new_bytes-old_bytes,0)),0),
    coalesce(sum(greatest(new_bytes-old_bytes,0)) FILTER (WHERE parent='raw_inbox'),0)
  INTO retained_delta,reserved_delta,growth,raw_growth FROM pipeline_storage_delta WHERE writer=writer_id;

  IF (p_mode='process' AND (raw_growth>0 OR growth > -reserved_delta))
    OR (p_mode='reclaim' AND (growth>0 OR reserved_delta>0)) THEN
    RAISE EXCEPTION USING ERRCODE='CR003',MESSAGE='retained storage settlement exceeded its allowance';
  END IF;

  SELECT * INTO a FROM pipeline_disk_sample WHERE singleton=1 FOR UPDATE;
  use_sample := p_ticket IS NOT NULL AND a.sample_generation=(p_ticket->>0)::bigint;
  IF use_sample THEN
    a.sample_generation := a.sample_generation+1;
    a.sample_baseline := (p_ticket->>1)::numeric;
    a.database_bytes := (p_ticket->>2)::bigint;
    a.sampled_at := (p_ticket->>3)::timestamptz;
  END IF;
  IF p_mode='accept' THEN
    SELECT floor(disk_budget_bytes::numeric*disk_watermark_percent/100) INTO threshold
    FROM pipeline_queue_policy WHERE singleton=1;
    IF threshold IS NOT NULL AND (
      a.retained_bytes::numeric+a.reserved_bytes+retained_delta+reserved_delta>threshold OR
      a.sample_generation=0 OR
      a.database_bytes::numeric+a.materialized_total-a.sample_baseline+a.reserved_bytes+growth+reserved_delta>threshold
    ) THEN RETURN false; END IF;
  END IF;
  -- A refused candidate has not written the sample. Its caller rolls the
  -- candidate back and publishes the still-current ticket once.
  IF use_sample THEN
    UPDATE pipeline_disk_sample SET sample_generation=a.sample_generation,
      sample_baseline=a.sample_baseline,database_bytes=a.database_bytes,
      sampled_at=a.sampled_at WHERE singleton=1;
  END IF;

  -- All work and relation locks precede the account. Child totals can now be
  -- changed in a consistent order, without acquiring any more work locks.
  FOR delta IN SELECT child,parent,sum(new_bytes-old_bytes) AS bytes,
    sum(new_pending::int-old_pending::int)*correlia_completion_allowance() AS reserve
    FROM pipeline_storage_delta WHERE writer=writer_id GROUP BY child,parent ORDER BY child
  LOOP
    UPDATE pipeline_storage_child SET retained_bytes=retained_bytes+delta.bytes,
      reserved_bytes=reserved_bytes+delta.reserve WHERE child=delta.child;
    IF NOT FOUND THEN
      INSERT INTO pipeline_storage_child VALUES (delta.child,delta.parent,delta.bytes,delta.reserve);
    END IF;
    DELETE FROM pipeline_storage_child WHERE child=delta.child AND retained_bytes=0 AND reserved_bytes=0;
  END LOOP;
  IF retained_delta<>0 OR reserved_delta<>0 OR growth<>0 THEN
    UPDATE pipeline_disk_sample SET retained_bytes=a.retained_bytes+retained_delta,
      reserved_bytes=a.reserved_bytes+reserved_delta,materialized_total=a.materialized_total+growth
    WHERE singleton=1;
  END IF;
  DELETE FROM pipeline_storage_delta WHERE writer=writer_id;
  DELETE FROM pipeline_storage_unsettled WHERE writer=writer_id;
  RETURN true;
END;
$$;

CREATE FUNCTION correlia_storage_refresh() RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  ticket text := correlia_storage_measure();
BEGIN
  IF ticket IS NOT NULL THEN PERFORM correlia_storage_settle('reclaim',ticket::jsonb); END IF;
END;
$$;

CREATE FUNCTION correlia_storage_full(p pipeline_queue_policy,a pipeline_disk_sample)
RETURNS boolean LANGUAGE sql IMMUTABLE AS $$
  SELECT p.disk_budget_bytes IS NOT NULL AND (a.sample_generation=0 OR
    greatest(a.retained_bytes::numeric+a.reserved_bytes,
      a.database_bytes::numeric+a.materialized_total-a.sample_baseline+a.reserved_bytes)
      >=floor(p.disk_budget_bytes::numeric*p.disk_watermark_percent/100))
$$;

CREATE OR REPLACE FUNCTION correlia_disk_pressure() RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
  PERFORM correlia_storage_refresh();
  RETURN (SELECT correlia_storage_full(p,a) FROM pipeline_queue_policy p CROSS JOIN pipeline_disk_sample a);
END;
$$;

CREATE FUNCTION correlia_queue_pressure(policy pipeline_queue_policy,pending bigint,incoming integer,
  output_blocked boolean,oldest_pending timestamptz)
RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  IF output_blocked THEN RETURN 'output'; END IF;
  IF pending > policy.pending_max_rows - incoming
    OR oldest_pending <= correlia_now()-make_interval(secs=>policy.pending_max_age_seconds)
  THEN RETURN 'inbox'; END IF;
  RETURN NULL;
END;
$$;

-- Fast precheck: the byte envelope is checked after the entire candidate is
-- staged. Pending age remains a clock read after taking the counter lock.
CREATE OR REPLACE FUNCTION correlia_reserve_raw(incoming integer) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  pending bigint;
BEGIN
  LOCK TABLE ONLY raw_inbox IN ROW EXCLUSIVE MODE;
  SELECT pending_rows INTO pending FROM pipeline_pending WHERE singleton=1 FOR UPDATE;
  RETURN (SELECT correlia_queue_pressure(p,pending,incoming,
    EXISTS (SELECT 1 FROM pipeline_output_capacity WHERE overflow_policy='block_ingest' AND (
      used_rows>=max_rows OR used_bytes>=max_payload_bytes
      OR demand_rows>max_rows-used_rows OR demand_bytes>max_payload_bytes-used_bytes)),
    (SELECT coalesce(queued_at,observed_at) FROM raw_inbox WHERE status='pending'
      ORDER BY coalesce(queued_at,observed_at) LIMIT 1))
  FROM pipeline_queue_policy p WHERE singleton=1);
END;
$$;
DROP FUNCTION correlia_sample_database(bigint);
DROP FUNCTION correlia_queue_pressure(pipeline_queue_policy,bigint,integer,boolean,timestamptz,bigint);
DROP FUNCTION correlia_disk_over_watermark(bigint,integer,bigint);

-- Reclaim under the existing retention locks. Expiry does not release a
-- retained body or copy; only the DELETE paths create byte deltas.
ALTER FUNCTION correlia_maintain(text,timestamptz,integer) RENAME TO correlia_maintain_unsettled;
CREATE FUNCTION correlia_maintain(p_lane text,p_now timestamptz,p_cap integer DEFAULT 500)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
  affected integer := correlia_maintain_unsettled(p_lane,p_now,p_cap);
BEGIN
  PERFORM correlia_storage_settle('reclaim');
  RETURN affected;
END;
$$;

CREATE FUNCTION correlia_storage_forget(p_parent text,p_child oid DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  retained bigint;
  reserved bigint;
  writer_id xid8 := pg_current_xact_id_if_assigned();
BEGIN
  PERFORM 1 FROM pipeline_disk_sample WHERE singleton=1 FOR UPDATE;
  WITH removed AS (
    DELETE FROM pipeline_storage_child WHERE parent=p_parent AND (p_child IS NULL OR child=p_child)
    RETURNING retained_bytes,reserved_bytes
  ) SELECT coalesce(sum(retained_bytes),0),coalesce(sum(reserved_bytes),0)
    INTO retained,reserved FROM removed;
  IF retained<>0 OR reserved<>0 THEN
    UPDATE pipeline_disk_sample SET retained_bytes=retained_bytes-retained,
      reserved_bytes=reserved_bytes-reserved WHERE singleton=1;
  END IF;
  DELETE FROM pipeline_storage_delta WHERE writer=writer_id AND parent=p_parent
    AND (p_child IS NULL OR child=p_child);
  IF NOT EXISTS (SELECT 1 FROM pipeline_storage_delta WHERE writer=writer_id) THEN
    DELETE FROM pipeline_storage_unsettled WHERE writer=writer_id;
  END IF;
END;
$$;

CREATE FUNCTION correlia_storage_truncate_fence() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  name text := 'correlia.storage_truncate_' || TG_ARGV[0];
BEGIN
  IF TG_TABLE_NAME=TG_ARGV[0] THEN
    PERFORM set_config(name,'on',true);
  ELSIF current_setting(name,true) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION USING ERRCODE='0A000',MESSAGE='truncate retained storage through the parent table';
  END IF;
  RETURN NULL;
END;
$$;
CREATE FUNCTION correlia_storage_truncate() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  PERFORM correlia_storage_forget(TG_TABLE_NAME);
  IF TG_TABLE_NAME<>'outbox' THEN
    PERFORM set_config('correlia.storage_truncate_' || TG_TABLE_NAME,'off',true);
  END IF;
  RETURN NULL;
END;
$$;

ALTER FUNCTION correlia_install_partition_guards(text,text) RENAME TO correlia_install_queue_partition_guards;
CREATE FUNCTION correlia_install_partition_guards(p_parent text,p_child text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM correlia_install_queue_partition_guards(p_parent,p_child);
  -- The existing outbox row count already refuses nonempty child truncation.
  IF p_parent<>'outbox' THEN
    EXECUTE format('CREATE TRIGGER storage_truncate_fence BEFORE TRUNCATE ON %I
      FOR EACH STATEMENT EXECUTE FUNCTION correlia_storage_truncate_fence(%L)',p_child,p_parent);
  END IF;
END;
$$;
DO $$
DECLARE
  part record;
  p text;
BEGIN
  FOREACH p IN ARRAY ARRAY['raw_inbox','events','outbox'] LOOP
    IF p<>'outbox' THEN
      EXECUTE format('CREATE TRIGGER storage_truncate_fence BEFORE TRUNCATE ON %I
        FOR EACH STATEMENT EXECUTE FUNCTION correlia_storage_truncate_fence(%L)',p,p);
      FOR part IN SELECT inhrelid::regclass AS child FROM pg_inherits WHERE inhparent=to_regclass(p) LOOP
        EXECUTE format('CREATE TRIGGER storage_truncate_fence BEFORE TRUNCATE ON %s
          FOR EACH STATEMENT EXECUTE FUNCTION correlia_storage_truncate_fence(%L)',part.child,p);
      END LOOP;
    END IF;
    EXECUTE format('CREATE TRIGGER zz_storage_truncate AFTER TRUNCATE ON %I
      FOR EACH STATEMENT EXECUTE FUNCTION correlia_storage_truncate()',p);
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION correlia_drop_old_partition(p_parent text,p_child text,p_attempt bigint,p_now timestamptz)
RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE
  part pipeline_partition_range;
  days integer;
  blocked boolean;
  child_oid oid;
BEGIN
  IF p_parent NOT IN ('raw_inbox','events','outbox')
    OR NOT pg_try_advisory_xact_lock(1129271900) THEN RETURN NULL; END IF;
  -- The reservation can be read before waiting for a writer. Do not allow
  -- an isolation level that would keep that old snapshot for the proof.
  IF current_setting('transaction_isolation')<>'read committed' THEN
    RAISE EXCEPTION USING ERRCODE='25000', MESSAGE='partition drop requires READ COMMITTED';
  END IF;
  SELECT * INTO part FROM pipeline_partition_range
  WHERE parent_name=p_parent AND child_name=p_child AND drop_attempt_id=p_attempt;
  IF NOT FOUND THEN RETURN NULL; END IF;
  EXECUTE format('LOCK TABLE ONLY %I, ONLY %I IN ACCESS EXCLUSIVE MODE',p_parent,part.child_name);
  -- Publication may extend the window while DDL is blocked. Share-lock
  -- the current policy now, without waiting on a publisher holding it.
  SELECT CASE p_parent WHEN 'events' THEN event_retention_days
    WHEN 'outbox' THEN outbox_retention_days ELSE raw_retention_days END INTO days
  FROM pipeline_queue_policy WHERE singleton=1 FOR SHARE NOWAIT;
  IF part.end_day::timestamp AT TIME ZONE 'UTC' > correlia_retention_cutoff(p_now,days)
    OR NOT EXISTS (SELECT 1 FROM pg_inherits h
      WHERE h.inhrelid=to_regclass(part.child_name) AND h.inhparent=to_regclass(p_parent))
  THEN RETURN false; END IF;
  IF p_parent='events' THEN
    SELECT EXISTS (SELECT 1 FROM pipeline_event_reference
      WHERE observed_at>=part.first_day::timestamp AT TIME ZONE 'UTC'
        AND observed_at<part.end_day::timestamp AT TIME ZONE 'UTC') INTO blocked;
  ELSIF p_parent='raw_inbox' THEN
    SELECT EXISTS (SELECT 1 FROM icinga2_raw_origin
      WHERE raw_observed_at>=part.first_day::timestamp AT TIME ZONE 'UTC'
        AND raw_observed_at<part.end_day::timestamp AT TIME ZONE 'UTC') INTO blocked;
    IF NOT blocked THEN
      EXECUTE format('SELECT EXISTS (SELECT 1 FROM %I WHERE status NOT IN (''done'',''discarded''))',
        part.child_name) INTO blocked;
    END IF;
  ELSE
    SELECT EXISTS (SELECT 1 FROM pipeline_outbox_partition_count WHERE child_name=p_child)
    INTO blocked;
  END IF;
  IF blocked THEN RETURN false; END IF;
  child_oid := to_regclass(part.child_name)::oid;
  EXECUTE format('DROP TABLE %I',part.child_name);
  DELETE FROM pipeline_partition_range WHERE child_name=part.child_name;
  PERFORM correlia_storage_forget(p_parent,child_oid);
  RETURN true;
END;
$$;
