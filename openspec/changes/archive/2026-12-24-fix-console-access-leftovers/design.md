# Design

## Triage

The only shipped change is the text of one line that `./setup` prints. The change also edits three text passages, the wording of one message in a lab script, and two test files.

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components (new component, or 3+ with directed relationships) | no | Nothing is added outside two existing test files |
| T2 State (persistent state, caches, 3+ state machine) | no | No stored or cached state changes |
| T3 Concurrency (background work, workers/isolates, async, retries) | no | The timed check and the feed poller stay as they are. The new tests only use the clock parameter that the poller already has (`correlia_server/lib/src/feed/feed_watermark_subsystem.dart:20`) |
| T4 Boundaries (data format, migration, shared interface, IPC, external) | no | No call, format or setting changes. The line that `./setup` prints (`tool/evaluation/bundle/setup:28`) is text for a person. No script or test in the repository reads the start command from it: the one test that checks this output looks for the console address (`tool/evaluation/test/credentials_test.dart:45`), and that stays |
| T5 Volume (grows without a fixed bound) | no | Nothing grows |
| T6 Risk (security, money, data loss, unrecoverable user data) | no | Who may call what stays the same. The tests get stricter, and the README's warning not to delete volumes stays (`tool/evaluation/bundle/README.md:42`) |

TIER: LIGHT

## Context

**README.** A normal start uses `compose.yaml` and `compose.mail.yaml` (`tool/evaluation/bundle/README.md:17`, `:72`), and the README asks for both files with `stop` and `down` too (`:75`). These commands leave the mailbox out: `:31`, `:38-39`, both in `:63`, and in the upgrade and restore steps `:135`, `:140`, `:177` and `:212`. In a small Compose project, `stop` and `down` without the second file left the second container running (`openspec/changes/fix-console-access-leftovers/experiment.md`, "Compose").

**Setup.** The script's last line prints `Start with: docker compose up --wait` (`tool/evaluation/bundle/setup:28`). That starts the stack without the mailbox.

**Startup.** `docs/console-feed.md:50-51` says that streams opened during startup are kept. The endpoint checks readiness before it opens a stream (`correlia_server/lib/src/endpoints/alert_console_endpoint.dart:31-33`), and every list read does the same (`correlia_server/lib/src/people/people.dart:40-43`). Until the server is ready, the check throws `ConsoleAccessDeniedException` with `server_starting` (`correlia_server/lib/src/people/sign_in_runtime.dart:28-30`). An open list treats that as an outage and not as a refusal (`correlia_flutter/lib/src/console_connection.dart:41-57`) and tries again after a delay (`correlia_flutter/lib/src/alert_feed_controller.dart:185-205`). A page opened during startup does not retry. It asks the reader to reload (`correlia_flutter/lib/main.dart:269`). So the new text speaks only of a list that is already open.

**Lab script.** `status` and `snapshot` share one refusal message (`docs/verification/m2-real-feeds/drive.py:107-108`, `:187-190`). The access table gives the lists to a viewer and the Icinga status to an operator (`docs/sign-in.md:137-138`, `openspec/specs/call-access/spec.md:18-21`).

**Wrong kind.** The server looks a call up by module, endpoint and name in one list for calls and another for streams (`correlia_server/lib/src/people/sign_in_module.dart:137-139`). Today's test registers a stream under the name `get (stream)` (`correlia_server/test/db/sign_in_registry_test.dart:151-152`), which is in neither list, so the name alone gets it removed.

**Prompt end.** Two things end an open list. Serverpod does it at once when a session is revoked, and the timed check does it after 30 seconds (`correlia_server/lib/src/feed/feed_watermark_subsystem.dart:171-178`, `:191`). Serverpod only watches the session because the endpoint sets `requireLogin` (`correlia_server/lib/src/endpoints/alert_console_endpoint.dart:11-12`). The e2e test waits until the list is over and does not look at what ended it (`correlia_server/test/e2e/call_access_e2e_test.dart:444-446`, `:453-456`). Its client gets the same closed connection in both cases (`openspec/changes/fix-console-access-leftovers/experiment.md`, "What a client can see").

