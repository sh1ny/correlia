# Alert snapshot SQL, 26 December 2026

The comparison uses the firing-alert join for snapshots. The simulator still checks a matching resolved alert.

## Final index comparison, measurement only

**Owner decision required.** The plan still uses the firing-alert join without a new index. None of the tested options met 250 ms for SQL alone at 120,000 firing alerts with mixed history. The target covers the whole call.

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

**Recommendation for the owner:** consider only `alerts(id) WHERE status = 'firing'` (Firing). At 2,000 firing alerts it cut join p95 from 196.70 to 34.57 ms. At 120,000 it cut the median from 333.62 to 249.86 ms but p95 was still 353.86 ms. Do not promise the target at that load.

- Neither: avoids new write costs, but the join scanned the alert table twice even at 2,000 firing alerts.
- `incident_alerts(alert_id) INCLUDE (incident_id)` (Placement): reject it because the join still scanned a million placements and never used the extra 31,522,816 bytes (30.06 MiB).
- Both: reject the pair because PostgreSQL chose the same plan as Firing alone, so the 338.13 ms p95 does not demonstrate a benefit from Placement.

### Method and checks

PostgreSQL 16.14, 22:09:03 to 22:10:33 EET. Same temporary tables, private Linux container, 4 MB work memory, JIT off, normal CPU settings. Ran `VACUUM (ANALYZE)` after each refill, before testing indexes. Used `probe.sql`’s `today` and `firing` statements unchanged, no guard. Ran the table top to bottom, today first in each pair. One warm execution then 30 serial samples per query and a separate buffers plan. Both single indexes missed 250 ms, so the pair ran too. No game detected. PerfTune used 15.3 CPU seconds, SteelSeriesSonar 10.5, Task Manager and Camera Hub 8.2 each. Tails varied even for identical plans. Compare within this round, not with the earlier 546.84 ms.

Kept 1,019,804 alerts and 1,000,000 placements for both mixed workloads. For the smaller firing set, keep original firing ordinal `1 + 60*j + (17*j)%60` for `j=0..1999` before the same ID remapping. Mark the other 118,000 resolved without deleting placements. Refill the ordinary no-team case with 120,000 firing alerts and 100,196 placements. Independent enumeration matched ordered page IDs and totals for all 16 cases:

| Workload | Today page / total | Firing join page / total |
|---|---:|---:|
| Mixed, 120,000 firing | 500 / 120,000 | 500 / 24,073 |
| Mixed, 2,000 firing | 500 / 2,000 | 403 / 403 |
| No teams | 500 / 120,000 | 500 / 120,000 |

### Plans and costs

Today reads no placements. On mixed history it used a sequential alert scan without Firing and an index scan with it. With Firing the join also read firing IDs by index only, with zero heap fetches. At 120,000 it still hashed those IDs, scanned a million placements and sorted 90,189 qualifying rows. At 2,000 it probed the existing placement index 2,000 times and read 1,673 matching placements without spilling. With no teams both queries scanned alerts sequentially, ignored Firing and read no placements. Do not attribute the no-team timing difference to the index.

