# Forced runs: test 5 and the other feed readers

Run on 2026-12-23 on the owner's PC, from `correlia_server/`. The temporary edits were removed after each run.

The older transaction is a write transaction in a second test database on the shared test server. Each run printed the transaction's ID when it opened and the time when it ended. On the new code, the helper also printed how many pages came back with `heldBack` true. Every run used:

```sh
mise exec -- dart test test/e2e/<file> --plain-name <test> -r expanded
```

| Test | Forced condition | Old | New |
|---|---|---|---|
| `local_development_access` | Transaction opened before the webhook, held for 50 s | `TimeoutException after 0:00:30.000000: Future not completed` | Passes after the transaction ended at 50.0 s |
| `stream_dropped_and_resumed`, first wake-up | Same | `TimeoutException after 0:00:30.000000: Future not completed` | Passes after the transaction ended at 50.0 s |
| `stream_dropped_and_resumed`, the read | Transaction opened after the first page, ended 3 s after the read starts | 0 entries with `heldBack=true`: `Expected: an object with length of <2>`, `Actual: []` | Passes: 620 held-back pages, then 2 entries with `heldBack=false` |
| `stream_dropped_and_resumed`, the stop | Its server paused with SIGSTOP for 35 s when the test closes it | `Server (pid 259159) still running 0:00:30.000000 after closing stdin` | Passes after the server was resumed |
| `server_restart` | Transaction opened before the webhook, ended 3 s after the read starts | 0 entries with `heldBack=true`: `Expected: ['while-api-down']`, `Actual: []` | Passes: 627 held-back pages, then 1 entry |
| `nats_demo_e2e_test.dart` | Transaction opened before the webhook, held for 50 s | `TimeoutException after 0:00:30.000000: Future not completed` | Passes after the transaction ended at 50.0 s |
| `secret_store_e2e_test.dart`, `sec_3_plugin_config_secret` | Same | The plugin event arrives, then `TimeoutException after 0:00:45.000000: Future not completed` | Passes after the transaction ended at 50.0 s |
| `icinga2_stream_secrets_e2e_test.dart`, `basic_token_echoed_in_the_stream` | Transaction opened before the check result is sent, ended 3 s after the scan's read starts. Temporary check that the scanned page is not empty | 0 entries with `heldBack=true`, and the temporary check fails: `Expected: non-empty` | Passes the same check: 410 held-back pages, then 1 entry |

In the stop runs, `/proc/<pid>/stat` showed state `T` (stopped) right after the signal, and the process was the test's own server.

## Unforced

| File | Result |
|---|---|
| `test/e2e/live_feed_e2e_test.dart` | `+4: All tests passed!` |
| `test/e2e/nats_demo_e2e_test.dart` | `+1: All tests passed!` |
| `test/e2e/icinga2_stream_secrets_e2e_test.dart` | `+7: All tests passed!` |
| `test/e2e/secret_store_e2e_test.dart` | `+7: All tests passed!` |
