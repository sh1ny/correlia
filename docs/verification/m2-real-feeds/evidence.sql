\pset pager off
SET TIME ZONE 'UTC';

-- Keep raw payloads and credentials out of the evidence. Join raw rows by both key columns.
WITH decoded AS (
  SELECT e.*, convert_from(e.payload, 'UTF8')::jsonb->'data' AS d,
         r.outcome_json::jsonb AS outcome
  FROM events e
  LEFT JOIN raw_inbox r ON (r.observed_at, r.raw_id) = (e.raw_observed_at, e.raw_id)
)
SELECT right(source_id::text, 3) AS src, event_id, d->>'fingerprint' AS fingerprint,
       disposition, d->>'summary' AS summary, d->>'kind' AS kind,
       d->>'status' AS status, d->>'severity' AS severity, d->>'severity_original' AS original,
       d->>'description' AS description, d->'annotations' AS annotations, d->'links' AS links,
       source_time, observed_at, effective_source_time,
       d->>'starts_at' AS starts_at, d->>'ends_at' AS ends_at,
       d->'labels' AS labels, d->'labels_origin' AS label_origins,
       d->'pipeline'->'enrichment_errors' AS enrichment_errors, outcome
FROM decoded ORDER BY observed_at, event_id;

SELECT right("sourceInstance", 3) AS src, id, fingerprint, status, severity, version,
       summary, "lastObservedAt"
FROM alerts ORDER BY "sourceInstance", id;

SELECT right(source_id::text, 3) AS src, status, count(*) AS rows,
       sum(coalesce((outcome_json::jsonb->>'duplicate_observation')::int, 0)) AS duplicate_observations
FROM raw_inbox GROUP BY source_id, status ORDER BY source_id, status;

SELECT "errorClass", "fieldPath" FROM pipeline_failures;

SELECT right("sourceId"::text, 3) AS src, count(*) AS transport_keys
FROM transport_keys GROUP BY "sourceId" ORDER BY "sourceId";

SELECT entity_id AS alert_id, entity_version, change_kind, cause_event_id, occurred_at
FROM activity WHERE entity_kind = 'alert' ORDER BY id;
