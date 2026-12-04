-- One wall clock for the pipeline and its leased Icinga2 consumer.
CREATE FUNCTION correlia_now() RETURNS timestamptz LANGUAGE sql VOLATILE
RETURN pg_catalog.clock_timestamp();

CREATE OR REPLACE FUNCTION icinga2_finalize_sync(wanted uuid, allow_stall boolean)
RETURNS text LANGUAGE sql AS $$
  WITH held AS MATERIALIZED (
    SELECT * FROM icinga2_sync_progress WHERE sync_id=wanted FOR UPDATE
  ), decided AS (
    SELECT held.*, CASE
      WHEN phase IN ('complete','failed') THEN phase
      WHEN rows_failed>0 OR read_problem IS NOT NULL THEN 'failed'
      WHEN read_end_at IS NOT NULL AND rows_done=rows_admitted THEN 'complete'
      WHEN phase='stalled' OR (allow_stall AND
        read_end_at<=correlia_now()-interval '15 minutes') THEN 'stalled'
      WHEN read_end_at IS NOT NULL THEN 'applying'
      ELSE 'reading' END AS next_phase
    FROM held
  )
  UPDATE icinga2_sync_progress AS p SET
    phase=d.next_phase,
    reason=CASE d.next_phase WHEN 'failed' THEN coalesce(d.read_problem,'row_failed')
      WHEN 'stalled' THEN 'applying_timeout' ELSE NULL END,
    ended_at=CASE WHEN d.next_phase IN ('complete','failed') THEN correlia_now()
      ELSE d.ended_at END
  FROM decided d WHERE p.sync_id=d.sync_id AND d.phase<>d.next_phase
  RETURNING p.phase
$$;

CREATE OR REPLACE FUNCTION correlia_publish_queue_policy(doc jsonb) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
  policy jsonb := doc->'pipeline_operations';
  lane record;
  budget jsonb;
  capacity pipeline_output_capacity;
  was_active boolean;
  was_blocking boolean;
  newly_enforcing boolean;
  previous_max_rows integer;
  previous_max_bytes bigint;
BEGIN
  UPDATE pipeline_queue_policy SET
    pending_max_rows=coalesce((policy->>'pending_max_rows')::int,50000),
    pending_max_age_seconds=coalesce((policy->>'pending_max_age_seconds')::int,30),
    disk_budget_bytes=(policy->>'disk_budget_bytes')::bigint,
    disk_watermark_percent=coalesce((policy->>'disk_watermark_percent')::int,85),
    raw_retention_days=coalesce((policy->>'raw_retention_days')::int,30),
    event_retention_days=coalesce((policy->>'event_retention_days')::int,90),
    outbox_retention_days=coalesce((policy->>'outbox_retention_days')::int,7),
    dead_letter_retention_days=coalesce((policy->>'dead_letter_retention_days')::int,14)
  WHERE singleton=1;
  FOR lane IN
    SELECT id, bool_or(will_be_active) AS enabled FROM (
      SELECT (value->>'id')::uuid AS id, true AS will_be_active
      FROM jsonb_array_elements(doc->'outputs')
      UNION ALL SELECT output_id,false FROM pipeline_output_capacity WHERE active
    ) ids GROUP BY id ORDER BY id
  LOOP
    IF lane.enabled THEN
      budget := policy->'output_budgets'->(lane.id::text);
      SELECT active,overflow_policy='block_ingest' AND (
        used_rows>=max_rows OR used_bytes>=max_payload_bytes
        OR demand_rows>max_rows-used_rows OR demand_bytes>max_payload_bytes-used_bytes
      ), max_rows,max_payload_bytes INTO was_active,was_blocking,previous_max_rows,previous_max_bytes
      FROM pipeline_output_capacity WHERE output_id=lane.id FOR UPDATE;
      INSERT INTO pipeline_output_capacity
        (output_id,active,max_rows,max_payload_bytes,overflow_policy)
      VALUES (lane.id,true,coalesce((budget->>'max_rows')::int,500000),
        coalesce((budget->>'max_payload_bytes')::bigint,1073741824),
        coalesce(budget->>'overflow_policy','discard_new'))
      ON CONFLICT (output_id) DO UPDATE SET active=true,
        max_rows=excluded.max_rows,max_payload_bytes=excluded.max_payload_bytes,
        overflow_policy=excluded.overflow_policy RETURNING * INTO capacity;
      -- Cutover can seed a saturated lane before its first active budget.
      newly_enforcing := was_active IS DISTINCT FROM true
        OR (capacity.overflow_policy='block_ingest' AND was_blocking IS DISTINCT FROM true);
      IF capacity.overflow_activity_id IS NULL
        AND (
          (capacity.used_rows>=capacity.max_rows
            AND (newly_enforcing OR capacity.max_rows<previous_max_rows))
          OR (capacity.used_bytes>=capacity.max_payload_bytes
            AND (newly_enforcing OR capacity.max_payload_bytes<previous_max_bytes))
        )
      THEN
        PERFORM correlia_mark_overflow(lane.id,'saturated',0,correlia_now());
      END IF;
    ELSE
      UPDATE pipeline_output_capacity SET active=false WHERE output_id=lane.id;
    END IF;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION correlia_sample_database(budget bigint)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
  sample pipeline_disk_sample;
BEGIN
  IF budget IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO sample FROM pipeline_disk_sample WHERE singleton=1;
  IF sample.sampled_at <= correlia_now()-interval '1 second' THEN
    SELECT * INTO sample FROM pipeline_disk_sample WHERE singleton=1 FOR UPDATE;
    IF sample.sampled_at <= correlia_now()-interval '1 second' THEN
      UPDATE pipeline_disk_sample SET database_bytes=pg_database_size(current_database()),
        sampled_at=correlia_now() WHERE singleton=1 RETURNING * INTO sample;
    END IF;
  END IF;
  RETURN sample.database_bytes;
END;
$$;

CREATE OR REPLACE FUNCTION correlia_queue_pressure(policy pipeline_queue_policy,pending bigint,incoming integer,
  output_blocked boolean,oldest_pending timestamptz,database_bytes bigint)
RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  IF correlia_disk_over_watermark(policy.disk_budget_bytes,policy.disk_watermark_percent,database_bytes) THEN
    RETURN 'storage';
  END IF;
  IF output_blocked THEN RETURN 'output'; END IF;
  IF pending > policy.pending_max_rows - incoming
    OR oldest_pending <= correlia_now()-make_interval(secs=>policy.pending_max_age_seconds)
  THEN RETURN 'inbox'; END IF;
  RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION correlia_stamp_delivery_terminal() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.status NOT IN ('dead','delivered','discarded') THEN
    NEW.terminal_at := NULL;
  ELSIF TG_OP='UPDATE' AND OLD.status IS DISTINCT FROM NEW.status THEN
    IF NEW.terminal_at IS NULL OR NEW.terminal_at IS NOT DISTINCT FROM OLD.terminal_at THEN
      NEW.terminal_at := correlia_now();
    END IF;
  ELSIF TG_OP='INSERT' THEN
    NEW.terminal_at := coalesce(NEW.terminal_at,correlia_now());
  END IF;
  RETURN NEW;
END;
$$;
