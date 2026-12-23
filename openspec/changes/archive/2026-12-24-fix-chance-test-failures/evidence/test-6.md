# Forced runs: test 6

Run on 2026-12-23 on the owner's PC, from `correlia_server/`. The temporary edits were removed after each run. The delay library is the one in `../experiments.md`.

Each forced run used this command, with `LD_PRELOAD=<dir>/delay.so` in front where the table says "delay library":

```sh
mise exec -- dart test test/db/ingress_pressure_test.dart --plain-name two_apis_and_pull -r expanded
```

## The lock check

| Code | Condition | Result |
|---|---|---|
| Old | Delay library | Fails: `Expected correlia-lock-2 (251458) at correlia_reserve_raw to be waiting on correlia-lock-1 (251457)`, from `PostgresLockWitness.blockedBy` |
| New | Delay library, whole file (no `--plain-name`) | `+14: All tests passed!` |
| New | The second `blockedBy` call names its own waiter as the blocker | Fails, as it must: `Expected correlia-lock-3 (252040) at correlia_reserve_raw to be waiting on correlia-lock-3 (252040)` |

The delay happened in both runs that used the library. `/tmp/chance-hits` was deleted before each run and then held 1 "still waiting for" line for the old run and 10 for the new one. The old run's line names the waiter in the error:

```text
[251458] LOG:  process 251458 still waiting for ShareLock on transaction 767 after 1.070 ms
[251458] DETAIL:  Process holding the lock: 251457. Wait queue: 251458.
```

This confirms assumption A1: the log names the right waiter and blocker while the old check rejects them.

## The 30 s lease

A temporary 35 s pause just before the pull starts, with a print on each side of it.

| Code | Result |
|---|---|
| Old | The pause starts, then `TimeoutException after 0:00:30.000000: Test timed out after 30 seconds` |
| Old, with only a 5-minute test timeout | The pause starts and ends, then `Pull did not wait` |
| New (fixed clock and 5-minute timeout) | The pause starts and ends, then `+1: All tests passed!` at 38 s |

## Unforced

| File | Result |
|---|---|
| `test/db/ingress_pressure_test.dart` | `+14: All tests passed!` |
| `test/db/output_pressure_test.dart` | `+38: All tests passed!` |
| `test/db/incident_locking_test.dart` | `+25: All tests passed!` |
| `test/db/icinga2_stream_lease_test.dart` | `+9: All tests passed!` |
