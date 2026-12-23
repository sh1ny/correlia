# Cleanup when a test ends at its timeout

Pre-ship review round 1 found this, and the coordinator chose the fix on 2026-12-23. `design.md` is unchanged, because an edit would void its approval.

## The problem

Design D1 removed the 30 and 45 s limits on the wake-up waits. If a wake-up never comes, the test now ends at the test runner's timeout. The runner does not cancel the waiting test body, so the `finally` block with the cleanup never runs. The old limits threw inside the test, so the cleanup ran.

## The fix

`cleanUpOnce` in `test/support/output_process.dart` registers the existing cleanup with `addTearDown` and returns it. The test's own `finally` block still calls it, so a test that ends normally cleans up where it did before. The cleanup runs once, whichever call comes first. It is used in `withOutputProcess`, in the NATS demo test and in the fixture of `secret_store_e2e_test.dart`. No limit and no `expect` changed.

## Forced: a wake-up that never comes

A temporary edit replaced the wake-up with a future that never completes and set a short test timeout. Each run printed the names of its database and folders, which were looked up after the run ended. All runs below fail with `TimeoutException`, as intended.

| Test | Timeout | Before the fix | After the fix |
|---|---|---|---|
| `local_development_access` (`withOutputProcess`) | 60 s | Database and private files left behind | Both gone |
| NATS demo test | 60 s | Database, private files and NATS storage (`store`) left behind | All gone |
| `sec_3_plugin_config_secret` | 150 s before, 100 s after | Database and private files left behind | Both gone |

The NATS server process had exited in both cases.

## Forced: the cleanup itself fails

The server of `local_development_access` was paused with SIGSTOP just before the cleanup, with the fix in place. The test still fails with `still running 0:00:30.000000 after closing stdin`. The message appears twice, because both calls wait for the same cleanup.

## Unforced

One run of seven files, three at a time: `live_feed`, `nats_demo`, `secret_store`, `output_recovery`, `output_delivery`, `pipeline_lifecycle` and `dead_letter_recovery`. 25 tests passed and 1 failed: `m1_pending_raw_delivers_with_historical_signing_key` in `secret_store_e2e_test.dart`, with `connection is not open`.

The cause was how the runs were started, not the change. The paused-server run above was a second `dart test` process on the same test cluster, and it had started the shared PostgreSQL server. When it exited, Serverpod treated that server as abandoned and replaced it at 23:37:53, while the first process was still using it. `postgres.log` shows the interrupted server and the recovery. With one `dart test` process, `secret_store_e2e_test.dart` passes: `+7: All tests passed!`. The "after the fix" runs in the table also come from one process.

## Pull request review: two more places

Codex found the same gap in test 4, whose requests lost their limit in this change. The fixture of `icinga2_stream_secrets_e2e_test.dart` had it too, because its feed read now waits while entries are held back. The coordinator approved fixing both on 2026-12-24. Both now use `cleanUpOnce`. No limit and no `expect` changed.

Both tests ran in one `dart test` process on 2026-12-24, with a temporary short timeout:

- Test 4 (`livez readyz startupz answer 200 in each role`, 90 s): once the three servers were ready, the test waited for an answer that never comes.
- `password_echoed_in_a_sync_object` (100 s): the scan's feed read was repeated without end, as it is when entries stay held back.

All runs fail with `TimeoutException`, as intended.

| Test | Before the fix | After the fix |
|---|---|---|
| Test 4 | The folders `health-api`, `health-worker` and `health-all` left behind | All gone |
| `password_echoed_in_a_sync_object` | Database and private files left behind | Both gone |

Every server process had exited by the end of each run, also before the fix.

A temporary error at the end of each cleanup, with nothing else forced, still fails both tests: `Bad state: FORCED cleanup error`. It appears twice, as above.

Unforced, both files pass together: `+9: All tests passed!`. `mise run check` passes.
