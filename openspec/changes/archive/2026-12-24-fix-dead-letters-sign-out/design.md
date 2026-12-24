# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components (new component, or 3+ with directed relationships) | no | One script and one test file (`tool/evaluation/bundle/dead-letters:1-99`) |
| T2 State (persistent state, caches, 3+ state machine) | no | The script keeps nothing between runs. The session token stays in memory (`tool/evaluation/bundle/dead-letters:82-96`) |
| T3 Concurrency (background work, workers/isolates, async, retries) | no | One request at a time, no retry (`tool/evaluation/bundle/dead-letters:22-34`) |
| T4 Boundaries (data format, migration, shared interface, IPC, external) | no | The calls to the server stay as they are |
| T5 Volume (grows without a fixed bound) | no | One page or one replay per run (`tool/evaluation/bundle/dead-letters:55-67`) |
| T6 Risk (security, money, data loss, unrecoverable user data) | yes | The warning tells a person that their session may still be open (`tool/evaluation/bundle/dead-letters:87-89`) |

TIER: FULL

## Context

`call` turns every connection error into `Failed('Correlia did not answer. ...')` (`tool/evaluation/bundle/dead-letters:31-32`). The sign-out runs in a `finally` block (`:86-89`). When it raises, the warning at `:88-89` is skipped, and the new error replaces the one from `run`. The handler at `:92-93` then prints only the new message. Ctrl-C during the sign-out also skips the warning, and exits with 130 (`:94-95`).

A sign-out answered with something other than 200 already gives the warning and exit code 1 (`:87-91`). No test covers it.

`read_code` calls `getpass` when standard input is a terminal (`:38`). Nothing catches the `EOFError` that Ctrl-D causes there. An empty line from a pipe gets a short message (`:39-40`).

Existing tests cover a confirmed sign-out, against a real server:

- The Docker install runs the shipped script (`tool/evaluation/test/install.dart:191-232`). Its suite checks exit code 0 and that standard error holds nothing else (`tool/evaluation/test/upgrade_test.dart:733-734`, `:756-758`).
- The M2 lab test runs a copy of the script with the port replaced (`correlia_server/test/e2e/m2_lab_dead_list_e2e_test.dart:22-38`). It checks that a listing (`:113`) and a refused viewer (`:126-131`) both end their session.

The M2 verification driver also calls the script (`docs/verification/m2-real-feeds/drive.py:149-150`). None of these makes a sign-out fail.

The script always calls 127.0.0.1:18080 (`tool/evaluation/bundle/dead-letters:15`, `:26`).

`experiment.md` has the test in full, its results on today's script, and the results with each part of the fix broken.

## Decisions

### D1: What the person sees

- **Choice:** After a dropped sign-out the warning appears and an earlier error stays visible. Ctrl-D at the code prompt no longer prints a Python error.
- **Rejected:** Leaving the script as it is.
- **Reversal cost:** low
- **Important:** yes, it changes what users see.
- **Chosen by:** user ("Fix the small leftovers in the script and docs? → Own small PR, alongside PR 4 (recommended)", 2026-12-24). The text above that question said: "If the connection drops while the new `./dead-letters` script signs out, it doesn't warn that the session may still be open. It can also hide the real error." and "Pressing Ctrl-D at its code prompt prints a Python error."

Both message texts and exit code 1 are what main has today, so they are not decisions. `experiment.md` shows exit code 1 in all of these cases on today's script.

### D5: Catch the errors where they happen

- **Choice:** Around the sign-out call, catch `Failed` and `KeyboardInterrupt` and treat both as not signed out. The existing warning and exit code then apply, and Python raises the earlier error from `run` again after the `finally` block. A completed replay is not put in doubt, because the warning replaces "Correlia did not answer. List the failures again before you repeat a replay." there. In `read_code`, catch `EOFError` and treat it as an empty code.
- **Rejected:** Moving the sign-out out of `finally` and collecting errors in variables. It restructures `main` for the same result. Also rejected: giving `call` a second message for the sign-out. The message would still replace the earlier error.
- **Reversal cost:** low
- **Important:** no, D1 and D6 hold the parts that users see.
- **Chosen by:** agent (the coordinator asked that a completed replay is not put in doubt; the planner chose how the script catches the errors)

