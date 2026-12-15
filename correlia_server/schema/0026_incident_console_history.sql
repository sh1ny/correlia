-- Stop every Correlia process for this forward-only step.
SELECT pg_advisory_xact_lock(1129271884);

-- Use the same classification for visible history, the index and feed replies.
CREATE FUNCTION correlia_console_visible(kind text) RETURNS boolean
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

ALTER TABLE incident_alerts
  ADD COLUMN first_placement_version bigint CHECK (first_placement_version > 0),
  ADD COLUMN last_reorder_version bigint CHECK (last_reorder_version > 0),
  ADD COLUMN rejoined boolean,
  ADD COLUMN departure_kind text CHECK (departure_kind IN ('cleared','merge','split')),
  ADD COLUMN departure_incident_id bigint REFERENCES incidents(id),
  ADD CHECK (departure_kind IS NULL OR NOT active),
  ADD CHECK (coalesce(departure_kind IN ('merge','split'),false) = (departure_incident_id IS NOT NULL)),
  ADD CHECK (departure_incident_id <> incident_id);
CREATE INDEX incident_alerts_reorder_idx ON incident_alerts (incident_id,last_reorder_version)
  WHERE last_reorder_version IS NOT NULL;

CREATE OR REPLACE FUNCTION correlia_require_processor() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF current_setting('correlia.processor_version',true) IS DISTINCT FROM '2' THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='outdated pipeline processor';
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

ALTER TABLE incident_operator_requests ADD COLUMN writer_version integer;
CREATE OR REPLACE FUNCTION correlia_check_incident_receipt() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.writer_version IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='outdated incident operator writer';
  END IF;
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
