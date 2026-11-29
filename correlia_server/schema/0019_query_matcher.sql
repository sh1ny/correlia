SELECT pg_advisory_xact_lock(1129271884);

CREATE TABLE ingest_query_matcher_snapshot (
  "snapshotId" text PRIMARY KEY REFERENCES ingest_config_snapshot ("snapshotId")
);

ALTER TABLE raw_inbox
  ADD COLUMN lease_token bigint,
  ADD COLUMN lease_until timestamptz,
  ADD CONSTRAINT raw_query_lease_pair CHECK ((lease_token IS NULL) = (lease_until IS NULL));

CREATE OR REPLACE FUNCTION correlia_require_publisher_version() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF COALESCE(NULLIF(current_setting('correlia.publisher_version', true), ''), '0')::integer < 3 THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'outdated configuration publisher';
  END IF;
  RETURN NEW;
END;
$$;
