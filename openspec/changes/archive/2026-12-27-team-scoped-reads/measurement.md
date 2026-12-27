# Alert snapshot SQL, 26 December 2026

The owner chose the firing-alert join and `alerts_firing_id_idx` on `alerts(id) WHERE status = 'firing'`: “Yes, add the small index”. The owner accepted the heavy result: “Fast in usual use, about 350 ms in the heaviest test”. In 2f check the usual whole-call p95 against 250 ms. Record the heavy case without failing on its time. These measurements cover SQL execution only.

## Final comparison

| Workload | Index | Today p50 / p95 ms | Firing join p50 / p95 ms |
|---|---|---:|---:|
| Mixed, 120,000 firing | Neither | 118.09 / 123.56 | 333.62 / 388.88 |
| Mixed, 120,000 firing | Firing | 94.61 / 99.09 | 249.86 / 353.86 |
| Mixed, 120,000 firing | Placement | 121.07 / 176.66 | 332.86 / 376.56 |
| Mixed, 120,000 firing | Both | 94.37 / 107.65 | 254.16 / 338.13 |
| Mixed, 2,000 firing | Neither | 48.58 / 50.84 | 127.21 / 196.70 |
| Mixed, 2,000 firing | Firing | 3.77 / 4.01 | 32.78 / 34.57 |
| No teams, 120,000 firing | Neither | 74.20 / 81.11 | 88.51 / 175.36 |
| No teams, 120,000 firing | Firing | 78.84 / 119.55 | 86.97 / 125.13 |

Firing is the selected partial index. Placement is `incident_alerts(alert_id) INCLUDE (incident_id)`. With 2,000 firing alerts PostgreSQL read the firing IDs with zero heap fetches, then probed the existing placement index 2,000 times. With 120,000 it hashed firing IDs and scanned all one million placements. The extra placement index went unused even with both indexes present. The no-team plan ignored both new access paths and read no placements, so the timing difference there does not establish a speedup.

## Workload and checks

PostgreSQL 16.14 on Linux x86-64, 4 MB work memory, JIT off, temporary tables, normal CPU settings. One warm run then 30 serial `EXPLAIN (ANALYZE, TIMING OFF)` samples per case, continuous percentiles and a separate buffers plan. No game detected. PerfTune, SteelSeriesSonar, Task Manager and Camera Hub also used CPU. Tails varied even for identical plans.

Use the `today` and `firing` statements from `probe.sql` on its mixed data: 20,000 people, 1,000 teams, 100,045 grants, viewer in 50 teams, 25,000 incidents, 100,000 unrelated activity rows, 1,019,804 alerts and 1,000,000 placements. Seven or eight resolved IDs separate firing IDs. For 2,000 firing alerts keep ordinal `1 + 60*j + (17*j)%60` for `j=0..1999` before remapping and mark the others resolved. Retain all placements. For no teams refill with 120,000 firing alerts and 100,196 placements. Run `VACUUM (ANALYZE)` after each refill, then compare the indexes as listed. The script supplies the fixtures and queries, not the final index matrix.

Independent enumeration matched all 16 ordered pages and totals. Today versus scoped totals: 120,000 versus 24,073 for heavy, 2,000 versus 403 for usual, 120,000 for both without teams. Each page held 500 rows except the scoped usual page, which held all 403.

## Cost and alternatives

Freshly built, Firing occupied 2,719,744 bytes (2.59 MiB) at 120,000 firing alerts and 65,536 bytes at 2,000. Firing inserts and refires add entries. Resolution leaves the old entry for cleanup. A status change rules out a [HOT update](https://www.postgresql.org/docs/16/storage-hot.html) because the predicate references status. Updates that change the effective fence already lose HOT through `alerts_silent_tombstone_idx` (`schema/0007_icinga2_reconcile.sql:18`). Non-HOT rewrites that remain firing also add an index entry. Write cost was not measured. Alert writes precede outbox enqueue in the same transaction (`pipeline/pipeline.dart:1307-1352`), so extra index writes and cleanup can delay the queue. Temporary tables rule out parallel scans and ordinary table WAL. On live tables writes clear visibility bits and [index-only scans](https://www.postgresql.org/docs/16/indexes-index-only-scans.html) can require heap visits until vacuum.

Earlier runs selected the query, not the latency limit. Grouping all placements produced 891,948 groups on mixed history versus 82,017 after joining firing alerts. The first history fixture placed resolved IDs last and let the merge skip most placements, so the interleaved fixture replaced it. The incident index went unused with teams. With no teams the unguarded query already skipped placements. Keep no registry shortcut, incident index, placement index or stored visibility.