The changed parts of the script:

```python
    try:
        code = getpass.getpass('Code: ') if sys.stdin.isatty() else sys.stdin.readline()
    except EOFError:
        code = ''
```

```python
        finally:
            try:
                signed_out = call('serverpod_auth_core.status/signOutDevice', {}, token)[0] == 200
            except (Failed, KeyboardInterrupt):
                signed_out = False
            if not signed_out:
```

### D6: Ctrl-C

- **Choice:** Ctrl-C during the sign-out gives the warning, still shows an earlier error and ends with exit code 1. Ctrl-C earlier in the run keeps exit code 130, also when the sign-out after it fails. In that case the warning appears too, which follows from D1.
- **Rejected:** The warning with exit code 130. Leaving Ctrl-C as it is, with no warning.
- **Reversal cost:** low
- **Important:** yes, it changes what users see and an exit code that another script could read.
- **Chosen by:** user ("What should Ctrl-C do while ./dead-letters is signing out?" → "Warn, end with code 1", 2026-12-24). The text above that question said: "you see the warning, and an earlier error still shows" and "If you press Ctrl-C earlier, while it lists or replays, the exit code stays 130 in all three."

An earlier Ctrl-C keeps 130 because Python raises it again after the `finally` block, before the script reaches `raise SystemExit(1)`.

### D2: Test the shipped script as its own process, against a fake server in the test

- **Choice:** A new `tool/test/dead_letters_test.dart`. Each test starts an `HttpServer` on a free port and runs the shipped file with `python3`. A few lines of Python start the file as the main program and send every connection it opens to that port instead (`socket.create_connection`, which `http.client` uses). The file itself is unchanged. Each sign-out test also checks the exact list of requests, with exactly one sign-out, sent with the session's token. After a failure, the teardown stops the script and waits until it has exited, in the terminal test too. The tests never use port 18080, so a running evaluation install is not in the way and gets no request. For Ctrl-D, Python's `pty` module gives the script a real terminal. `mise run check` already runs this folder (`mise.toml:160`), and CI runs that task in the job "Check gate" (`.github/workflows/ci.yml:58-59`).
- **Rejected:** An address option or environment variable in the script, which the brief rules out. A copy with the port replaced, as in the M2 lab test, because that is not the shipped file. A private network namespace, which needs a system setting changed on the CI runner (`.github/workflows/ci.yml:143-144`). Listening on 18080 in the test, which fails while an install runs. The Docker suite, which cannot make a real server drop the sign-out.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

The tests wait for events: the request that arrives, the prompt that appears, the process that exits. The only time limit in the test file is a five-minute guard. The shipped script keeps its own 30 seconds per request (`tool/evaluation/bundle/dead-letters:26`). The redirect lifts that limit for the fake server, so a slow machine cannot fail a test (pre-ship review round 1).

### D3: Mark R23 in its own row

- **Choice:** Keep the row and its Choice cell. Add to the end of its Reason cell: "Partly superseded by ADR 0047: change 1c of M4 retired the two operator credential files on 2026-12-23. Alert sources keep their own credentials". API keys still come with M4b change 1.
- **Rejected:** Rewriting the Choice cell, which would change what was decided. A new row, because rows belong to roadmap runs (`openspec/strategy.md:94`) and this is not one.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

The wording follows the ADR index, which keeps an entry and adds "Partly superseded by 0046: ..." (`openspec/architecture.md:316`). ADR 0047 names the two settings that Correlia no longer reads and says that alert sources keep their credentials (`docs/adr/0047-signed-in-operators.md:48-53`).

### D4: Edit the Purpose in the main spec

