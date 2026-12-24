# Proposal

## Why

`./dead-letters` can hide what happened. When the connection drops while it signs out, it prints one message about a replay in doubt. It does not say that the session may still be open, and it drops an earlier error such as "Correlia refused". Ctrl-D at the code prompt prints a Python traceback. Three lines in the docs and specs still describe the machine access that pull request 155 removed.

These are leftovers of M4 change 1c, `signed-in-operators`. This change advances no exit criterion of M4. The owner's console check stays at the milestone close, because this script is not part of the console.

## What Changes

- Whenever the script cannot confirm its sign-out, it warns that the session stays valid, still shows an earlier error, does not put a completed replay in doubt, and exits with 1.
- Ctrl-D at the empty code prompt gives the message that an empty code already gets, and exit code 1.
- New tests run the shipped script against a small fake server. They cover a sign-out that is dropped, refused or interrupted, an interrupted replay, and Ctrl-D in a real terminal.
- Ctrl-C during the sign-out gives the same warning and exit code 1 instead of 130. Ctrl-C earlier in the run keeps exit code 130.
- Correct three outdated lines: `docs/ingest-pipeline.md:532`, decision R23 in `openspec/strategy.md:129`, and the Purpose in `openspec/specs/dead-letter-operations/spec.md:4`.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `evaluation-packaging`: add two requirements for how a run of the maintenance recipe ends: one when it cannot sign out or gets no code, one when the operator interrupts it.

The Purpose of `dead-letter-operations` changes too. None of its requirements do, so it has no delta file (design D4).

## Impact

| File | Change | Lines added and removed, about |
|---|---|---:|
| `tool/evaluation/bundle/dead-letters` | the two fixes | 10 |
| `tool/test/dead_letters_test.dart` | new, nine tests | 210 |
| `docs/ingest-pipeline.md` | one sentence | 4 |
| `openspec/strategy.md` | the Reason cell of R23 | 2 |
| `openspec/specs/dead-letter-operations/spec.md` | the Purpose | 2 |

Archiving also adds the two requirements to `openspec/specs/evaluation-packaging/spec.md`. The API, the server, dependencies, CI files and the bundle README do not change.

The plan has seven tasks in two groups, one changed capability and no new one. The code, test and doc lines above are about 10 kB. With the planning files, the pre-ship review prompt should stay under 25,000 tokens.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: One small pull request for the five leftovers

- **Choice:** Fix the two script faults and correct the three lines, in their own pull request next to `signed-in-console-access`.
- **Rejected:** Adding them to sign-in pull request 4, which would mix them with an access change.
- **Reversal cost:** low
- **Important:** yes, it changes what users see.
- **Chosen by:** user ("Fix the small leftovers in the script and docs? → Own small PR, alongside PR 4 (recommended)", 2026-12-24)

### S2: Two follow-ups stay out

- **Choice:** Not in this change: looking up or showing an email address for who acted, and the time limits that remain in other tests (issue 154).
- **Rejected:** Doing either one here.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user ("Show an email instead of a long ID in the console for who acted? → Own change after PR 4 (recommended)" and "What should happen with the time limits that remain in other tests? → File an issue for later (recommended)", both 2026-12-24)

### S3: No other cleanup, and what the change defends against

- **Choice:** No other cleanup in the script, tests, docs or specs. The change defends against a person who is not told that their session may still be open, an error that hides what really happened, and a fix that passes its test without checking the behaviour. It does not defend against someone who controls this computer or its server.
- **Rejected:** Correcting every outdated mention in the same pull request, which would no longer be small.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent (the coordinator, in the brief for this change)
