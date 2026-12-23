# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components (new component, or 3+ with directed relationships) | no | One small test helper function; no new process or module |
| T2 State (persistent state, caches, 3+ state machine) | no | Nothing is stored |
| T3 Concurrency (background work, workers/isolates, async, retries) | yes | The fixes change how tests wait for other processes, transactions and locks |
| T4 Boundaries (data format, migration, shared interface, IPC, external) | no | The feed, its models and the RPC stay as they are |
| T5 Volume (grows without a fixed bound) | no | No new stored data; the read loop keeps one page at a time |
| T6 Risk (security, money, data loss, unrecoverable user data) | no | Test code, one test-only parameter and two documentation edits |

TIER: FULL

## Context

[proposal.md](proposal.md) says why. [experiments.md](experiments.md) has every forced failure and what is not proven. Paths below are relative to `correlia_server/` unless they start with `openspec/`, `tool/evaluation/` or `AGENTS.md`. "Rule N" is a number in the owner's test rules: rule 3 says a real budget never covers startup or unrelated work, rule 4 says real time is only a generous hang guard around the test, rule 2 says to wait for the event, and rule 11 says one test clock reaches every expiry the test depends on.

**Tests 1 to 4.**

- Test 1 has no timeout of its own (`test/db/icinga2_ingest_test.dart:219-240`), and neither its file header nor the tier configuration sets one (`test/db/icinga2_ingest_test.dart:1-9`, `dart_test.yaml:7-12`). It therefore gets the runner's default of 30 s.
- Tests 2 and 3 call `DemoServer.startReady`, which allows 60 s for all its attempts together (`tool/demo/private_server.dart:19`, `:74-81`). Each of these tests makes the first attempt fail on purpose, so two server starts share that limit (`test/e2e/enrichment_demo_server_test.dart:379-386`, `:429-441`).
- Test 4 starts three servers side by side (`test/e2e/health_e2e_test.dart:21-37`). Each must be ready within the helper's 60 s default (`test/support/child_server.dart:63`). Each HTTP check has 5 s (`test/support/child_server.dart:369-373`) and each stop 30 s (`:630-634`).

**Test 5.** The feed returns only entries below the oldest open write transaction on the server (`lib/src/feed/feed_reader.dart:14-20`, `:84`). A page says whether anything committed is still hidden (`heldBack`), read in the same snapshot as the entries (`lib/src/feed/feed_reader.dart:67-72`, `:114-118`). Test 5 waits until the webhook receiver has all three deliveries, then reads the feed once (`test/e2e/live_feed_e2e_test.dart:100-104`). The forced run showed that deliveries arrive while another transaction still hides the entries (experiments.md, Test 5). A wake-up is sent only once an entry is readable (`lib/src/feed/feed_watermark_subsystem.dart:116-142`), so a wait for one also lasts as long as the older transaction.

**Test 6.** `PostgresLockWitness.blockedBy` waits for PostgreSQL's "still waiting for" log line, then runs one query that needs both `wait_event_type='Lock'` and the expected blocker in `pg_blocking_pids` (`test/support/postgres_lock_witness.dart:296-312`). PostgreSQL leaves the wait event empty for a moment around that log line (A1). 18 database test files call this helper.

Test 6 also has two time limits of its own. It gets the runner's 30 s (`test/db/ingress_pressure_test.dart:144`), and its setup takes a real 30 s lease (`:109-111`, `lib/src/ingest/icinga2/stream/lease.dart:84-94`) that the pull must still hold before it reaches the lock (`lib/src/ingest/icinga2/stream/admission.dart:205-207`). A 35 s pause before the pull fails the test at 30 s. With a longer timeout alone it fails with `Pull did not wait`, because the lease has expired.

An existing requirement also applies: a test that starts servers has a timeout at least as long as the readiness and stop limits it uses in sequence (`openspec/specs/workspace-tooling/spec.md:251-256`).

## Decisions

### What each test proves, and what changes

No `expect` is removed or loosened in any test.

