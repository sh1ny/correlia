-- Stop all writers, relays and maintenance before changing the delivery origin.
SELECT pg_advisory_xact_lock(1129271884);

ALTER TABLE incidents
  ADD COLUMN merged_into_id bigint REFERENCES incidents(id),
  ADD COLUMN split_from_id bigint REFERENCES incidents(id),
  DROP CONSTRAINT incidents_admission_end_check,
  ADD CHECK (admission_end IN ('cap','close','split')),
  ADD CHECK (merged_into_id IS NULL OR (merged_into_id<>id AND status='closed')),
  ADD CHECK (split_from_id IS NULL OR (split_from_id<>id AND NOT admission_open));
DROP INDEX incidents_group_latest_idx;
CREATE INDEX incidents_group_latest_idx ON incidents(tenant,rule_id,group_digest,id DESC)
  WHERE split_from_id IS NULL;

ALTER TABLE incident_links
  DROP CONSTRAINT incident_links_reason_check,
  ADD CHECK (reason IN ('cap','closed','resolved','manual','merge','split'));
-- Fail the migration instead of dropping a historical link if both directions exist.
CREATE UNIQUE INDEX incident_links_pair_idx ON incident_links
  (least(predecessor_id,successor_id),greatest(predecessor_id,successor_id));
ALTER TABLE activity ADD COLUMN related_incident_id bigint CHECK (related_incident_id>0);

CREATE TABLE incident_notes (
  incident_id bigint NOT NULL REFERENCES incidents(id),
  note_version bigint NOT NULL CHECK (note_version>0),
  actor_ref text NOT NULL CHECK (actor_ref<>''),
  created_at timestamptz NOT NULL,
  body text NOT NULL CHECK (octet_length(body) BETWEEN 1 AND 4096),
  PRIMARY KEY (incident_id,note_version)
);

CREATE TABLE incident_operator_requests (
  actor_ref text NOT NULL CHECK (actor_ref<>''),
  request_id uuid NOT NULL CHECK (request_id<>'00000000-0000-0000-0000-000000000000'),
  request_hash bytea NOT NULL CHECK (octet_length(request_hash)=32),
  created_at timestamptz NOT NULL,
  deadline timestamptz NOT NULL,
  result jsonb CHECK (jsonb_typeof(result)='object'),
  PRIMARY KEY (actor_ref,request_id)
);

-- NEW is the reservation. At commit the row must hold its final result, and
-- the database must still admit the commit even if the client stopped running.
CREATE FUNCTION correlia_check_incident_receipt() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM incident_operator_requests
    WHERE (actor_ref,request_id)=(NEW.actor_ref,NEW.request_id) AND result IS NOT NULL) THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='incomplete incident operator receipt';
  END IF;
  IF clock_timestamp()>=NEW.deadline THEN
    RAISE EXCEPTION USING ERRCODE='57014', MESSAGE='incident operator deadline';
  END IF;
  RETURN NULL;
END;
$$;
CREATE CONSTRAINT TRIGGER incident_operator_receipt_commit
  AFTER INSERT ON incident_operator_requests DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION correlia_check_incident_receipt();

-- Origin IDs are historical references, not retention pins on the activity ledger.
ALTER TABLE incident_notification_intents
  ALTER COLUMN cause_event_id DROP NOT NULL,
  ADD COLUMN operator_activity_id bigint CHECK (operator_activity_id>0),
  ADD CHECK (num_nonnulls(cause_event_id,operator_activity_id)=1);
ALTER TABLE outbox
  ALTER COLUMN event_observed_at DROP NOT NULL,
  ALTER COLUMN event_id DROP NOT NULL,
  ALTER COLUMN event_disposition DROP NOT NULL,
  ADD COLUMN operator_activity_id bigint CHECK (operator_activity_id>0),
  ADD CHECK ((operator_activity_id IS NULL AND num_nonnulls(event_observed_at,event_id,event_disposition)=3)
    OR (operator_activity_id IS NOT NULL AND message_id IS NOT NULL
      AND num_nonnulls(event_observed_at,event_id,event_disposition)=0));

