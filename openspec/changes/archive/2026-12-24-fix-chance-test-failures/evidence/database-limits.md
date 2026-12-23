# Forced runs: time limits in the database tests

Run on 2026-12-23 on the owner's PC, from `correlia_server/`. The temporary edits were removed after each run. Each one printed a line when it started and when it ended.

## Test 1: a 35 s pause inside the test

The pause sits just before the loop over the delivery orders.

```sh
mise exec -- dart test test/db/icinga2_ingest_test.dart --plain-name delayed_notifications_in_any_order -r expanded
```

| Code | Result |
|---|---|
| Old | The pause starts, then `TimeoutException after 0:00:30.000000: Test timed out after 30 seconds` |
| New | The pause starts and ends, then `+1: All tests passed!` at 43 s |

## `page_limit`: an older write transaction held for 35 s

The transaction is opened in a second test database on the shared test server, with its own transaction ID, before the test writes anything.

```sh
mise exec -- dart test test/db/change_feed_test.dart --plain-name page_limit -r expanded
```

| Code | Result |
|---|---|
| Old | Transaction 1707 open, then `TimeoutException after 0:00:30.000000: Test timed out after 30 seconds` |
| New | Transaction 2010 open, ended after 35.0 s, then `+1: All tests passed!` at 39 s |

Unforced, `page_limit` takes less than a second. In the new run it waited for the transaction to end.

## Unforced

| File | Result |
|---|---|
| `test/db/change_feed_test.dart` | `+7: All tests passed!` |
| `test/db/icinga2_ingest_test.dart` | `+28: All tests passed!` |
