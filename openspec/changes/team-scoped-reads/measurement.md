# Alert snapshot SQL, 26 December 2026

Keep the grouped query without the registry guard or the proposed `incidents(team_id,id)` index. No new filter on placement activity or incident status. The firing condition applies to the alert list, not to the evidence of membership.

## Run

`probe.sql`, PostgreSQL 16.14 (Debian, Linux x86-64), JIT off, `work_mem` 4 MB, temporary tables, no parallel scans. One private container with an empty data directory in memory, no published port or CPU limit. Serial cases, one warm query then 30 `EXPLAIN (ANALYZE, TIMING OFF)` execution times per case, continuous percentiles. Separate buffers plans below. No RPC, commit, concurrent writers or network in the timings.

21:57:48 to 21:58:38 EET. The gaming check stayed clear. Other Windows processes gained CPU time, including PerfTune (6.8 s), SteelSeriesSonar (6.2 s), Camera Hub (4.9 s), Vivaldi (4.2 s in one process), Task Manager (3.3 s) and Orca (3.0 s in one process). These are process deltas, not exclusive use of a core.

20,000 people, 1,000 teams, 100,045 grants. The viewer had 50 teams including 25 operator roles. Each other person had five. Of 25,000 incidents every 101st lacked a team and every 11th was uncrossed. 100,196 placements included departures. 120,000 alerts were firing. 100,000 unrelated activity rows stayed outside the snapshot query. History added 899,804 resolved alerts and inactive placements (1,019,804 alerts, 1,000,000 placements). The no-team pass emptied grants and teams and refilled both incidents and alerts with null team keys after truncation.

## Results

| Data | Query | Guard | Index | Page | Total | p50 ms | p95 ms |
|---|---|---|---|---:|---:|---:|---:|
| teams | today | no | no | 500 | 120,000 | 69.56 | 73.07 |
| teams | grouped | no | no | 500 | 24,073 | 142.32 | 147.20 |
| teams | grouped | yes | no | 500 | 24,073 | 146.40 | 148.41 |
| teams | grouped | no | yes | 500 | 24,073 | 145.40 | 151.52 |
| teams | grouped | yes | yes | 500 | 24,073 | 146.15 | 153.10 |
| history | grouped | no | no | 500 | 24,073 | 205.01 | 220.78 |
| none | today | no | no | 500 | 120,000 | 70.18 | 99.14 |
| none | grouped | no | no | 500 | 120,000 | 80.81 | 89.93 |
| none | grouped | yes | no | 500 | 120,000 | 78.51 | 82.21 |
| none | grouped | no | yes | 500 | 120,000 | 78.54 | 81.27 |
| none | grouped | yes | yes | 500 | 120,000 | 78.41 | 79.81 |

Before comparing times, an independent enumeration collected assigned crossed teams by alert ID, intersected them with teams 17 through 66 and used the label only for an empty set. All totals and ordered first-page IDs matched. The page checksums over comma-separated IDs were `3e7958898cd5aad7050051c65231cd2f` with scope and teams, `e5a3c79a48fb34f85cb4515ff597c6b0` for both baselines and all empty-registry cases. The guard adds `EXISTS (SELECT FROM team)` only inside the grouped subquery.

## Plans and decision

- Both baselines: sequential alert scan, window count, top-N heapsort, limit. The window spilled (3,785 temporary blocks read, 2,022 written).
- All four team variants: alert primary-key scan merge-joined to sorted groups from the placement index. Memoized incident primary-key probes missed 25,000 times and hit 75,196. Of 100,196 placements, 90,189 qualified and formed 82,017 groups. Two hashed membership subplans read 100,045 grants each. A left hash join to registered labels and the access filter removed 95,927 alerts before window count and top-N. The chosen plan read 553 temporary blocks and wrote 406. The extra incident index went unused. Its unguarded p95 rose from 147.20 to 151.52 ms, not a 20% saving.
- History: same merge plan. The alert scan rejected 899,804 resolved rows. Their IDs follow every firing ID, so the merge consumed only 100,198 placements. This is not a worst case for interleaved history. At 220.78 ms the stress p95 was just under the 220.80 ms comparison trigger (1.5 × 147.20). The ordinary result was below 150 ms. Neither triggered a second firing-only join. The difference of 0.02 ms is not a safety margin. Include interleaved history in the later real-call check.
- Empty registry: sequential alert scan, two empty left hash joins, window count and top-N. Without the guard the incident scan found no eligible rows, so no placement or membership scan ran. The proposed index replaced just that empty incident scan. With the guard neither incident scan ran. Unguarded p95 was 89.93 ms against 99.14 ms today, below the baseline plus 10 ms. Omit the guard. Median time increased by 10.63 ms, so do not claim a speedup.