| Test | What it proves today | Rule broken | Fix | Why the proof stays |
|---|---|---|---|---|
| 1 | Any order of three delayed notifications ends with the same firing alert and the same last event | 4 | A 5 min timeout on this test | Only the guard changes |
| 2 | An occupied web port makes the demo pick another port, and sends no byte to the occupant | 3, 4 | Pass `startupLimit: 5 min`; test timeout 8 min | Port choice, clean stop record, API answer and zero bytes are still checked |
| 3 | After losing the API port, the served page and the client use the final port | 3, 4 | Same as test 2 | Same checks |
| 4 | All three health paths answer 200 in each role | 3, 4 | `readyTimeout: 5 min`, no limit per request, stop limit 2 min, test timeout 12 min | All nine checks for status 200 stay. A server that never becomes ready still fails with its output |
| 5 | A client that lost its stream gets exactly the two missed alerts from its cursor | 2, 3 | Read until `heldBack` is false (D3); no 30 s waits; for its server, `readyTimeout: 5 min` and a 2 min stop limit; test timeout 8 min | The page must still hold exactly two entries. A lost entry gives a complete page with too few, and the test fails |
| 6 | The second API really waits for the first API, and the pull consumer waits for the second API. Then only the first is accepted | 2, 4, 11 | Drop the `wait_event_type` condition (D4). Fix the database clock (D5). A 5 min timeout on this test | The log line proves the wait began, and `pg_blocking_pids` names the blocker. Both lock checks and all outcome checks stay |

Test 4's timeouts add up: 5 min for the three parallel starts and 2 min for each of three stops in sequence is 11 min, under its 12. Test 5 needs 5 min for its start and 2 min for its stop, under its 8.

Test 5's server starts through `startOutputChild` and stops in `withOutputProcess` (`test/support/output_process.dart:152-170`, `:83-150`). Both get an optional limit that keeps today's 60 s and 30 s for every other caller. Only test 5 passes them.

The other tests exposed like test 5:

| Test | Fix |
|---|---|
| `live_feed_e2e_test.dart`, `local_development_access` | No limit on the wake-up wait (`:61`); test timeout 8 min |
| `live_feed_e2e_test.dart`, `server_restart` | Read with the helper (`:184`); its 8 min timeout stays |
| `nats_demo_e2e_test.dart` | No limit on the wake-up wait (`:70`); test timeout 8 min |
| `secret_store_e2e_test.dart` | No limit on the wake-up wait (`:629`); its 7 min timeout stays |
| `icinga2_stream_secrets_e2e_test.dart` | Read with the helper (`:238`), so the secret search sees every committed entry. No "not empty" check: one caller writes no alert |
| `change_feed_test.dart` | `_awaitReadable` loses its 30 s limit (`:42-57`); file-level 5 min timeout |

### D1: Real time is only a hang guard

- **Choice:** Remove the short limits inside these tests, or raise them to minutes where a shared helper needs one, under one guard per test. Test 4 keeps a readiness limit, because the existing requirement wants the harness's own error with the server's output.
- **Rejected:** Run fewer test files at once, so that servers start faster. It lengthens every CI run, and a slow machine can still fail the tests.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent, within the limits the task sets

### D2: The demo tool gets a test-only start limit

- **Choice:** `DemoServer.startReady` gets `@visibleForTesting Duration startupLimit = _startupLimit`, used in the five places that read the constant during a start (`tool/demo/private_server.dart:80`, `:101`, `:195`, `:212`, `:216`). Only tests 2 and 3 pass it. `mise run demo:enrichment` passes nothing (`tool/demo/enrichment_demo.dart:520`) and keeps 60 s. `launch` already takes its start limit as a parameter with the same default (`:247`).
- **Rejected:** Raise the limit for everyone, because people running the demo would wait longer for a start that has failed. Also rejected: leave tests 2 and 3 as they are.
- **Reversal cost:** low
- **Important:** no by the four criteria. It was asked because the task requires the owner's word for any edit outside tests.
- **Chosen by:** user ("How should the two demo server tests stop failing on a busy PC?" → "Limit only for tests (recommended)", 2026-12-23). The approval covers this edit and no other product code.

### D3: Read the feed until nothing is held back

- **Choice:** One function in a new file, `test/support/readable_feed.dart`: call `alertConsole.feed(cursor, limit)` until a page has `heldBack == false`, and return that page. The test's own timeout is the only limit. `incident_console_feed_test.dart:85-94` already does this for incidents.
- **Rejected:** Give each end-to-end file its own PostgreSQL server, or run the files one at a time. Both remove the shared transaction, but every CI run pays for the extra server starts or the lost parallel work. Also rejected: wait for a wake-up before reading. In test 5 the client has no stream while the alerts arrive, which is what the test is about.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D4: Ask PostgreSQL only who blocks whom

