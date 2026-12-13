SELECT pg_advisory_xact_lock(1129271884);

CREATE OR REPLACE FUNCTION correlia_require_publisher_version() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF coalesce(nullif(current_setting('correlia.publisher_version',true),''),'0')::integer < 6 THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='outdated configuration publisher';
  END IF;
  RETURN NEW;
END;
$$;

-- A pre-upgrade worker must not finish, delete or reschedule accepted work.
CREATE FUNCTION correlia_require_processor() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF current_setting('correlia.processor_version',true) IS DISTINCT FROM '1' THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='outdated pipeline processor';
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER raw_processor_fence BEFORE UPDATE OR DELETE ON raw_inbox
  FOR EACH ROW WHEN (OLD.status='pending') EXECUTE FUNCTION correlia_require_processor();

CREATE TABLE incident_notification_intents (
  incident_id bigint NOT NULL REFERENCES incidents(id),
  kind text NOT NULL CHECK (kind='threshold_crossed'),
  version bigint NOT NULL CHECK (version>0),
  cause_event_id uuid NOT NULL,
  created_at timestamptz NOT NULL,
  PRIMARY KEY (incident_id,kind)
);
ALTER TABLE outbox ADD COLUMN message_id uuid;
ALTER TABLE pipeline_output_capacity ADD COLUMN incident_pinned_rows bigint NOT NULL DEFAULT 0
  CHECK (incident_pinned_rows>=0);

-- A pending row deferred by the wide turn holds only later claims from
-- its own source. Its existing row lock or query lease protects the retry.
ALTER TABLE raw_inbox ADD COLUMN wide_deferred boolean NOT NULL DEFAULT false;
CREATE INDEX raw_wide_deferred_idx ON raw_inbox (source_id,observed_at,raw_id)
  WHERE status='pending' AND wide_deferred;

-- Lock before any group bucket. No durable holder survives a rollback.
CREATE TABLE pipeline_wide_turn (
  singleton integer PRIMARY KEY CHECK (singleton=1),
  resume_at timestamptz NOT NULL DEFAULT '-infinity'
);
INSERT INTO pipeline_wide_turn(singleton) VALUES (1);

-- A clock step backwards must not freeze the turn.
CREATE FUNCTION correlia_wide_gap(resume_at timestamptz, instant timestamptz)
RETURNS boolean LANGUAGE sql IMMUTABLE AS $$
  SELECT resume_at > instant AND resume_at <= instant + interval '1 second'
$$;

-- The namespace is separate from all single-bigint advisory locks.
CREATE FUNCTION correlia_lock_groups(namespace integer, buckets int[]) RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE
  bucket integer;
  started timestamptz;
  waited interval := interval '0 seconds';
BEGIN
  FOR bucket IN SELECT DISTINCT b FROM unnest(buckets) b ORDER BY b LOOP
    IF NOT pg_try_advisory_xact_lock(namespace,bucket) THEN
      started := clock_timestamp();
      PERFORM pg_advisory_xact_lock(namespace,bucket);
      waited := waited + greatest(clock_timestamp() - started,interval '0 seconds');
    END IF;
  END LOOP;
  RETURN (extract(epoch FROM waited)*1000000)::bigint;
END;
$$;

-- A page takes one fingerprint at a time: an insert for a higher key must
-- never run ahead of the lock of a lower key. Null status means lock only.
CREATE FUNCTION correlia_lock_alerts(requested json, probe boolean)
RETURNS TABLE (item alerts, created boolean)
LANGUAGE plpgsql AS $$
DECLARE
  input alerts;
