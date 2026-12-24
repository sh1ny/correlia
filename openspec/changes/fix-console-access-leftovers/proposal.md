# Proposal

## Why

Reviews of pull request 158 left six small notes open. Three places in the docs and the lab script tell people something that is no longer true, so a person who follows the evaluation README can end up without sign-in codes. `./setup` prints the same outdated start command. Two tests pass although the behaviour they name is broken.

These are leftovers of `signed-in-console-access` in M4. This change advances no exit criterion of M4, and nothing in it needs a check by the owner before the milestone close.

## What Changes

- **Evaluation README (two notes).** Every command that stops, removes or starts the whole stack uses `compose.mail.yaml` as well. This includes the four such commands in the upgrade and restore steps, which the notes did not name.
- **Setup message.** `./setup` prints the start command that the README gives, with both files. The owner added this during the build (S3).
- **Console feed guide.** It says that a server that is still starting refuses reads and new streams, and that an open list tries again.
- **Lab script.** A refused `snapshot` asks for a viewer, operator or admin. A refused `status` keeps its message.
- **Test for a call of the wrong kind.** Only the kind differs from the listed call, in both directions.
- **Test for the prompt end of a list.** Two new database tests, one for signing out and one for removal, run with the timed check standing still. Only the prompt end can end the list there.

The only shipped change is the text that `./setup` prints. No setting, spec or CI file changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. The tests prove AC3 and AC6 of `call-access` as they are written today. `.openspec.yaml` sets `skip_specs: true`.

## Impact

| File | Lines added | Lines removed |
|---|---:|---:|
| `tool/evaluation/bundle/README.md` | 9 | 9 |
| `tool/evaluation/bundle/setup` | 1 | 1 |
| `docs/console-feed.md` | 4 | 2 |
| `docs/verification/m2-real-feeds/drive.py` | 6 | 4 |
| `correlia_server/test/db/sign_in_registry_test.dart` | 35 | 23 |
| `correlia_server/test/db/feed_watermark_test.dart` | 60 | 0 |

`changes.patch` in this folder holds all of it. The plan has seven tasks in two groups and no spec change. With the planning files, the pre-ship review prompt should stay under 20,000 tokens.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: One small pull request for the six notes

- **Choice:** Fix all six notes in their own pull request.
- **Rejected:** Leaving them for a later change.
- **Reversal cost:** low
- **Important:** yes, it changes instructions that users read.
- **Chosen by:** user ("What about the six small review notes? -> Own small pull request", 2026-12-24)

### S2: What stays out, and what the change defends against

- **Choice:** Not in this change: an email address instead of a long ID for who acted, the time limits in issue 154, tests that read docs pages (issue 157), and any other cleanup. The change defends against a person who follows the README and then cannot sign in, and against a test that passes while the behaviour it names is broken. It does not defend against anyone with access to the server.
- **Rejected:** Correcting other outdated text in the same pull request, which would no longer be small.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent (the coordinator, in the brief for this change)

### S3: The start command that setup prints

- **Choice:** `tool/evaluation/bundle/setup` prints `docker compose -f compose.yaml -f compose.mail.yaml up --wait`, as the README says. Nothing else in the script changes.
- **Rejected:** Leaving the old command, which starts the stack without the mailbox.
- **Reversal cost:** low
- **Important:** yes, it adds to the approved scope.
- **Chosen by:** user ("Also fix the start command that ./setup prints, in this pull request?" -> "Yes, fix it here (recommended)", 2026-12-24)