CREATE OR REPLACE FUNCTION correlia_account_inserted_deliveries() RETURNS trigger LANGUAGE plpgsql AS $$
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
  FROM inserted WHERE event_id IS NOT NULL AND status IN ('queued','delivering','dead') GROUP BY 1,2,3 ORDER BY 1,2,3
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

CREATE OR REPLACE FUNCTION correlia_account_outbox() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  old_used boolean := TG_OP <> 'INSERT' AND OLD.status IN ('queued','delivering','dead');
  new_used boolean := TG_OP <> 'DELETE' AND NEW.status IN ('queued','delivering','dead');
  old_live boolean := TG_OP <> 'INSERT' AND OLD.status IN ('queued','delivering');
  new_live boolean := TG_OP <> 'DELETE' AND NEW.status IN ('queued','delivering');
  used_delta integer := new_used::int-old_used::int;
  live_delta integer := new_live::int-old_live::int;
  byte_delta bigint;
  intent outbox;
  c record;
BEGIN
  IF used_delta=0 AND live_delta=0 AND NOT old_used THEN RETURN NULL; END IF;
  byte_delta := CASE WHEN new_used THEN octet_length(NEW.payload)::bigint ELSE 0 END
              - CASE WHEN old_used THEN octet_length(OLD.payload)::bigint ELSE 0 END;
  IF used_delta=0 AND live_delta=0 AND byte_delta=0 THEN RETURN NULL; END IF;
  intent := CASE WHEN TG_OP='DELETE' THEN OLD ELSE NEW END;
  IF TG_OP='INSERT' THEN
    INSERT INTO pipeline_output_capacity (output_id) VALUES (intent.output_id) ON CONFLICT DO NOTHING;
  END IF;
  UPDATE pipeline_output_capacity
  SET used_rows=used_rows+used_delta,used_bytes=used_bytes+byte_delta,live_rows=live_rows+live_delta
  WHERE output_id=intent.output_id;
  -- Operator copies have no event to protect.
  IF intent.event_id IS NOT NULL AND used_delta > 0 THEN
    INSERT INTO pipeline_event_reference VALUES
      (intent.event_observed_at,intent.event_id,intent.event_disposition,1)
    ON CONFLICT (observed_at,event_id,disposition) DO UPDATE
      SET protected_count=pipeline_event_reference.protected_count+1;
  ELSIF intent.event_id IS NOT NULL AND used_delta < 0 THEN
    UPDATE pipeline_event_reference SET protected_count=protected_count-1
    WHERE observed_at=intent.event_observed_at AND event_id=intent.event_id
      AND disposition=intent.event_disposition;
    DELETE FROM pipeline_event_reference
    WHERE observed_at=intent.event_observed_at AND event_id=intent.event_id
      AND disposition=intent.event_disposition AND protected_count=0;
  END IF;
  IF live_delta <> 0 THEN
    FOR c IN SELECT * FROM correlia_intent_commitments(intent.config_snapshot_id,
      intent.output_id,intent.output_kind,intent.signing_key_ref,intent.signing_key_commitment)
      ORDER BY reference,commitment,kind
    LOOP
      PERFORM correlia_adjust_commitment(c.reference,c.commitment,c.kind,0,live_delta);
    END LOOP;
  END IF;
  RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION correlia_expire_dead_letters(p_now timestamptz,p_cutoff timestamptz,p_cap integer)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
  cursor_row pipeline_retention_cursor;
  occurrences bigint[];
  locked_occurrences bigint[];
  expired integer := 0;
  deliveries integer;
