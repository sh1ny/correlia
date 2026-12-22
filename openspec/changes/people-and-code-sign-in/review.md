# Review

## Metadata

- **Round:** 2 of 2
- **Prior round:** Round 1, APPROVE_WITH_CHANGES with `CHANGES_APPLIED: no`. Two blockers: C-1 (code calls could exhaust the connection pool) and C-2 (no working return to the previous bundle).
- **Reviewer:** cross-model CLI (Claude CLI, runtime model ID `claude-opus-5-6`)
- **Reviewed:**
  - **Design:** in `design.md`, D3, the T3 introduction and diagram, Proposed calls steps 2 and 4, Installation and migration, the Resource Bounds "OTP and SMTP" row, and the Flow & State Gaps opening.
  - **Specs:** `openspec/specs/evaluation-packaging/spec.md:118-143`, and a search of this change's evaluation-packaging delta for its headings and upgrade wording.
  - **Source:** `tool/evaluation/test/upgrade_test.dart:564-687`, `tool/evaluation/test/build-previous.sh`, `tool/evaluation/bundle/README.md:63-91`, the YAML parsing lines in `tool/evaluation/helper/credentials.go`, and the pool setting in `correlia_server/config/development.yaml:39`.
  - **Skill:** the row-lock section of `serverpod-database`.
- **Limits:** This was a read-only check of the design. No tests ran, and the regressions described below are not written yet. `git ls-files` was not available to confirm tracked status.

## Findings

### Critical (blocking)

None open.

**C-1. Concurrent code calls for one address could use every database connection: resolved.**

- **Lock behavior:** D3 (`design.md:45`) now uses `LockBehavior.noWait` for code requests, code entry and both first-admin calls. A busy row ends the transaction immediately. This is an existing library option that throws instead of waiting (`.claude/skills/serverpod-database/SKILL.md:102`), so it adds no new machinery.
- **Call steps:** Step 2 (`design.md:160`) covers both first-admin calls. Step 4 (`design.md:162`) covers `requestCode` and `signIn`. A busy row gives the same acknowledgement or ordinary refusal as other cases, so it does not reveal who is invited.
- **Original failure path:** Nine callers no longer hold connections while waiting for the first. They fail and release them, so the lock holder can get the second connection it needs to record the attempt.
- **Removal:** Removal and role changes still wait for the lock. The T3 introduction (`design.md:117`) and its diagram agree with this, as does the Flow & State Gaps opening (`design.md:197`).
- **Proof:** The Resource Bounds row (`design.md:191`) requires a test with more simultaneous requests and code entries for one address than the pool has slots. All must finish, and intake must accept an alert during contention. If the module itself exhausts the pool, work stops and the owner is asked.

**C-2. A refused upgrade could not return to the previous bundle: resolved, using existing PK27 instead of a new scenario B4.**

- **Same required behavior:** PK27 already covers old plugin work blocking a candidate before migrations, and requires that "the previous bundle can still finish the work" (`openspec/specs/evaluation-packaging/spec.md:135-138`). This change's evaluation-packaging delta contains only `ADDED Requirements`, so PK27 stays in force. B4 would have repeated that promise with this change's setup step added.
- **Setup-specific cause:** The design (`design.md:171`) now states that the previous helper rejects the extra keys. It requires a private copy of `.private/`, with the matching configuration and old bundle, before new setup. That copy goes back with the previous files if plugin work blocks the upgrade before migration. This extends the backup instruction already at `tool/evaluation/bundle/README.md:65`.
- **Complete regression:** The design requires new setup, refusal, return with the previous release's own helper, completion of the old work, then successful new setup and startup. The existing test already covers refusal at schema version 25 and the return (`upgrade_test.dart:602-629`), then replay, delivery and the later upgrade (`:630-687`). The design adds the missing setup steps and the real old helper.
- **Test gap closed:** The design forbids the substituted helper for this check. That matters because `build-previous.sh:15` copies today's packaging into the old checkout.
- **Boundary kept:** The return applies only before migration. The design rules out starting an old image on migrated volumes, consistent with the ban on in-place downgrade.

Mapping to PK27 fulfills the behavior Required Change 2 asked for, so B4 is not needed. The task list does not exist yet and must carry the full regression sequence in `design.md:171`. This finding does not claim owner approval of anything.

### Moderate

No new findings.

### Suggestions

**Prior deletion question:** answered in Round 1; these fixes add nothing to delete.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **C-1:** applied in D3, T3, Proposed calls steps 2 and 4, Resource Bounds and Flow & State Gaps. Re-checked.
2. **C-2:** applied in Installation and migration, with the PK27 mapping accepted in place of B4. Re-checked.

No further edits are required.

CHANGES_APPLIED: yes

## Rebuttals

- **C-1:** fixed (`design.md:45`, `:117`, `:160`, `:162`, `:191`, `:197`). Accepted by reviewer.
- **C-2:** fixed in the design (`design.md:171`). The author's alternative to B4, using existing PK27 and its extended regression, is accepted by reviewer.