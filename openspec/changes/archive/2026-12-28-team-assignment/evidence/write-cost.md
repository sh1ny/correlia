# Write cost and finished checks

Checked on 2026-12-28 at commit `f7f6443b`, on the local Linux machine.

## The built SQL is the measured SQL

The comparison was not repeated, because none of the three statements differs from what the design measured
under "Local write comparison".

| Statement | Measured in the design | Built |
|---|---|---|
| First insert of an alert | `correlia_lock_alerts` with one extra column and value | Step `0029_team_assignment.sql` adds `team_id` and `input.team_id` only |
| Update of alerts | The same `UPDATE` with one extra `SET` | `alert_state_service.dart` adds `team_id=x.team_id` only |
| Opening of incidents | The same `_insertIncidents` with a key in the JSON | `incident_store.dart` adds `team_id` to the opening record only. The statement text is unchanged |

The number of statements for each write is unchanged. A publication whose rules name a team runs one extra
lookup of keys. A publication without teams runs none.

The design's results therefore stand. For 512 alerts a short key added no measurable cost. A key of 1,024
characters added about 3.9 ms at the median to inserts and 2 ms to updates. Opening 512 incidents with a team
added 7.08 ms at the median. These are times for isolated statements. They do not cover readers and writers
at the same time. Part 2f measures that.

`AS15 Exact text` in `team_assignment_test.dart` commits 300 alerts in one batch with keys of 1,024 four-byte
characters, about 1.2 MB, and again with 1,024 control characters that JSON escapes to six bytes each, about
1.8 MB. Both batches are over the 1 MiB page limit, so each needs several pages. The test checks the
stored keys. It does not count the statements.

## Test map

All 30 rows are green. Each file exists and contains the named test.

## Requirement lengths

The limit is 500 characters. Whole modified requirements count.

| Capability | Requirement | Characters |
|---|---|---:|
| alert-state | An alert stores the final applicable team label | 318 |
| alert-state | Applied observations update state in place | 478 |
| correlation-rules | An optional team names a registered key | 355 |
| correlation-rules | Fence configuration publishers that do not understand correlation rules | 319 |
| durable-pipeline | Assignment commits under the processing pin | 312 |
| incident-correlation | An incident keeps its opening team | 295 |
| team-access | Alert visibility follows crossed teams | 492 |

`mise exec -- openspec validate team-assignment --strict` reports the change as valid.

## Upgrade and start

- `ingest_bootstrap_e2e_test.dart` passed.
- `clean_folder_starts_built_image_and_reads_initialized_schema`,
  `dependency_and_schema_barriers_precede_readiness` and `migration_failure_prevents_readiness` passed against
  an image built from the source archive of `f7f6443b`, each in its own Compose project. The first two expect
  schema step 29. The projects and the image were removed.
- `mise run check` passed.
