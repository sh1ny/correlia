# Forced runs: tests 2, 3 and 4

Run on 2026-12-23 on the owner's PC, from `correlia_server/`. A script outside the repository found each server by its own command line, sent SIGSTOP, waited 65 s and sent SIGCONT, as `../experiments.md` describes. It read state `T` (stopped) from `/proc/<pid>/stat` after each stop. One test ran at a time:

```sh
mise exec -- dart test test/e2e/<file> --plain-name <test> -r expanded
```

| Test | Paused | Old | New |
|---|---|---|---|
| 2, `Readiness retries an occupied web port without sending HTTP to it` | Its first server, 65 s | `Server readiness expired` | Passes in 92 s |
| 3, `Lost API port serves the final asset and the generated RPC uses that API` | Its first server, 65 s | `Server readiness expired; could not prove shutdown of retry-a1` | Passes in 101 s |
| 4, `livez readyz startupz answer 200 in each role` | All three servers, 65 s | `Server (pid 277060) not ready in 0:01:00.000000`, with empty output | Passes in 93 s |

Every process was stopped and resumed in all six runs.

## Unforced

| File | Result |
|---|---|
| `test/e2e/enrichment_demo_server_test.dart` | `+13: All tests passed!` |
| `test/e2e/health_e2e_test.dart` | `+2: All tests passed!` |

`tool/demo/enrichment_demo.dart` is unchanged and passes no start limit, so the demo command keeps its default of 60 s.