BEGIN
  FOR input IN SELECT * FROM json_populate_recordset(NULL::alerts, requested)
      ORDER BY fingerprint COLLATE "C" LOOP
    LOOP
      created := false;
      IF input.status IS NOT NULL THEN
        INSERT INTO alerts (tenant, fingerprint, status, severity, summary, "sourceInstance",
          "firingSince", "generatorUrl", "fenceEffectiveSeconds", "fenceEffectiveNanos",
          "fenceObservedSeconds", "fenceObservedNanos", "fenceEventId", "lastObservedAt",
          version, "createdAt", "updatedAt")
        VALUES (input.tenant, input.fingerprint, input.status, input.severity, input.summary,
          input."sourceInstance", input."firingSince", input."generatorUrl",
          input."fenceEffectiveSeconds", input."fenceEffectiveNanos", input."fenceObservedSeconds",
          input."fenceObservedNanos", input."fenceEventId", input."lastObservedAt",
          1, input."updatedAt", input."updatedAt")
        ON CONFLICT (tenant, fingerprint) DO NOTHING RETURNING * INTO item;
        IF FOUND THEN
          created := true;
          RETURN NEXT;
          EXIT;
        END IF;
      END IF;
      IF probe THEN
        SELECT * INTO item FROM alerts a WHERE a.tenant=input.tenant AND a.fingerprint=input.fingerprint FOR UPDATE NOWAIT;
      ELSE
        SELECT * INTO item FROM alerts a WHERE a.tenant=input.tenant AND a.fingerprint=input.fingerprint FOR UPDATE;
      END IF;
      IF FOUND THEN
        RETURN NEXT;
        EXIT;
      END IF;
      -- A tombstone may have been swept between the conflict and the read.
      EXIT WHEN input.status IS NULL;
    END LOOP;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION correlia_raw_pin_routes(p_snapshot text, p_source uuid)
RETURNS TABLE (output_id uuid)
LANGUAGE sql STABLE AS $$
  WITH enabled AS MATERIALIZED (
    SELECT doc, source
    FROM ingest_config_snapshot s
    CROSS JOIN LATERAL (SELECT correlia_queue_snapshot(s."publicJson") AS doc) d
    CROSS JOIN LATERAL jsonb_array_elements(doc->'sources') source
    WHERE s."snapshotId"=p_snapshot AND source->>'id'=p_source::text
      AND source->'enabled'='true'::jsonb
  )
  SELECT route::uuid FROM enabled
  CROSS JOIN LATERAL jsonb_array_elements_text(source->'output_ids') route
  UNION
  SELECT (action->>'output_id')::uuid FROM enabled
  CROSS JOIN LATERAL jsonb_array_elements(doc->'matcher'->'rules') rule
  CROSS JOIN LATERAL jsonb_array_elements(rule->'actions') action
  WHERE action->>'type'='route'
  UNION
  SELECT subscriber.id::uuid FROM ingest_config_snapshot s
  CROSS JOIN LATERAL jsonb_array_elements_text(
    correlia_queue_snapshot(s."publicJson")->'incident_output_ids') subscriber(id)
  WHERE s."snapshotId"=p_snapshot
$$;

CREATE OR REPLACE FUNCTION correlia_adjust_raw_pin(p_snapshot text, p_source uuid, delta int)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  lane uuid;
  subscribers jsonb;
  c record;
BEGIN
  SELECT correlia_queue_snapshot("publicJson")->'incident_output_ids' INTO subscribers
  FROM ingest_config_snapshot WHERE "snapshotId"=p_snapshot;
  FOR lane IN SELECT output_id FROM correlia_raw_pin_routes(p_snapshot,p_source) ORDER BY output_id
  LOOP
    INSERT INTO pipeline_output_capacity (output_id) VALUES (lane) ON CONFLICT DO NOTHING;
    UPDATE pipeline_output_capacity SET pinned_rows=pinned_rows+delta,
      incident_pinned_rows=incident_pinned_rows+CASE WHEN subscribers ? lane::text THEN delta ELSE 0 END
    WHERE output_id=lane;
  END LOOP;
  FOR c IN SELECT * FROM correlia_pin_commitments(p_snapshot,p_source) ORDER BY reference,commitment,kind
  LOOP
    PERFORM correlia_adjust_commitment(c.reference,c.commitment,c.kind,delta,0);
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION correlia_reset_queue_accounting() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_TABLE_NAME='raw_inbox' THEN
    TRUNCATE pipeline_output_demand;
    UPDATE pipeline_output_capacity SET pinned_rows=0,incident_pinned_rows=0,demand_rows=0,demand_bytes=0
    WHERE pinned_rows<>0 OR demand_rows<>0 OR demand_bytes<>0;
    UPDATE pipeline_output_commitment SET pinned_count=0 WHERE pinned_count<>0;
    UPDATE pipeline_pending SET pending_rows=0 WHERE singleton=1;
    PERFORM set_config('correlia.raw_parent_truncate','off',true);
  ELSE
    UPDATE pipeline_output_capacity SET used_rows=0,used_bytes=0,live_rows=0
    WHERE used_rows<>0 OR live_rows<>0;
    UPDATE pipeline_output_commitment SET live_count=0 WHERE live_count<>0;
    TRUNCATE pipeline_event_reference,pipeline_outbox_partition_count,pipeline_legacy_delivery_terminal;
  END IF;
  DELETE FROM pipeline_output_commitment WHERE pinned_count=0 AND live_count=0;
  RETURN NULL;
