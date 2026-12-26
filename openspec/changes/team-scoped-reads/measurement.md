# Alert snapshot SQL, 26 December 2026

**Owner decision required.** Use the firing-alert join for all snapshots. It cut mixed-history p95 by 32.7%, but SQL alone took 546.84 ms at p95 against the proposed 250 ms whole-call target. Do not add a shortcut, index or another mechanism. The simulator still checks a matching resolved alert.

## Paired query comparison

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
