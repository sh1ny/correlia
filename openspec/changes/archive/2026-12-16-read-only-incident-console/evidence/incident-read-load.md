# Incident read load (D8–D9)

Passed on 2026-12-15 in WSL Ubuntu on an i7-13700K workspace with six
logical CPUs. The control was `4bd680042323`. The new server came from the
tree now at `2a179b3e82dd`, with the two following production files
replaced before the runs in `load/round*-*.log` and `load/ceiling-read.log`.
The bench files match the group 7 commit (`92d7d2118b`) byte for byte:

| File under `correlia_server/` | SHA-256 |
| --- | --- |
| `lib/src/console/incident_console_reader.dart` | `deeda8c50569b6b23a612fa682fbf359c531abe75a6774ae71978903c4624f7e` |
| `schema/0026_incident_console_history.sql` | `5cd4ac98bed4b67e6872c181d3883c76d9c75367d3344b01fdf8f1464386608a` |

Those were the only production server files changed relative to the bench
checkout. The pre-push analyzer later required braces in guarded server
branches and a null-aware collection element in `incident_console_reader.dart`.
It did not change the SQL, projected rows, or read budget. The query plan
used the ledger lookup ordered by `entity_version DESC, id DESC`. There
was no other local build or benchmark running.

## Run

The disposable harness extended the COR-6 load test. Two real correlation
workers received 250 pairs of Alertmanager webhooks, at 240 ms intervals,
with 20 alerts per webhook. All 10,000 alerts used one group. Each trial
started with 40 listed open incidents, one open group below threshold, two
resolved groups that never crossed, and the rest listed and ended. The
ended rows had three activity records each; the tested relationship read
returned six links. The actual generated client used an API child sharing
the test PostgreSQL over its Unix socket. It read every 500 ms when it could
keep up. A counting HTTP client measured response body bytes, and the
reported latencies include transport, serialization and deserialization.

The worker workspace keeps the harness and raw reports in the gitignored
`.dart_tool/incident-console-evidence/load/`. Copy the two Dart files to
`correlia_server/test/load/` in a disposable checkout, using the copies in
`load/main/` for the main control. From `correlia_server`, run:

```sh
BENCH_READS=1 BENCH_RETAINED=10000 BENCH_PLAN=0 BENCH_CHILD='<isolated child root>' \
  mise exec -- dart run test --concurrency=1 --reporter=expanded --tags load \
  --name 'COR-6 hot group' test/load/incident_final_benchmark_test.dart
```

Use `BENCH_READS=0` for the two controls. The harness is not a CI test.
Repeat with a reset fixture in these orders: main / new / new with reads;
new / new with reads / main; new with reads / main / new. Then use
`BENCH_READS=1 BENCH_RETAINED=100000 BENCH_PLAN=1` for the first-load check.
That trial begins the first snapshot after the first pair commits and
asserts that at least one new correlation commit arrives before the
snapshot returns. Assert the 500 unique rows, exact category totals,
ordered ended IDs and a cursor. In the repeated read trial, exercise
snapshot, feed, first and subsequent pages, rebase, refresh and links.
Check page IDs do not repeat and refresh returns the requested rows.

## Correlation

All ten trials accepted and processed 10,000 alerts in 500 requests, with
10,000 live memberships, one threshold crossing, 10,001 verified outputs,
zero unfinished requests and zero charged retries. The last request was
accepted just under 60 s in all trials. Drain is the time from the last
receipt to all accepted alerts and their outputs being accounted for.

| At 10,000 retained incidents | Drain times, ms | Median, ms | Change from main, ms |
| --- | ---: | ---: | ---: |
| Main, no reads | 59.884 / 59.944 / 67.417 | 59.944 | — |
| New server, no reads | 59.456 / 64.029 / 57.186 | 59.456 | −0.488 |
| New server, reads | 60.097 / 58.648 / 61.385 | 60.097 | +0.153 |

Both deltas are within the approved one-second limit. Reads did not block
correlation: the hot group had about 6.0 seconds of aggregate group-lock
wait with reads, versus 5.6–5.7 seconds on main, without charging retries
or pushing the offer outside 60 seconds.

## Reads

Ranges below are from the three 10,000-incident trials, not percentiles
computed from a mixture of workloads. The threshold is 300 ms p95 per read.

| Generated RPC | Reads per trial | Median range, ms | p95 range, ms | Largest reply, bytes |
| --- | ---: | ---: | ---: | ---: |
| Snapshot | 124–127 | 84.29–86.37 | 147.76–150.45 | 220,107 |
| Feed | 119 | 88.16–91.04 | 150.69–152.58 | 235,731 |
| First member page | 119 | 8.02–8.23 | 10.09–10.27 | 14,284 |
| Later member page | 119 | 9.76–10.16 | 12.88–13.08 | 56,732 |
| Member rebase | 119 | 10.04–10.43 | 13.05–13.27 | 56,794 |
| Member refresh with links requested | 119 | 7.05–7.16 | 8.74–9.68 | 56,562 |
| Incident with six relationships | 119 | 3.90–4.04 | 5.56–6.76 | 1,282 |

The 100,000-incident first load returned the complete window, totals and
cursor in **228.34 ms**, **220,561 bytes**, while two correlation commits
landed. The rest of the 10,000-alert workload drained in 61.72 ms after
the final receipt. This is a first-load pass, not a 100,000-incident p95
claim. Until M10, 100,000 is the tested ceiling, not a guarantee above it.

`EXPLAIN (ANALYZE, BUFFERS)` on that fixture:

| Query | Execution, ms | Shared hits / reads | Plan |
| --- | ---: | ---: | --- |
| Four totals | 11.353 | 2,659 / 2,104 | Parallel scan, two workers; one aggregate result |
| Ended slots | 99.310 | 302,627 / 2,008 | 99,957 lateral probes through `activity_incident_console_visible_idx`; zero heap fetches, then a 60 kB top-N sort |
| Member keys | 2.049 | 155 / 0 | Scan of the selected incident's 10,000 memberships, then a 39 kB top-N sort for 201 keys |

Keep the indexed ledger lookup for Last change. These measurements do
not justify a second writer timestamp, a counter cache or a planner hint.
