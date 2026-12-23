# What was tried, and what it showed

All runs were on the owner's PC (6 cores) on 2026-12-23, at main `0fbcdea8`. Every change to a tracked file was reverted afterwards. "Old" is the code on main. "New" is a throwaway version of the planned fix.

## Results

| Test | Forced condition | Old | New |
|---|---|---|---|
| 1 `delayed_notifications_in_any_order` | 35 s pause inside the test | Fails: `Test timed out after 30 seconds` | Passes in 41 s with a 5-minute guard |
| 2 "Readiness retries an occupied web port..." | This run's own demo server paused for 65 s | Fails: `Server readiness expired` | Passes |
| 3 "Lost API port serves the final asset..." | Same pause, test run alone | Fails: `Server readiness expired` | Passes in 89 s |
| 4 "livez readyz startupz answer 200 in each role" | This run's own `bin/main.dart` paused for 65 s | Fails: `not ready in 0:01:00.000000`, with empty output, as in the original report | Passes |
| 5 `stream_dropped_and_resumed` (a short copy of it) | A write transaction held open in a second database on the same server | Fails: 0 entries, `heldBack=true` | Waits 3 s, then gets both entries when the transaction ends |
| 6 `two_apis_and_pull_contend_for_last_slot` | PostgreSQL paused for 300 ms just after its "still waiting" log line | Fails every time | Passes. The whole file passes, 14 of 14 |
| 6, its 30 s lease | 35 s pause before the pull starts | Stops at the runner's 30 s limit. With only a longer limit: `Pull did not wait` | Passes in 38 s with the fixed database clock |
| `page_limit` in `change_feed_test.dart` | A write transaction held open for 35 s | Fails at the runner's 30 s limit | Passes in 37 s |

## Tests 1 to 4: slow, not hung

The time from start to the first line of output of `dart bin/main.dart` is mostly compiling:

| Started together | Time to first output |
|---|---|
| 1 | 13.2 s |
| 3 | about 19.5 s |
| 6 | 35 to 38 s |

Test 4 starts three servers. Tests 2 and 3 each start two servers, one after the other, inside a single 60 s limit. A server prints nothing before it has compiled, which explains the empty output in test 4. The wait for the root lock comes later and prints a line first (`lib/server.dart:103`), so it was not that.

Test 1 took about 9 s with two other test files running. It has no limit of its own and gets the runner's 30 s.

No hang and no missed event turned up. **Not proven:** that the PC was this slow in the original 63-minute run. No load was recorded then.

## Test 5: who else is exposed

A page with `heldBack == false` is complete, because the page and the flag come from one database snapshot (`feed_reader.dart`).

| Test | Exposure |
|---|---|
| `live_feed_e2e_test.dart`, `stream_dropped_and_resumed` and `server_restart` | Read the feed once after a webhook arrives. Can fail. |
| `live_feed_e2e_test.dart` first test, `nats_demo_e2e_test.dart`, `secret_store_e2e_test.dart` | Wait 30 or 45 s for a wake-up, which also waits for the older transaction. Can fail. |
| `change_feed_test.dart` | Gives up after 30 s, twice over: in its helper and in the runner's default. Can fail. |
| `icinga2_stream_secrets_e2e_test.dart` | Looks for secrets in a page that may be empty. Never fails, but may check nothing. |

Not exposed: `people_rpc_test.dart` waits for the wake-up with no limit of its own. `feed_watermark_test.dart`, `matcher_pipeline_test.dart`, `incident_console_feed_test.dart` and `incident_operator_race_e2e_test.dart` already wait for the right condition under a guard of minutes. The other console tests read only snapshots, which hide nothing.

**Not proven:** which file held the transaction in the original failure.

## Test 6: reproduced

`PostgresLockWitness.blockedBy` waits for PostgreSQL's "still waiting for" log line, then asks `pg_stat_activity` once. It requires both `wait_event_type='Lock'` and the blocker in `pg_blocking_pids`.

PostgreSQL clears the wait event when its deadlock timer fires, writes the log line, and only then sets the wait event again. Between those steps the session is still waiting, but `wait_event_type` is empty. With the pause in place, a probe showed exactly that: state `active`, `wait_event_type` null, and `pg_blocking_pids` naming the right blocker.

With the old helper and the pause, 6 of the 14 tests in the file fail, all with this error. So the fault is in the helper and every user of it is exposed. It is not a product bug.

**Not proven:** that the one historical failure hit this gap. It fits the check that failed, but its message was not kept.

The design review found a second fault. The test takes a real 30 s lease, and the pull gives up when that has expired. A forced pause confirmed it, as the table shows. This does not explain the historical failure, which was in the lock check.

Ruled out on the way: the first two runs with the pause passed because the pause never happened. PostgreSQL rewrites its process name, and the shim looked for the old one. The builder must confirm that the pause fired before trusting a pass.

### The shim

Build it with `gcc -shared -fPIC -O1 -o delay.so delay.c -ldl`. The test file starts its own PostgreSQL cluster, which inherits the shim. Then run:

```sh
LD_PRELOAD=<dir>/delay.so mise exec -- dart test test/db/ingress_pressure_test.dart --plain-name two_apis_and_pull -r expanded
```

```c
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/prctl.h>
#include <time.h>
#include <unistd.h>
static int is_pg(void) { /* argv is rewritten by the process title */
  static int v = -1; if (v < 0) { char c[17] = {0}; prctl(PR_GET_NAME, c); v = !strncmp(c, "postgres", 8); } return v; }
/* Holds a postgres backend just after it wrote its lock-wait log line. */
ssize_t write(int fd, const void *buf, size_t n) {
  static ssize_t (*real)(int, const void *, size_t);
  if (!real) real = dlsym(RTLD_NEXT, "write");
  ssize_t r = real(fd, buf, n);
  if (is_pg() && memmem(buf, n, "still waiting for", 17)) {
    int m = open("/tmp/chance-hits", O_CREAT|O_APPEND|O_WRONLY, 0600); if (m >= 0) { real(m, buf, n); close(m); }
    int e = errno; struct timespec t = {0, 300000000}, l;
    while (nanosleep(&t, &l) == -1 && errno == EINTR) t = l;
    errno = e;
  }
  return r;
}
```

`/tmp/chance-hits` gets a line for each pause. Delete it before each run. An empty or missing file means the run proves nothing.

## How to pause a server

Find the process by its own command line, send SIGSTOP, wait 65 s and send SIGCONT. Always resume it, also when the test fails.

- Test 4: the `dart` process with `bin/main.dart` as an argument whose working directory is this worktree's `correlia_server`.
- Tests 2 and 3: the `dartvm` process whose arguments contain this worktree's absolute path to `tool/demo/server_entry.dart`. Its working directory is a private folder outside the worktree. Skip the `python3` launcher, which has the same path in its arguments.
