-- Assign alerts and incidents to teams (ADR 0059). Stop every Correlia process first.
SELECT pg_advisory_xact_lock(1129271884);

-- Version 7 is the first publisher that keeps the team of a correlation rule.
CREATE OR REPLACE FUNCTION correlia_require_publisher_version() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF coalesce(nullif(current_setting('correlia.publisher_version',true),''),'0')::integer < 7 THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='outdated configuration publisher';
  END IF;
  RETURN NEW;
END;
$$;

-- Version 3 is the first processor that stores team keys.
CREATE OR REPLACE FUNCTION correlia_require_processor() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF current_setting('correlia.processor_version',true) IS DISTINCT FROM '3' THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='outdated pipeline processor';
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

-- As in step 24, plus the team key: this insert can be an alert's only write.
CREATE OR REPLACE FUNCTION correlia_lock_alerts(requested json, probe boolean)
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
          version, "createdAt", "updatedAt", team_id)
        VALUES (input.tenant, input.fingerprint, input.status, input.severity, input.summary,
          input."sourceInstance", input."firingSince", input."generatorUrl",
          input."fenceEffectiveSeconds", input."fenceEffectiveNanos", input."fenceObservedSeconds",
          input."fenceObservedNanos", input."fenceEventId", input."lastObservedAt",
          1, input."updatedAt", input."updatedAt", input.team_id)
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
