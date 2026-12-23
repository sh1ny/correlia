# Review

## Metadata

- **Round:** 2 of 2, 2026-12-23. PASS, no blockers.
- **Prior round:** Round 1, 2026-12-23, `e54ade6bd5`: REVISE, one blocker (B1).
- **Reviewer:** Opus 5.6. The coordinator ran both independent reviews and supplied the reports summarized here.
- **Reviewed:** Round 1 covered the plan, existing sign-in mail code and `mailer` 7.3.1 source. Opus ran 19 cases against a local mail server with made-up logins. These tested the library, not Correlia's planned implementation.
- **Scope of round 2:** Opus checked the fixes at `ae3fa14ea7` and their effects against the code, library source and earlier results. No new mail tests ran.

## Findings

### Critical (blocking)

**B1, closed in round 2.** The library's five-second reply limit broke E18. A server could accept mail after scanning it for seven seconds, but Correlia would already have rolled back the code. The probe failed after 5.1 seconds with the shorter limit and succeeded after 7.2 seconds with the proposed 15 seconds.

### Moderate

None open. Round 2 confirmed that remote mail still requires verified TLS and login, and that partial settings never select the catcher. The local path has no credentials and connects only to `127.0.0.1`.

### Suggestions

Round 1 recommended one send, fewer input checks and fewer duplicate tests. Round 2 confirmed the cuts, the remaining coverage, the missing-sender correction and all six fixed failure texts. It also suggested explaining the unsupported-login diagnostic, naming non-ASCII passwords in E14 and raising D3 alongside D1, D2 and D4 with the owner.

## Verdict

VERDICT: APPROVE

## Required Changes

None. Round 2 closed B1 and left only nonblocking notes.

CHANGES_APPLIED: n/a

## Rebuttals

- B1: D4 and tasks 3.1 and 3.2 give local and remote sends one 15-second wait. The planned test checks that seven seconds do not trigger a timeout.
- Round 1 suggestions: D1 to D3 and the test map remove the socket wrapper, redundant checks and duplicate cases. Packaging PR 4 owns the Compose follow-up. Provider policy remains an operator consideration.
- Round 2 notes: task 1.3 explains the diagnostic. E14 now states the password rule already in D2 and task 1.1. These wording edits follow the reviewer's instructions. The owner has not yet approved the build.