Freshly built, Firing occupied 2,719,744 bytes (2.59 MiB) at 120,000 firing alerts and 65,536 bytes at 2,000. Firing inserts and refires add entries. Resolution leaves the old entry for cleanup. A status change rules out a [HOT update](https://www.postgresql.org/docs/16/storage-hot.html) because the predicate references status. Updates that change the effective fence already lose HOT through `alerts_silent_tombstone_idx` (`schema/0007_icinga2_reconcile.sql:18`). Non-HOT rewrites that remain firing also add an index entry. Placement would add an entry per new placement and non-HOT rewrite, including departures, without indexing any previously unindexed column.

Alert and placement writes run before outbox enqueue in the same transaction (`correlia_server/lib/src/state/alert_state_service.dart:303-321`, `correlia_server/lib/src/pipeline/pipeline.dart:1307-1352`). More index writes, WAL and cleanup can delay queue processing. This read-only trial measured no write latency. Temporary tables exclude parallel scans and ordinary table WAL. On live tables recent writes clear all-visible bits, forcing [index-only scans](https://www.postgresql.org/docs/16/indexes-index-only-scans.html) to visit heap pages until vacuum restores visibility. Zero heap fetches are not guaranteed.

## Earlier paired query comparison
| Workload | Group all p50 / p95 ms | Group firing alerts p50 / p95 ms | Page / total |
|---|---:|---:|---:|
| Teams | 153.54 / 198.71 | 135.13 / 162.18 | 500 / 24,073 |
| Mixed history, teams | 681.63 / 812.22 | 422.21 / 546.84 | 500 / 24,073 |
| No teams | 99.67 / 157.94 | 89.56 / 96.92 | 500 / 120,000 |

Default `psql -X -f probe.sql`, 22:03:39 to 22:04:46 EET, same PostgreSQL settings and sampling method below. Six serial cases, 30 measured executions each. No game detected. Other processes included PerfTune (13.5 CPU seconds), SteelSeriesSonar (11.8), Task Manager (8.6), Camera Hub (6.8) and Orca (5.9 in one process). Compare shapes within this run, not across runs.

Mixed history kept the original labels, incident links, severity and firing order. Firing IDs ran from 1 to 1,019,804 with seven or eight resolved IDs between consecutive ones. Each resolved alert had one inactive placement. After refilling, analyze the tables. An independent enumeration of crossed teams and label fallback matched every total and ordered page. Mixed IDs gave `2e20c0bb3799174ed4d5b9075136da69`. The other pages matched the checksums below.

- Mixed history, all placements: the merge read all 1,000,000 placements, checked 900,120 qualifying rows and produced 891,948 groups. Its p95 exceeded 110% of the alternative, so do not keep this simpler query.
- Mixed history, firing alerts: PostgreSQL scanned 1,019,804 alerts twice, rejecting 899,804 resolved rows each time. It hashed 120,000 firing IDs and scanned all 1,000,000 placements to find 100,196 matches, including departures. After joining qualifying incidents it sorted 90,189 rows on disk (4,056 kB) into 82,017 groups. The plan read 1,060 temporary blocks and wrote 914. The join cuts grouping work, not the full scans. Node timing was off, so these counts do not apportion milliseconds.
- Ordinary teams: the all-placement plan matched the earlier merge. The firing join hashed qualifying incidents against placements and merge-joined sorted candidates to firing IDs. Both produced 82,017 groups. Without teams neither query scanned placements. The extra firing lookup never ran.

## Earlier guard and index comparison

`psql -X -v matrix=1 -f probe.sql`, PostgreSQL 16.14 (Debian, Linux x86-64), JIT off, `work_mem` 4 MB, temporary tables, no parallel scans. One private container with an empty data directory in memory, no published port or CPU limit. Serial cases, one warm query then 30 `EXPLAIN (ANALYZE, TIMING OFF)` execution times per case, continuous percentiles. Separate buffers plans below. No RPC, commit, concurrent writers or network in the timings.

21:57:48 to 21:58:38 EET. The gaming check stayed clear. Other Windows processes gained CPU time, including PerfTune (6.8 s), SteelSeriesSonar (6.2 s), Camera Hub (4.9 s), Vivaldi (4.2 s in one process), Task Manager (3.3 s) and Orca (3.0 s in one process). These are process deltas, not exclusive use of a core.

20,000 people, 1,000 teams, 100,045 grants. The viewer had 50 teams including 25 operator roles. Each other person had five. Of 25,000 incidents every 101st lacked a team and every 11th was uncrossed. 100,196 placements included departures. 120,000 alerts were firing. 100,000 unrelated activity rows stayed outside the snapshot query. History added 899,804 resolved alerts and inactive placements (1,019,804 alerts, 1,000,000 placements). The no-team pass emptied grants and teams and refilled both incidents and alerts with null team keys after truncation.

### Results

| Data | Query | Guard | Index | Page | Total | p50 ms | p95 ms |
|---|---|---|---|---:|---:|---:|---:|
| teams | today | no | no | 500 | 120,000 | 69.56 | 73.07 |
| teams | grouped | no | no | 500 | 24,073 | 142.32 | 147.20 |
| teams | grouped | yes | no | 500 | 24,073 | 146.40 | 148.41 |
| teams | grouped | no | yes | 500 | 24,073 | 145.40 | 151.52 |
| teams | grouped | yes | yes | 500 | 24,073 | 146.15 | 153.10 |
| none | today | no | no | 500 | 120,000 | 70.18 | 99.14 |
| none | grouped | no | no | 500 | 120,000 | 80.81 | 89.93 |
| none | grouped | yes | no | 500 | 120,000 | 78.51 | 82.21 |
| none | grouped | no | yes | 500 | 120,000 | 78.54 | 81.27 |
| none | grouped | yes | yes | 500 | 120,000 | 78.41 | 79.81 |

Before comparing times, an independent enumeration collected assigned crossed teams by alert ID, intersected them with teams 17 through 66 and used the label only for an empty set. All totals and ordered first-page IDs matched. The page checksums over comma-separated IDs were `3e7958898cd5aad7050051c65231cd2f` with scope and teams, `e5a3c79a48fb34f85cb4515ff597c6b0` for both baselines and all empty-registry cases. The guard adds `EXISTS (SELECT FROM team)` only inside the grouped subquery.

### Plans and decision

- Both baselines: sequential alert scan, window count, top-N heapsort, limit. The window spilled (3,785 temporary blocks read, 2,022 written).
- All four team variants: alert primary-key scan merge-joined to sorted groups from the placement index. Memoized incident primary-key probes missed 25,000 times and hit 75,196. Of 100,196 placements, 90,189 qualified and formed 82,017 groups. Two hashed membership subplans read 100,045 grants each. A left hash join to registered labels and the access filter removed 95,927 alerts before window count and top-N. The unguarded plan read 553 temporary blocks and wrote 406. The extra incident index went unused. Its unguarded p95 rose from 147.20 to 151.52 ms, not a 20% saving.
- Empty registry: sequential alert scan, two empty left hash joins, window count and top-N. Without the guard the incident scan found no eligible rows, so no placement or membership scan ran. The proposed index replaced just that empty incident scan. With the guard neither incident scan ran. Unguarded p95 was 89.93 ms against 99.14 ms today, below the baseline plus 10 ms. Omit the guard. Median time increased by 10.63 ms, so do not claim a speedup.
