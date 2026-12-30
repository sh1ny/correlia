/// The names of the sources in the active configuration, as the common table
/// expression `source_names` of `id` and `name`.
///
/// A read left joins it as text, to an ID that it already returns, after its
/// access check and limit. A name decides nothing about what a person may read.
const sourceNames = '''
source_names AS MATERIALIZED (
  SELECT source->>'id' AS id,source->>'name' AS name
  FROM ingest_active_config active
  JOIN ingest_config_snapshot config ON config."snapshotId"=active."snapshotId"
  CROSS JOIN jsonb_array_elements(config."publicJson"::jsonb->'sources') source
  WHERE active.singleton=1 AND source->>'name' IS NOT NULL
)''';
