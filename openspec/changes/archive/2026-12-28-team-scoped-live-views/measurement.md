# What a connected console costs

On 27 December 2026 the full-page queries fit the local targets in isolation. One long, entirely hidden backlog did not. The 30-second rule adds no scheduled requests if it replaces a safety pull. It does replace cheap reads with more expensive ones on complete lists.

## SQL execution, milliseconds p50 / p95

| Registry | Firing | Incidents | Alerts | Timed alert snapshot |
|---|---:|---:|---:|---:|
| Empty | 2,000 | 27.64 / 29.11 | 0.58 / 0.72 | 8.02 / 8.87 |
| Empty | 120,000 | 26.92 / 28.22 | 0.54 / 0.70 | 82.98 / 85.29 |
| Teams | 2,000 | 21.17 / 23.60 | 12.77 / 14.06 | 11.86 / 13.06 |
| Teams | 120,000 | 22.20 / 24.34 | 13.33 / 15.12 | 89.31 / 92.54 |
| Teams, long history | 2,000 | 40.55 / 42.51 | 14.65 / 15.58 | 12.07 / 12.49 |
| Teams, long history | 120,000 | 45.07 / 48.30 | 15.91 / 17.49 | 213.30 / 244.89 |

Use `psql -X -f probe.sql` on an isolated, empty PostgreSQL database. Repeat in fresh databases with `-v mixed=1` and `-v quiet=1`. The probe creates a function in public. Never point it at Correlia. Runs used PostgreSQL 16.14 Linux x86-64, private socket, no network, temporary tables, JIT off, 4 MB work memory, warm data, one warm plan then 30 serial samples. Sum `Execution Time` across statements per sample, then continuous percentiles. The warm `EXPLAIN (ANALYZE, TIMING OFF, FORMAT JSON)` plans go to stderr.

The first four cases use 20,000 people, 25,000 incidents, 120,000 alerts, 100,196 placements and 100,000 alternating alert and incident entries. Every 101st incident is unassigned and every 11th uncrossed in the team fixture. There are 1,000 teams and 100,045 grants. The viewer has 50, including 25 operator roles. Empty means no teams, grants or assignments. Long history interleaves resolved rows as in 2c, for 1,019,804 alerts and 1,000,000 placements. All cases retain placements when reducing the firing set. IDs, keys and payloads are synthetic. Activity represents lookup work, not a reconstruction of valid writes.

Each feed starts at zero, with the last 100 entries held back. Both find 201 eligible entries for a page of 200. Include active-person lookup by primary key with ordered membership aggregation, eligibility, lookahead, held probe and current rows. Incidents includes the four counts, 500 open IDs and the reader's projection over 700 distinct IDs. No ended fill, populated actor, split, link or matcher payload in this mix. Alerts reads 89 distinct IDs with teams and 100 without. Reload uses the existing firing join, exact total and sort. It returns 403 rows at 2,000 with teams and 500 otherwise.

These are SQL models, not RPCs. They use literal identity, positions and tenant, narrower rows, precomputed ID arrays for separate statements and no parallel table scans. They exclude planning, admission, watermark acquisition, config lookup and decode, hashing, serialization, transaction costs, network, contention and rendering. Repeat with real calls and representative writers in 2f. No elapsed-time assertions in CI.

## Plans and the missed target

- Both feeds use `activity_txid_id_idx` for ordered candidates and the held range. Incidents probes parent and peer primary keys. With teams it tests 3,057 incident candidates for the page. Counts and ranking scan incidents, then sort the open candidates. Projection probes the visible-history index and counts members by incident.
- An early Alerts `EXISTS` around the alert lookup let PostgreSQL hash the whole readable set, even for a short page. At 120,000 firing the page took 262.21 / 284.96 ms with teams and 221.10 / 238.79 without. A scalar boolean lookup by unique alert ID instead probes the alert, its indexed placements, incident and membership keys. It stops after 1,118 alert and 1,118 incident candidates with teams. Use that shape. No new index.
- For 2,000 firing the partial index supplies IDs. The short-history team plan scans 100,196 placements. Long history probes the placement index 2,000 times instead. At 120,000 with long history it hashes firing IDs, scans one million placements and groups 82,017 qualifying alert IDs. Empty registry produces no qualifying incidents, skipping placements in the reload. Exact totals still require the whole readable set.
- `quiet` assigns every incident and alert to t999, outside this viewer's grants. Alerts returns zero, scanning 99,900 entries and checking another 100 held. It takes **433.81 / 449.96 ms**, above 300. Unlike a full page, a negative answer must exhaust the range. Only the prefix below the watermark is skipped after a successful short page. Each poll checks the held range again until the blocker ends. With a long blocker and no eligible entries, every console can repeat a large negative scan every ten seconds. Prefer a current snapshot after a long gap when history is unnecessary. The existing due-reload rule does this for the console. Direct consumers needing every event must allow a slow catch-up. Do not truncate before filtering, guess `more` or add an access cache. If this also misses on normal ten-second gaps, compare a set join over just the candidate interval in 2f before adding machinery.