- **Choice:** Delete `w.wait_event_type='Lock' AND` from the query in `blockedBy`. All identity checks stay: process, start time, application name and statement.
- **Rejected:** Repeat the query until the wait event is back. It adds a loop to read a column that says less than `pg_blocking_pids`, which is empty unless the process is waiting for a lock.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D5: Test 6 runs on a fixed database clock

- **Choice:** Test 6 first calls the existing `installStorageFixture(session, receipt)` (`test/support/storage_budget.dart:37-63`). It replaces `correlia_now()` in the test's own database with a fixed time and puts it back afterwards. The lease was taken just after `receipt`, so it cannot expire during the test.
- **Rejected:** Renew the lease from the test. That adds a timer that can itself be late.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent, from design review round 1

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Where the fixes go | Their own pull request | In a feature pull request | low | no | user |
| S2 | Install guide | Names the PostgreSQL requirement | Support a shared server | low | yes | user |
| S3 | Other exposed tests | Fix all of them | Fix only the failing line | low | no | user |
| D1 | Time limits | Hang guards of minutes | Run fewer files at once | low | no | agent |
| D2 | Demo start limit | Test-only parameter, default 60 s | Raise it for everyone; leave tests 2 and 3 | low | no | user |
| D3 | Reading the feed | Read until `heldBack` is false | A server per file; one file at a time; wait for a wake-up | low | no | agent |
| D4 | Lock check | `pg_blocking_pids` alone | Repeat the query | low | no | agent |
| D5 | Test 6's lease | Fixed database clock from the existing fixture | Renew the lease | low | no | agent |

## Assumptions

- **A1:** `pg_blocking_pids` is empty unless the session waits for a lock. PostgreSQL clears a backend's wait event when its deadlock timer fires and sets it again after the "still waiting" log line. Not checked in the code because PostgreSQL's source is not in this repository. The forced run showed the state directly (experiments.md, Test 6). Depends on it: D4, and task 1.1 repeats the forced run.
- **A2:** A 5-minute start limit and guards of 5 to 12 minutes outlast any healthy slow run. Not checked because no load was recorded in the original run. The slowest start measured was 38 s with six servers starting at once. Depends on it: none.

## Carried constraints

- **C1:** `wait_event_type` can be empty while a session waits for a lock, so the lock check must not require it. Kind: rejected alternative. Destination: doc comment: `correlia_server/test/support/postgres_lock_witness.dart` `PostgresLockWitness.blockedBy`
- **C2:** An open write transaction in any database on the server hides new feed entries, so one feed read after an event proves nothing until `heldBack` is false. Kind: invariant. Destination: doc comment: `correlia_server/test/support/readable_feed.dart` `readableFeed`
- **C3:** Only tests pass `startupLimit`; the demo command keeps its default. Kind: invariant. Destination: doc comment: `correlia_server/tool/demo/private_server.dart` `DemoServer.startReady`

## Diagrams (FULL)

Test 5 with an older transaction open in another test file's database:

```mermaid
sequenceDiagram
    participant O as Other test file (own database)
    participant P as Shared PostgreSQL server
    participant S as Correlia server
    participant T as Test 5
    O->>P: begin, first write
    T->>S: two webhooks
    S->>P: commit two alerts
    S-->>T: both deliveries reach the receiver
    T->>S: feed(cursor)
    S-->>T: 0 entries, heldBack = true
    Note over T: Old code checks here and fails
    O->>P: commit
    T->>S: feed(cursor)
    S-->>T: 2 entries, heldBack = false
    Note over T: New code checks here
```

Test 6, the moment the old query can hit:

