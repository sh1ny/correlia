# Design

T = `tool/evaluation/test`. Line numbers refer to `93d70e40`.

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | No | One test and its existing helper |
| T2 State | No | None |
| T3 Concurrency | Yes | The helper must notice the end of its input while a step runs (`T/https_browser.mjs:114-117`). |
| T4 Boundaries | No | The commands between test and helper stay the same. |
| T5 Volume | No | One browser per test |
| T6 Risk | No | Test and guide text only. The error must not show the setup token or the code. |

TIER: FULL

## Context

- `click` waits for an element, measures it and then sends the mouse events (`T/https_browser.mjs:79-85`). `reply` then waits for the page's call without a limit (`:57-65`).
- The helper reads its input only between steps (`:114-117`), and the Dart teardown waits for its exit without a limit (`T/https_access_test.dart:295-298`).
- The person and the status sit at the right edge of the same row (`correlia_flutter/lib/main.dart:511-526`), so a shorter status word moves "Sign out" to the right.
- Commit 85e728a4 removed "Development only" from that row. Computed from the font at the test's 800 pixels, the old row was too long for one line, so "Sign out" had a line of its own and the status could not move it. This fits the start of the hangs. Nobody has run the old layout.

### Every click in the test

| Click | Can the page still move? |
|---|---|
| First "Sign out", after the first admin is created | **Yes.** The status is still "Connecting". D1 fixes it. |
| "Token from the server log" | No. The first-admin form does not depend on who is signed in (`main.dart:162-165`), pages open without a transition (`:194-207`), and the fonts are bundled. |
| "Your email address", "Email address" | No. Typing in a one-line field changes no layout. For the second sign-in the notice "You are signed out." and the form appear together (`main.dart:671-697`), and the test waits for the notice first. |
| "Send me a code", twice | No. The form moves only when it shows an error (`correlia_flutter/lib/src/sign_in_pages.dart:212-249`). |
| "Code", twice | No. The whole code form replaces the first form in one update (`sign_in_pages.dart:123-130`). |
| "Create the admin", "Sign in" | No. Same form, no error. |
| Last "Sign out", after the reload, the restart and the reconnect | No. The test first sees the alert `AfterSignOut`. The console shows a new row and sets "Live" in the same update (`correlia_flutter/lib/src/incident_feed_controller.dart:426-431`). |

The reload, the restart and the reconnect are followed by waits for text, not by clicks. After "Live", the counts in the tabs can still appear. By the same computation the row needs about 361 of 414 pixels then, so it stays on one line and the button stays in place.

## Decisions

### D1: Wait for "Live" in `enter`

- **Choice:** Add `await call('sees', ['Live']);` after the wait for "Signed in as" (`T/https_access_test.dart:330`). No other console text contains "Live".
- **Rejected:** Measure until the position is stable, or click again. The first is a guess about time, the second is a retry that would hide a real fault.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user (stated in the task)

### D2: Two minutes for each reply

- **Choice:** `call` waits at most two minutes for a reply. Then it fails with the command and its arguments. For `type` it shows only the field's label, because the text can be the token or the code. The same text replaces the reason when the helper ends early.
- **Why two minutes:** The slowest things a step can wait for are Chrome's start and the first page load, the page's own request limit of 20 seconds, and the console's timers of up to 10 seconds between reads or reconnects (`incident_feed_controller.dart:112`, `console_connection.dart:60-61`). The whole test takes about 25 seconds on GitHub, so two minutes for one step is about five times the whole test. `observe` in the same test already uses two minutes (`T/install.dart:651-659`). The limit is only a guard against a hang. It fires before the test's own eight minutes unless the earlier steps took more than six.
- **Rejected:** One minute, as the report suggests. A slow machine could reach it during Chrome's start, the first page load or a reconnect. A limit in the helper would not cover a helper that is stuck itself.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D3: The helper stops when its input ends

- **Choice:** Right after it starts Chrome, the helper opens its input, takes the line iterator and listens for `close`. On `close` it stops Chrome, waits for Chrome's exit and exits. The loop reads from that iterator. The existing `try`/`finally` stays for a step that throws.
- **Rejected:** Listen only once the commands start. A Chrome that never finishes starting would then still hang. The iterator must be taken at once, because lines that arrive before it exists are lost.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D4: The last resort stops the whole session

- **Choice:** Start the helper as `setsid node ...`. `setsid` replaces itself with node, so the process ID stays the same and names the session. The teardown closes the input with `.ignore()`, because a helper that is already gone must not add an error. It waits up to 10 seconds for the exit. When that limit expires, the teardown runs `pkill -KILL -s <pid>` and waits again. The limit must lead to the kill and never throw, so a plain `.timeout(...)` without `onTimeout` is wrong here. None of this fails the test, so a slow exit costs nothing and the original error stays the first one in the log.
- **Tried on this PC** with Chrome 159.0.8154.112 and a throwaway copy of the helper. When the input ended during a step, the old helper still ran after 15 seconds. The changed one was gone in under 0.1 seconds, and no Chrome process was left. With a helper that never exits, the session kill left no process either.
- **Rejected:** Kill only node: 15 Chrome processes stayed. Kill the process group: Chrome puts some of its processes in groups of their own.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D5: What the guides say about the warning