END;
$$;

-- Only insertion moves to statement-level accounting. Keep the existing
-- transition and reclamation logic, including immutable IDs and truncate guards.
DROP TRIGGER outbox_row_inventory ON outbox;
DROP TRIGGER outbox_queue_accounting ON outbox;
CREATE TRIGGER outbox_row_inventory AFTER DELETE ON outbox
  FOR EACH ROW EXECUTE FUNCTION correlia_account_outbox_partition();
CREATE TRIGGER outbox_queue_accounting AFTER UPDATE OR DELETE ON outbox
  FOR EACH ROW EXECUTE FUNCTION correlia_account_outbox();

CREATE FUNCTION correlia_account_inserted_deliveries() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO pipeline_output_capacity(output_id,used_rows,live_rows,used_bytes)
  SELECT output_id,count(*),count(*) FILTER(WHERE status IN ('queued','delivering')),
         sum(octet_length(payload))
  FROM inserted WHERE status IN ('queued','delivering','dead') GROUP BY output_id ORDER BY output_id
  ON CONFLICT(output_id) DO UPDATE SET
    used_rows=pipeline_output_capacity.used_rows+excluded.used_rows,
    live_rows=pipeline_output_capacity.live_rows+excluded.live_rows,
    used_bytes=pipeline_output_capacity.used_bytes+excluded.used_bytes;

  INSERT INTO pipeline_event_reference(observed_at,event_id,disposition,protected_count)
  SELECT event_observed_at,event_id,event_disposition,count(*)
  FROM inserted WHERE status IN ('queued','delivering','dead') GROUP BY 1,2,3 ORDER BY 1,2,3
  ON CONFLICT(observed_at,event_id,disposition) DO UPDATE SET
    protected_count=pipeline_event_reference.protected_count+excluded.protected_count;

  WITH definitions AS MATERIALIZED (
    SELECT config_snapshot_id,output_id,output_kind,signing_key_ref,signing_key_commitment,count(*) AS n
    FROM inserted WHERE status IN ('queued','delivering') GROUP BY 1,2,3,4,5
  ), resolved AS MATERIALIZED (
    SELECT c.*,d.n FROM definitions d CROSS JOIN LATERAL correlia_intent_commitments(
      d.config_snapshot_id,d.output_id,d.output_kind,d.signing_key_ref,d.signing_key_commitment) c
  )
  INSERT INTO pipeline_output_commitment(reference,commitment,kind,live_count)
  SELECT reference,commitment,kind,sum(n) FROM resolved GROUP BY 1,2,3 ORDER BY 1,2,3
  ON CONFLICT(reference,commitment,kind) DO UPDATE SET
    live_count=pipeline_output_commitment.live_count+excluded.live_count;

  -- A transition relation has no tableoid. Resolve each physical child once
  -- through the composite primary key, including historical/default children.
  INSERT INTO pipeline_outbox_partition_count(child_name,output_id,stored_rows)
  SELECT c.relname,i.output_id,count(*) FROM inserted i
  JOIN outbox o USING (created_at,delivery_id) JOIN pg_class c ON c.oid=o.tableoid
  WHERE o.created_at IN (SELECT DISTINCT created_at FROM inserted)
  GROUP BY 1,2 ORDER BY 1,2
  ON CONFLICT(child_name,output_id) DO UPDATE SET
    stored_rows=pipeline_outbox_partition_count.stored_rows+excluded.stored_rows;
  RETURN NULL;
END;
$$;

CREATE FUNCTION correlia_install_insert_accounting(target regclass) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE format('CREATE TRIGGER outbox_batch_insert AFTER INSERT ON %s
    REFERENCING NEW TABLE AS inserted FOR EACH STATEMENT
    EXECUTE FUNCTION correlia_account_inserted_deliveries()',target);
END;
$$;
DO $$
BEGIN
  PERFORM correlia_install_insert_accounting(relid) FROM pg_partition_tree('outbox');
END;
$$;
ALTER FUNCTION correlia_install_partition_guards(text,text) RENAME TO correlia_install_storage_guards;
CREATE FUNCTION correlia_install_partition_guards(p_parent text,p_child text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM correlia_install_storage_guards(p_parent,p_child);
  IF p_parent='outbox' THEN PERFORM correlia_install_insert_accounting(p_child::regclass); END IF;
END;
$$;