```mermaid
sequenceDiagram
    participant W as Waiting session
    participant L as PostgreSQL log
    participant H as blockedBy
    W->>W: waits for the lock, wait event = Lock
    W->>W: deadlock timer fires, wait event empty
    W->>L: still waiting for ...
    L-->>H: line seen
    H->>W: who blocks you?
    Note over H,W: pg_blocking_pids is right, wait_event_type is empty
    W->>W: wait event = Lock again
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Feed cursor in a test | The test | One test | New cursor from each page | The test's variable |

Nothing else is kept. The helper holds no state between calls.

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Server started by a test | It exits: the readiness wait stops with its output. It hangs: the readiness limit ends the wait with its output | None | n/a | The test fails |
| `readableFeed` | The call throws, or something is held back for good: the test's timeout ends it | None | Yes, it only reads | The test fails, naming the test |
| `blockedBy` | The waiter finishes first, or another session blocks it: it throws, as today | None | n/a | The test fails, naming both sessions |

A real hang now takes minutes to report instead of 30 or 60 s. That is the price of not failing a slow machine.

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Feed reads in `readableFeed` | One at a time, 100 entries per page | n/a | The test's guard | About 220 reads a second while held back, measured with one test. Each reader is one test |

**CI time.** No fix adds a fixed wait, so a normal run should take as long as before. That is an estimate; no CI run was measured. A read that is held back repeats until the other transaction ends, about 660 calls for a 3 s hold. Before the fix, that run failed.

## Flow & State Gaps (FULL)

- **More entries than one page.** These tests write at most a handful of alerts and read 100. The helper returns one page and does not follow `more`.
- **New activity during the loop.** Each read is a new snapshot. The tests have stopped writing by then, so the loop ends when the older transactions do.
- **A second older transaction starts during the loop.** It is younger than the test's entries and does not hide them.
- **A wake-up that never comes.** The test's guard ends it.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| `readableFeed` helper | yes | Three reads in two files need the same loop, and a single read fails or checks nothing | n/a |
| `startupLimit` parameter | yes | Tests 2 and 3 cannot be fixed without it | n/a |
| Optional start and stop limits in `output_process.dart` | yes | Test 5 starts its server under the same 60 s limit that failed test 4, and stops it under 30 s | n/a |
| A timeout for the whole `db` tier | no | Would cover about 48 more files, but the task limits this change to the six tests and those exposed like test 5 | The owner asks for it |
| Longer start limits in the other end-to-end tests | no | Same limit on scope | Another start fails at 60 s |
| An automated check that tests use the helper | no | The exposed tests are few and named in this design | A new test repeats the mistake |

## Proof

A pass alone proves nothing, so each fix is run with the failure forced, before and after. The builder makes the forced run fail on the old code first, then runs the same thing on the new code. Forcing edits are never committed.

| Test | Forced condition | Old | New |
|---|---|---|---|
| 1 | 35 s pause inside the test | Stops at 30 s | Passes |
| 2, 3 | This run's demo server paused for 65 s, one test at a time | `Server readiness expired` | Passes |
| 4 | This run's three servers paused for 65 s | `not ready in 0:01:00` | Passes |
| 5, first wake-up | A write transaction in a second test database, opened before the first webhook and held for 50 s | Times out at 30 s | Passes |
| 5, stop | Its server paused for 35 s when the test closes it | `still running 0:00:30` | Passes |
| 5, `server_restart` | A write transaction opened in a second test database just before the webhooks whose alerts the read must return (in test 5, after the first page). It ends 3 s after that read starts | Too few entries | Passes, after at least one page with `heldBack` true |
| The three wake-up waits | The same transaction, held for 50 s | Time out at 30 or 45 s | Pass |
| `icinga2_stream_secrets`, `basic_token_echoed_in_the_stream` | The same transaction, ended 3 s after the scan's read starts | Fails a temporary check that the scanned page is not empty | Passes the same check |
| `change_feed`, `page_limit` | The same transaction, held for 35 s | Stops at 30 s | Passes |
| 6, lock check | The delay library in experiments.md | Fails every time | Passes, and a fresh hit log shows the pause happened |
| 6, lease | 35 s pause before the pull starts | Stops at 30 s; with only a longer timeout, `Pull did not wait` | Passes |

Test 6 gets one more run on the new code: ask the second `blockedBy` call about its own waiter as the blocker, which is never true. It must still throw. That shows the shorter query can say no.

The temporary check in the stream-secrets run is not committed, because one caller of that scan writes no alert.

The transaction is opened in a database the test creates on the shared test server. No other PostgreSQL server is touched.

## Risks / Trade-offs

- [The demo tool has other limits: 60 s for each short helper step and 30 s for a server stop (`tool/demo/run_directory.dart:13`, `:299`). Tests 2 and 3 can still reach them.] → Named, not changed. The owner approved only the start limit. Neither limit covers a server start, which is the slow part.
- [The other tests in this change still start servers under the 60 s default, and stops allow 30 s.] → Outside this change. The report names it as a follow-up.
- [A real hang takes longer to show.] → Accepted; see Failure & Visibility.

## ADRs

- **In force, constraining this change:** 0017 (the feed's rule, unchanged), 0014 (Linux first; it supersedes 0013 and keeps the test tiers)
- **To record during apply:** none
