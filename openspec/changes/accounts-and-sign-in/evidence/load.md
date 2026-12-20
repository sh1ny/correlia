# Access load test (task 12.1)

`correlia_server/test/load/access_load_test.dart`, tagged `load`, so it never runs in the default loop. Run it
from `correlia_server` with `mise exec -- dart test test/load/access_load_test.dart --tags load`.

Run on 2026-12-20 on the development machine (WSL Ubuntu 24.04, 6 cores, the test's own embedded Postgres),
with nothing else heavy running. Both tests took 2 minutes 7 seconds together.

The owner set the scope on 2026-12-20 (design D34). The overload and recovery runs, relay saturation, a key
rotation under load, the 10x run and the fault-time measurements are GitHub issue #131.

## Fixture

- 20,000 active people and 100,000 removed ones.
- 600,000 sessions ended within the last 30 days, and 20,000 ended 30 to 31 days ago.
- 398,000 live sessions: 19 or 20 per person, under the cap of 20. Of these, 2,000 have been idle for more
  than 12 hours.
- 1,638,000 access events.
- 500 open incidents holding 10,000 active alerts, 20 each, written by the incident writer.
- Seeding took 25 seconds for the people and sessions and 10 seconds for the incidents.

## Results

| Step | Work | Result | Design need |
|---|---|---|---|
| Code requests | 2,000, 8 in flight, on the 2 write places | 4,819 ms, 415 a second; median 17.2 ms, p99 45.4 ms, slowest 83.6 ms. The 2,001st request was answered without mail at the hourly limit | 2,000 sign-ins an hour |
| Code entries | 2,000, 8 in flight | 4,517 ms, 442 a second; median 17.7 ms, p99 24.1 ms, slowest 26.3 ms | 2,000 sign-ins an hour |
| Session lookups | 20,000 for 1,000 tabs, 64 in flight, on the 3 lookup places | 6,095 ms, 3,281 a second; median 17.9 ms, p99 43.5 ms, slowest 62.0 ms; about 0.91 ms of a place per lookup; no refusals; exactly 1,000 sessions had their last use recorded | about 200 a second at about 15 ms of a place |
| Address searches | 200, on the 2 account-read places | median 0.7 ms, p99 6.5 ms, slowest 6.6 ms | |
| Sweep | one full sweep on the write places | expired 2,000 and deleted 20,000 in 21 batches of at most 1,000, 4,020 ms; a batch took 158.2 ms at the median and 688.7 ms at most | |
| Reset | the reset behind `access end-all-sessions`, without flags, with 400,000 live sessions | ended all 400,000 in 11,933 ms | under 20 s |
| Incident reads | 2,000 feed reads of a current tab's safety pull, each returning the 500-incident window, 2 at once on the 2 incident-read places, read-only and repeatable-read | 16,040 ms, 124 a second; median 15.7 ms, p99 23.1 ms, slowest 32.1 ms; about 16.04 ms of a place per read | about 100 a second at about 20 ms of a place |

Every code request and entry answered in under 2 seconds, and the test log holds no code, token or session
secret.

An earlier run the same day, before the incident reads were added, measured 541 code requests and 539 entries a
second, 4,252 lookups a second, a 2,970 ms sweep and an 8,237 ms reset on the same fixture.
