\set ON_ERROR_STOP on
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SELECT :'candidate_sha256' ~ '^[0-9a-f]{64}$' AS valid_digest \gset
\if :valid_digest
\else
DO $$ BEGIN RAISE EXCEPTION 'expected a lowercase SHA-256 candidate checksum'; END $$;
\endif

SELECT to_regclass('public.ingest_active_config') IS NOT NULL AS has_active_table,
       to_regclass('public.raw_inbox') IS NOT NULL AS has_raw,
       to_regclass('public.outbox') IS NOT NULL AS has_outbox,
       to_regclass('public.correlia_schema_versions') IS NOT NULL AS has_versions \gset
\if :has_active_table
  SELECT EXISTS (SELECT FROM ingest_active_config) AS has_active \gset
\else
  \set has_active false
\endif
\if :has_active
  \if :has_versions
    SELECT COALESCE(max(version) BETWEEN 25 AND 26, false) AS supported FROM correlia_schema_versions \gset
  \else
    \set supported false
  \endif
  \if :supported
  \else
    DO $$ BEGIN RAISE EXCEPTION 'unexpected Correlia schema version for evaluation upgrade'; END $$;
  \endif
  \if :has_raw
  \else
    DO $$ BEGIN RAISE EXCEPTION 'missing raw inbox for evaluation upgrade'; END $$;
  \endif
  \if :has_outbox
  \else
    DO $$ BEGIN RAISE EXCEPTION 'missing outbox for evaluation upgrade'; END $$;
  \endif

  SELECT c.revision AS active_revision, c."snapshotId" AS active_snapshot,
         EXISTS (SELECT FROM jsonb_array_elements(c."publicJson"::jsonb->'outputs') o
                 WHERE o->>'plugin' = 'output-nats' AND o->>'sha256' IS DISTINCT FROM :'candidate_sha256') AS replacing
  FROM ingest_active_config a
  JOIN ingest_config_snapshot c ON c."snapshotId" = a."snapshotId"
  WHERE a.singleton = 1 \gset

  \if :replacing
    \if :{?candidate_revision}
      SELECT :'candidate_revision'::bigint > :'active_revision'::bigint
         AND :'candidate_expected_active' = :'active_snapshot' AS valid_revision \gset
      \if :valid_revision
      \else
        DO $$ BEGIN RAISE EXCEPTION 'candidate requires a higher revision and the active snapshot ID'; END $$;
      \endif
    \endif
  \endif

  SELECT EXISTS (
    SELECT FROM raw_inbox r
    LEFT JOIN ingest_config_snapshot c ON c."snapshotId" = r.config_snapshot_id
    WHERE r.status = 'pending'
      AND ((:'replacing'::boolean AND c."snapshotId" IS NULL) OR EXISTS (
        SELECT FROM jsonb_array_elements(c."publicJson"::jsonb->'outputs') o
        WHERE o->>'plugin' = 'output-nats' AND o->>'sha256' IS DISTINCT FROM :'candidate_sha256'
      ))
  ) AS blocked_input \gset
  \if :blocked_input
    DO $$ BEGIN RAISE EXCEPTION 'pending raw input pins a different output-nats executable'; END $$;
  \endif

  SELECT EXISTS (
    SELECT FROM outbox d
    LEFT JOIN ingest_config_snapshot c ON c."snapshotId" = d.config_snapshot_id
    LEFT JOIN LATERAL jsonb_array_elements(c."publicJson"::jsonb->'outputs') o ON o->>'id' = d.output_id::text
    WHERE d.output_kind = 'plugin' AND d.status IN ('queued', 'delivering', 'dead')
      AND (o IS NULL OR (o->>'plugin' = 'output-nats' AND o->>'sha256' IS DISTINCT FROM :'candidate_sha256'))
  ) AS blocked_delivery \gset
  \if :blocked_delivery
    DO $$ BEGIN RAISE EXCEPTION 'queued, delivering or replayable output pins a different output-nats executable'; END $$;
  \endif
\endif
SELECT 'upgrade check passed';
COMMIT;