Existing cheaper tests cover the timed check with a hand-moved clock (`correlia_server/test/unit/feed/live_access_test.dart:173-202`). None covers the prompt end.

## Decisions

### D1: Test the prompt end in the server process, with the timed check standing still

- **Choice:** Two tests in `correlia_server/test/db/feed_watermark_test.dart`. Each opens a list over a real connection to a real server and database, with a `FeedWatermarkSubsystem` whose `elapsed` always returns zero. The first wake-up proves that the list is open and was let in. Then the person signs out, or an admin removes them, and one more activity entry is written. The client must see the connection close. A list that is still open reports the entry instead, so a broken prompt end fails the test at once and not through a time limit. Each test clears `activity` before its first entry, as the older tests in the file do (`correlia_server/test/db/feed_watermark_test.dart:22`, `:72`). Without that, an open transaction of another test can cause a second wake-up and fail a correct run (`openspec/changes/fix-console-access-leftovers/experiment.md`, "An open transaction elsewhere").
- **Rejected:** Changing the e2e test. Its server is a separate process, so the test can only set the clock through a new test-only option in shipped code. Reading the server's log for the timed check's error needs no option, but on a slow machine that check could come first and turn a correct run red.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

The e2e test stays as it is. It still proves that a list ends in a real installation, on the same server and on another one.

### D2: Put the wrong kind under the listed names of the alert list

- **Choice:** In the test's later registrations, `alertConsole.snapshot` becomes a stream and `alertConsole.wakeUps` becomes a plain call. Both names are listed there with the other kind (`correlia_server/lib/src/people/sign_in_module.dart:78`, `:103`). Each connector also carries the listed name itself, as generated ones do, so a check that reads the connector's own name cannot drop them for that. The test expects the server to drop exactly these two and to refuse both when called. `alertConsole.feed` stays, so the endpoint does too.
- **Rejected:** Using `me.get`, because the same test needs the real one (`correlia_server/test/db/sign_in_registry_test.dart:209`).
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D3: Name both files in each README command

- **Choice:** Write `-f compose.yaml -f compose.mail.yaml` in each command that acts on the whole stack. Where the old release may not have the file (`tool/evaluation/bundle/README.md:135`, `:212`), keep the plain command and add the other one for releases that do. Leave commands alone that name their services or only read (`:49`, `:59`, `:85`, `:129`, `:134`, `:151-152`, `:199`), because the mailbox does not change what they do.
- **Rejected:** Setting `COMPOSE_FILE` in a shipped `.env` file. It would shorten every command, but it changes the shipped bundle.
- **Reversal cost:** low
- **Important:** no, the README already tells people to pass both files.
- **Chosen by:** agent

### D4: Print the README's start command from setup

- **Choice:** Change only the command text in `tool/evaluation/bundle/setup:28` to `docker compose -f compose.yaml -f compose.mail.yaml up --wait`. Add no test for this line.
- **Rejected:** Pointing to the README instead of printing a command.
- **Reversal cost:** low
- **Important:** no, the owner decided the change itself (S3).
- **Chosen by:** agent (the coordinator, in the instruction for S3)

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | One small pull request | All six notes | Leaving them for later | low | yes | user |
| S2 | What stays out | Email for who acted, issues 154 and 157, other cleanup | Correcting other outdated text too | low | no | agent |
| S3 | Setup message | Print the start command with both files | Leaving the old command | low | yes | user |
| D1 | Prompt end | Two database tests with the timed check standing still | An option in shipped code; reading the server's log | low | no | agent |
| D2 | Wrong kind | Swap the kinds of two listed names | Using `me.get` | low | no | agent |
| D3 | README commands | Both files in each whole-stack command | `COMPOSE_FILE` in a shipped file | low | no | agent |
| D4 | Setup message | Change the command text only, no test | Pointing to the README | low | no | agent |

## Assumptions

None

## Carried constraints

- **C1:** A client cannot tell the prompt end of a list from the timed check, so a test of the prompt end has to stop the timed check. Kind: invariant. Destination: doc comment: correlia_server/test/db/feed_watermark_test.dart the frozen `elapsed` in `ends a live list without a timed check`
