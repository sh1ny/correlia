-- Give sources optional names. Stop every Correlia process first.
SELECT pg_advisory_xact_lock(1129271884);

-- Version 8 is the first publisher that keeps the name of a source.
CREATE OR REPLACE FUNCTION correlia_require_publisher_version() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF coalesce(nullif(current_setting('correlia.publisher_version',true),''),'0')::integer < 8 THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='outdated configuration publisher';
  END IF;
  RETURN NEW;
END;
$$;