The probe predates D7. The synthetic incident entries are `opened`, not `note_added`. The new note condition alone is unmeasured. In 2f time both feeds against a long hidden backlog, including Incidents against its two-second limit. Also hold the watermark while hidden activity accumulates and measure repeated negative probes on both feeds until release. Include recovery by snapshot after `console_read_failed`. The `quiet` run above measured Alerts only.

The local whole-call p95 goals are 150 ms for Incidents, 300 for Alerts and 250 for usual snapshots. The 244.89 ms heavy SQL result leaves virtually no RPC margin. Part 3 measured 353.86 ms on its heavy query. Neither that acceptance nor this faster run guarantees an acceptable repeated load.

## Twenty-five open consoles

Both controllers start on either tab. Ignoring wakes, retries, details and initial loads, 25 consoles already send 150 incident reads and 150 alert reads per minute. For complete lists substitute 50 snapshots for 50 alert feed pulls. Do not start a parallel timer. At 13.06 ms per usual snapshot this uses about 0.65 database execution seconds per minute before subtracting saved pulls. Plan with part 3's 353.86 ms rounded to 354 ms. That would use 17.7 seconds. That is a sensitivity estimate for an expensive complete view, not the measured viewer's heavy result.

Partial lists already snapshot **every ten seconds**. In the 120,000 firing team case the viewer is partial. At 25 consoles that is 150 reloads per minute, about 36.7 execution seconds at 244.89 ms each or 53.1 at 354 ms. At 100 consoles the latter is 212.4 seconds per minute. These products estimate demand, not concurrent latency or CPU measurements. Synchronized loads compete with writers and can exhaust connections. Wakes can add both reads per console about twice a second under sustained activity. Incident admission is still two per API process.

D8 keeps the earlier partial refill. Combine coincident reads. Slowing partial refills to 30 seconds would cut heavy snapshot demand by two thirds but break the existing ten-second refill promise. That needs the owner's approval if proposed after the real load test. A ten-second snapshot for every list would triple complete-list reloads. A membership check alone misses a newly registered key and a crossing with no alert update.

## The finished queries

On 28 December 2026 the probe ran again with the page and held conditions of the finished code. The snapshot query is the same as in the plan. Method, data and limits are as above, in new PostgreSQL 16 containers without a network. Milliseconds, p50 / p95. The long-history case ran three times and the hidden backlog twice, because the first numbers varied.

| Case | Incidents | Alerts | Timed alert snapshot |
|---|---:|---:|---:|
| Empty, 2,000 firing | 28.51 / 30.49 | 0.63 / 0.72 | 8.33 / 8.96 |
| Empty, 120,000 | 28.23 / 29.54 | 0.61 / 0.70 | 91.40 / 155.09 |
| Teams, 2,000 | 20.97 / 21.29 | 13.26 / 13.94 | 12.23 / 12.76 |
| Teams, 120,000 | 21.18 / 21.84 | 13.96 / 14.90 | 86.63 / 91.14 |
| Teams, long history, 2,000, run 1 | 50.00 / 82.69 | 17.04 / 34.29 | 24.27 / 34.74 |
| Run 2 | 43.54 / 48.48 | 15.66 / 17.46 | 13.03 / 14.22 |
| Run 3 | 69.73 / 81.95 | 26.19 / 29.21 | 15.96 / 23.14 |
| Teams, long history, 120,000, run 1 | 44.52 / 57.18 | 16.67 / 18.60 | 382.80 / 1040.12 |
| Run 2 | 43.66 / 47.09 | 16.10 / 17.60 | 234.89 / 255.36 |
| Run 3 | 45.82 / 69.43 | 18.06 / 28.59 | 295.91 / 456.10 |
| Everything hidden, run 1 | 99.93 / 139.00 | 457.44 / 587.35 | not run |
| Run 2 | 102.75 / 169.10 | 465.62 / 594.49 | not run |

- The feed pages stay within the local goals, except on a hidden backlog.
- Hidden backlog: Alerts is slower than the 433.81 / 449.96 planned and stays above the 300 goal. Incidents was not measured in the plan. Its SQL takes about a tenth of a second for 100,000 entries, well below its two-second limit.
- Long history with 120,000 firing alerts: the unchanged snapshot query varied from 235 to 383 at p50. The plan had 213.30 / 244.89. The machine explains at least part of the spread. The 250 goal for a whole call was missed in all three runs.
- With half of the incident entries turned into `note_added`, Alerts took 14.92 / 15.57 with teams and 0.75 / 0.88 without, at 2,000 firing. The note condition added at most two milliseconds in this data.

2f repeats these with real calls and writers: 25 and 100 open consoles, long hidden backlogs on both feeds, repeated held probes on both feeds until the blocker ends, and recovery by snapshot after `console_read_failed`. This change does not complete SEC-7.