- **Choice:** Use this text in both guides. In `docs/systemd.md` it follows the paragraph that sends the reader to the log. In the Compose guide it goes under "Start again after a reboot or a crash".

  > From the second start on, the log says `The database does not match the target database`. If every entry under a table says `Missing Column` or `Missing Index`, this is expected and harmless. They exist. Correlia adds them itself, and the check does not know them. Any other entry, such as `Table "..." is missing`, is a real fault. In both cases, do not run the repair migration that the log suggests.

  The last point of "Before you install" in `changes/0.1.0.md`:

  > - After a restart the log warns that "The database does not match the target database". This is expected and harmless if it lists only `Missing Column` and `Missing Index` entries. Do not run the repair migration that it suggests.
- **Why the condition:** Serverpod logs the same headline for real damage. Only the entries differ. Checked in `serverpod_database` 4.1.0 (`lib/src/migrations/migration_manager.dart`, `lib/src/migrations/table_comparison_warning.dart`, `lib/src/extensions.dart`):

  | Entry in the log | Meaning |
  |---|---|
  | `Missing Column "..."`, `Missing Index "..."` | It exists in the database, but the model does not know it. |
  | `Table "..." is missing.` | The table is gone. |
  | `New Column "..." added.`, `New Index "..." added.` | It is gone from the database. |
  | `Column "..." mismatch:`, `Index "..." mismatch:` | It exists with a different definition. |

  Serverpod writes `Column` and `Index` with a capital letter, as the log of the earlier installation also shows. The review's wording had small letters, which a search of the log would not find.
- **Cause, checked:** Serverpod compares the database with its own model at every start, before Correlia's SQL steps run (`correlia_server/lib/src/runtime/serverpod_adapter.dart:67-79`), so the first start is clean. "Missing" in the list means missing from the model: Serverpod 4.1.0 calls `liveTable.like(table)`. The log of an earlier installation lists the column `alerts.silent_tombstone` and five indexes. All six come from Correlia's own steps (`correlia_server/schema/0007_icinga2_reconcile.sql:17-22`, `0018_pipeline_partitions.sql:947,954-955`). No other step changes a table of the model, so a sound database shows no other kind of entry. Serverpod only logs the result and starts. The packages contain no repair migration, so the option alone does nothing. A repair made with Serverpod's tools could drop these objects (`docs/ingest-pipeline.md:429-441`).
- **Rejected:** Name the column and the indexes. Pull request 181 adds one more of each.
- **Reversal cost:** low
- **Important:** yes, users see it
- **Chosen by:** user (the owner approved the message on 2026-12-27; the reviewer and the agent chose the words)
- **The condition:** The owner first approved the message without it. They approved the text with the condition later on 2026-12-27: "Use the corrected text about the database warning in the 0.1.0 release notes and guides? → Yes, use the new text (recommended)".

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Where to fix | The test | Fixed status width in the console | low | no | user |
| S2 | Database warning | Both guides and the release notes | Only the systemd guide | low | yes | user |
| D1 | Missed click | Wait for "Live" | Stable position, second click | low | no | user |
| D2 | Reply limit | Two minutes, step named, no secrets | One minute, limit in the helper | low | no | agent |
| D3 | End of input | Stop Chrome and exit at any time | Listen only during commands | low | no | agent |
| D4 | Last resort | Kill the helper's session after 10 seconds | Kill node or its group | low | no | agent |
| D5 | Guide text | Harmless only for `Missing Column` and `Missing Index`, no repair | List the objects | low | yes | user |

## Assumptions

- **A1:** The hangs on GitHub have the same cause. Not checked because their logs do not name the step. Depends on it: none. If a step hangs again in CI, the error names it.

## Carried constraints

- **C1:** A click needs a page that no longer moves, because the helper measures first and clicks later. Kind: invariant. Destination: doc comment: `tool/evaluation/test/https_browser.mjs` `click`

## Diagrams (FULL)

```mermaid
sequenceDiagram
  participant D as Dart test
  participant N as node helper
  participant C as Chrome
  D->>N: press "Sign out"
  N->>C: click
  Note over D,N: no reply for two minutes
  D->>D: fail, naming the step
  D->>N: close the input
  N->>C: stop
  C-->>N: exit
  N-->>D: exit
  Note over D,C: after 10 seconds without an exit, pkill the session
```

## State & Ownership (FULL)

None. The test owns the helper, and the helper owns Chrome.

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| A step | No reply: the test fails after two minutes | None | No retry | The CI log names the step |
| Helper | Exits early: the test fails at once with the same text | None | No retry | The CI log, with node's error |
| Chrome or helper does not stop | The teardown kills the session after 10 seconds | None needed | Yes | Nobody. The profile folder is deleted anyway. |
| Dart test is killed | The input ends, so the helper stops Chrome | None needed | Yes | Nobody |

## Resource Bounds (FULL)

One step at a time, two minutes each. The teardown adds at most 10 seconds before the kill.

## Flow & State Gaps (FULL)

If the input ends while Chrome is still starting, the helper stops Chrome and can print node's `Invalid URL` error. The test has failed by then, and its own error comes first.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Limit for each reply | Yes | Without it nobody learns which step hung | None |
| Stop at the end of input | Yes | The job otherwise runs for an hour | None |
| Session kill | Yes | A stuck helper would hang the teardown again. No library is needed: `setsid` and `pkill` are standard on Linux. | None |
| Trace of every step, position log | No | The named step is enough for the next diagnosis | A CI hang at another step |
| Second click or retry | No | It would hide a fault | None |

## Risks / Trade-offs

- GitHub had a second cause. → The next hang fails within minutes and names its step. A step other than "Sign out" goes to the coordinator before the release.

## ADRs

- **In force, constraining this change:** none
- **To record during apply:** none