- **Choice:** During the build, change the first words of `openspec/specs/dead-letter-operations/spec.md:4` from "Let an authorized machine inspect" to "Let a signed-in operator or admin inspect". The rest stays.
- **Rejected:** A delta file with a Purpose. The schema says that a delta's Purpose is ignored for an existing capability and that the main spec is edited directly (`openspec/schemas/specwright/schema.yaml:208-212`).
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

The sentence in `docs/ingest-pipeline.md:532-533` becomes "No message includes the ID of the person who acted, note text or request key." The message builder has no field for who acted (`correlia_server/lib/src/output/incident_snapshot.dart:23-42`).

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | One small pull request | The five leftovers, next to sign-in pull request 4 | Adding them to pull request 4 | low | yes | user |
| S2 | Two follow-ups stay out | Email lookup, issue 154 | Doing either one here | low | no | user |
| S3 | No other cleanup | Only the five leftovers | Every outdated mention at once | low | no | agent |
| D1 | What the person sees | The warning after a dropped sign-out, the earlier error kept, no Python error on Ctrl-D | Leaving the script as it is | low | yes | user |
| D5 | How the script does it | Catch the failed or interrupted sign-out and the missing code where they happen; a completed replay is not put in doubt | Restructuring `main`; a second message in `call` | low | no | agent |
| D6 | Ctrl-C | During the sign-out: warning and exit code 1. Earlier: exit code 130 | Exit code 130 in both cases; leaving it as it is | low | yes | user |
| D2 | The tests | The shipped file as a process, connections sent to a fake server in the test | A script option; a copy with the port replaced; a network namespace; port 18080; the Docker suite | low | no | agent |
| D3 | R23 | A note at the end of its Reason cell | Rewriting the choice; a new row | low | no | agent |
| D4 | The Purpose | A direct edit of the main spec | A delta file | low | no | agent |

## Assumptions

None

## Carried constraints

- **C1:** An unconfirmed sign-out never replaces an earlier error or puts a completed replay in doubt. Kind: invariant. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: Say how a maintenance run ended
- **C2:** Ctrl-C during the sign-out ends with 1. Ctrl-C before it ends with 130, whatever happens to the sign-out. Kind: invariant. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: End an interrupted maintenance run
- **C3:** The script has no setting for its address. The tests redirect its connections instead. Kind: deliberate gap. Destination: doc comment: tool/test/dead_letters_test.dart `_redirect`

## Diagrams (FULL)

None. T6 is the only trigger that applies.

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| The session | the server | until sign-out or expiry | the script asks for sign-out once per run | the server |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Sign-out request | dropped, refused or interrupted: the session may still be open | it expires | no retry is built | the person, from the warning and exit code 1, or 130 if they pressed Ctrl-C before the sign-out |
| Replay request | dropped: the replay is in doubt | the person lists the failures again | only after listing | the person, from the existing message |
| Code prompt | Ctrl-D: no code | run the script again | yes, nothing happened | the person, from the existing message |

## Resource Bounds (FULL)

Nothing new. Each request keeps its limit of 30 seconds (`tool/evaluation/bundle/dead-letters:26`).

## Flow & State Gaps (FULL)

- The connection drops during the replay and again during the sign-out: the warning comes first, then "Correlia did not answer. List the failures again before you repeat a replay." That advice is right here, because the replay is in doubt.
- The sign-out succeeded on the server but its answer was lost: the warning appears although the session is closed. The script cannot tell the two apart.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Catching a failed or interrupted sign-out | yes | Otherwise nobody is told that the session may still be open | none |
| Retrying the sign-out | no | The warning tells the person, and the session expires | People often see the warning on a working install |

## Risks / Trade-offs

- [The redirect depends on `http.client` using `socket.create_connection`] → If that changes, the script contacts 18080 instead, and all nine tests fail because the fake server never sees the expected calls.
- [The tests need `python3`] → The script needs it too. Other CI jobs already call it on the same runner image (`.github/workflows/evaluation-build.yml:86`, `:14`).

## ADRs

- **In force, constraining this change:** 0044, 0047
- **To record during apply:** none
