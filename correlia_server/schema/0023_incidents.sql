SELECT pg_advisory_xact_lock(1129271884);

-- Version 5 is the first publisher that reads and writes reopen_seconds.
CREATE OR REPLACE FUNCTION correlia_require_publisher_version() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF COALESCE(NULLIF(current_setting('correlia.publisher_version', true), ''), '0')::integer < 5 THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'outdated configuration publisher';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TABLE incidents (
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
);

-- At most one open, admitting incident per group address (ADR 0037).
CREATE UNIQUE INDEX incidents_admitting_idx ON incidents (tenant, rule_id, group_digest)
  WHERE status = 'open' AND admission_open;
-- The group's latest incident.
CREATE INDEX incidents_group_latest_idx ON incidents (tenant, rule_id, group_digest, id DESC);

CREATE SEQUENCE incident_join_seq;

CREATE TABLE incident_alerts (
  incident_id bigint NOT NULL REFERENCES incidents (id),
  alert_id bigint NOT NULL REFERENCES alerts (id),
  rule_id text NOT NULL,
  active boolean NOT NULL,
  severity text NOT NULL,
  host_key text,
  first_joined_seconds bigint NOT NULL,
  first_joined_nanos integer NOT NULL,
  last_joined_seconds bigint NOT NULL,
  last_joined_nanos integer NOT NULL,
  left_seconds bigint,
  left_nanos integer,
  join_seq bigint NOT NULL,
  left_after_close boolean NOT NULL DEFAULT false,
  PRIMARY KEY (incident_id, alert_id)
);

-- One active membership per alert and rule.
CREATE UNIQUE INDEX incident_alerts_active_idx ON incident_alerts (alert_id, rule_id) WHERE active;
-- The alert's latest membership under a rule.
CREATE INDEX incident_alerts_latest_idx ON incident_alerts (alert_id, rule_id, join_seq DESC);

CREATE TABLE incident_hosts (
  incident_id bigint NOT NULL REFERENCES incidents (id),
  host_key text NOT NULL,
  members integer NOT NULL CHECK (members > 0),
  PRIMARY KEY (incident_id, host_key)
);

CREATE TABLE incident_links (
  predecessor_id bigint NOT NULL REFERENCES incidents (id),
  successor_id bigint NOT NULL REFERENCES incidents (id),
  reason text NOT NULL CHECK (reason IN ('cap', 'closed', 'resolved')),
  created_at timestamptz NOT NULL,
  PRIMARY KEY (predecessor_id, successor_id),
  CHECK (predecessor_id <> successor_id)
);
CREATE INDEX incident_links_successor_idx ON incident_links (successor_id);