BEGIN
  SELECT * INTO cursor_row FROM pipeline_retention_cursor WHERE lane='expiry';
  WITH page AS MATERIALIZED (
    SELECT failed_at,occurrence_id FROM pipeline_dead_letter WHERE failed_at<=p_cutoff
      AND (failed_at,occurrence_id)>(
        coalesce(cursor_row.last_time,'-infinity'),coalesce(cursor_row.last_serial,0))
    ORDER BY failed_at,occurrence_id LIMIT p_cap
  ), advanced AS (
    INSERT INTO pipeline_retention_cursor (lane,last_time,last_id,last_disposition,last_serial)
    SELECT 'expiry',coalesce(tail.failed_at,'-infinity'),'00000000-0000-0000-0000-000000000000','',
      coalesce(tail.occurrence_id,0)
    FROM (VALUES (1)) seed LEFT JOIN (SELECT * FROM page OFFSET p_cap-1) tail ON true
    ON CONFLICT (lane) DO UPDATE SET
      (last_time,last_serial)=(excluded.last_time,excluded.last_serial)
  )
  SELECT array_agg(occurrence_id) INTO occurrences FROM page;
  IF occurrences IS NULL THEN RETURN 0; END IF;

  SELECT array_agg(h.occurrence_id) INTO locked_occurrences FROM (
    SELECT f.occurrence_id FROM pipeline_dead_letter f JOIN raw_inbox r
      ON (r.observed_at,r.raw_id)=(f.work_at,f.work_id)
    WHERE f.occurrence_id=ANY(occurrences) AND f.kind='raw' AND r.status='failed'
    ORDER BY r.observed_at,r.raw_id FOR UPDATE OF r SKIP LOCKED
  ) h;
  -- Re-read the directory after the work lock: the same work key can fail
  -- again with a different occurrence between selection and acquisition.
  UPDATE raw_inbox r SET status='discarded',next_attempt_at=NULL FROM pipeline_dead_letter f
  WHERE f.kind='raw' AND f.occurrence_id=ANY(locked_occurrences)
    AND (r.observed_at,r.raw_id)=(f.work_at,f.work_id) AND r.status='failed';
  GET DIAGNOSTICS expired=ROW_COUNT;

  SELECT array_agg(h.occurrence_id) INTO locked_occurrences FROM (
    SELECT f.occurrence_id FROM pipeline_dead_letter f JOIN outbox o
      ON (o.created_at,o.delivery_id)=(f.work_at,f.work_id)
    WHERE f.occurrence_id=ANY(occurrences) AND f.kind='delivery' AND o.status='dead'
    ORDER BY o.created_at,o.delivery_id FOR UPDATE OF o SKIP LOCKED
  ) h;
  WITH held AS MATERIALIZED (
    SELECT o.created_at,o.delivery_id,o.output_id,o.event_observed_at,o.event_id,o.event_disposition,
      o.operator_activity_id
    FROM pipeline_dead_letter f JOIN outbox o ON (o.created_at,o.delivery_id)=(f.work_at,f.work_id)
    WHERE f.occurrence_id=ANY(locked_occurrences) AND f.kind='delivery' AND o.status='dead'
  ), lanes AS MATERIALIZED (
    SELECT c.output_id FROM pipeline_output_capacity c
    WHERE c.output_id IN (SELECT output_id FROM held)
    ORDER BY c.output_id FOR UPDATE OF c SKIP LOCKED
  ), refs AS MATERIALIZED (
    SELECT r.observed_at,r.event_id,r.disposition FROM (
      SELECT DISTINCT h.event_observed_at,h.event_id,h.event_disposition
      FROM held h JOIN lanes c USING (output_id) WHERE h.operator_activity_id IS NULL
    ) h JOIN pipeline_event_reference r ON
      (h.event_observed_at,h.event_id,h.event_disposition)=(r.observed_at,r.event_id,r.disposition)
    -- Consume the capacity-lock query in full before taking reference locks.
    WHERE (SELECT count(*) FROM lanes)>0
    ORDER BY r.observed_at,r.event_id,r.disposition FOR UPDATE OF r SKIP LOCKED
  )
  UPDATE outbox o SET status='discarded',terminal_at=p_now
  FROM held h JOIN lanes c USING (output_id)
  LEFT JOIN refs r ON (h.event_observed_at,h.event_id,h.event_disposition)=(r.observed_at,r.event_id,r.disposition)
  WHERE (o.created_at,o.delivery_id)=(h.created_at,h.delivery_id)
    AND (h.operator_activity_id IS NOT NULL OR r.event_id IS NOT NULL);
  GET DIAGNOSTICS deliveries=ROW_COUNT;
  expired := expired+deliveries;
  IF expired>0 THEN
    INSERT INTO activity (occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
    VALUES (p_now,'pipeline_queue',0,expired,'dead_letter_expired','system');
  END IF;
  RETURN expired;
END;
$$;
