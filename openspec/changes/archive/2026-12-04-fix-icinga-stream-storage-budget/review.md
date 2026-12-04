I've checked all three round-2 required changes against the design, the release notes and the cited code; the review follows.

# Review

## Metadata

- **Round:** 3
- **Prior round:** Round 2 APPROVE_WITH_CHANGES. No Critical findings were open. It raised three new Moderate findings (M1 clock-advance method, M2 clock inventory, M3 per-row headroom and the E2E budget) and three Suggestions. Required Changes 1–3 were outstanding. Round 1 was REVISE (C1–C3, M1–M6); round 2 found all of those resolved.
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5)
- **Reviewed:**
  - Change artifacts: `openspec/changes/fix-icinga-stream-storage-budget/{design.md,proposal.md,review.md}`.
  - Source, to check the newly cited ranges: `correlia_server/lib/src/ingest/icinga2/stream/stream_holder.dart:130-199` plus the `_watch` uses at :362, :424, :447 and :488, `stream_holder.dart:273`, `supervisor.dart:168-169,181`, `lease.dart:169`, and `read_timing.dart:4`.
  - Scope: only the numbered Required Changes from round 2, as instructed. All other dispositions are carried forward unchanged.

**Round 1 disposition (unchanged from round 2):**

| Finding | Status |
|---|---|
| C1 | Resolved. The day-scale gap it left was round-2 M1, which is now resolved below. |
| C2 | Resolved |
| C3 | Resolved by owner-approved D2 |
| M1 | Resolved for SQL. The remaining Dart paths were round-2 M2, which is now resolved below. |
| M2–M6 | Resolved |
| S1 | Not adopted (acceptable) |
| S2, S3 | Adopted |

**Round 2 disposition:**

| Finding | Status | Evidence |
|---|---|---|
| M1 | **Resolved by Required Change 1** | See RC1 below. |
| M2 | **Resolved by Required Change 2** | See RC2 below. |
| M3 | **Resolved by Required Change 3** | See RC3 below. |
| S1 | Adopted | design.md:148 now says raw replay "checks both the logical ceiling and the physical projection". This keeps ADR 0035's rule that queue age alone does not block replay. |
| S2 | Adopted | design.md:85 now reads `Failed --> Released: expiry changes no byte charge`. |
| S3 | Adopted in the design | design.md:138 says to document that the offline cutover setting covers both stopped-writer steps. The `schema_steps.dart:136` comment itself is updated during apply. |

Adopting S1–S3 clarifies wording that this review already examined. It does not change the substance, so it does not void the verdict.

**Required Change checks:**

**RC1 (design.md:150 in round 2; now design.md:151): applied.**
- The two-option sentence is gone. A grep of the change directory finds "idle interval" and "end the idle subscription" only in review.md.
- The new text does each required step:
  - It settles and acknowledges earlier work first.
  - It stops the supervisor normally and waits for the lease release. The cited `stream_holder.dart:191` is `statuses.stopAndRelease(lease)`, reached only when `_lost` is false (:177).
  - It advances the clock, restarts the supervisor and waits for the new leased connection and its initial sync to settle.
  - It derives the scripted Icinga timestamps from the manual clock.
  - While a lease is live, it moves the clock at most 10 seconds per step and waits for each scheduled renewal commit. That matches the 10 s renewal schedule (`stream_holder.dart:67`) and fits inside the 20 s local deadline (`lease.dart:169`).
  - It keeps the candidate's total blocked time under the 30-second deadline. That is `readerBlockedLimit` at `read_timing.dart:4`.
- The 10-second rule now sits after the candidate sentence instead of being stated first, but it still applies whenever a lease is live. The meaning is unchanged.

**RC2 (design.md:149 and :146 in round 2; now design.md:150 and :147): applied.**
- The inventory now lists `stream/supervisor.dart` with the stopwatch at :169 and the revision timer at :181, which match `supervisor.dart:169,181`. It also lists `stream/stream_holder.dart` with the request timestamp at :273 and the sync interval at :424/:447, which match. Finally it lists `stream/sync_progress.dart`.
- The text requires every exercised wall-time, monotonic and scheduling seam to come from the manual clock. It uses the real supervisor and serves the per-connection objects query from fixture objects, settling that sync before each measured phase.
- design.md:147 now says "carry a storage-specific admission result to the holder's paused stream status (`stream_holder.dart:136-138`)". That range is the `atCapacity` → `paused` branch. A grep finds no remaining "reader's paused".

**RC3 (Resource Bounds, Release Notes, and the E2E budget at design.md:150 in round 2): applied.**
- **Resource Bounds (design.md:136):**
  - Each pending row needs 16 MiB plus its body.
  - Headroom divided by that per-row charge bounds how many rows can be admitted together, using the smaller of the logical and projected headroom. That is equivalent to the required formula and slightly tighter.
  - The example of about 540 rows at 10 GiB and 85% is right: 8,704 MiB ÷ 16 MiB ≈ 544.
- **Release Notes → Changed (proposal.md:59):** a matching operator-facing line is present. Editing the Release Notes section does not void the verdict.
- **E2E budget (design.md:152):** it keeps real database-size coverage in `ingress_pressure_e2e_test.dart:352-415`. The budget at :361 must leave at least one candidate's `pipelineFanoutLimit` plus body above the post-drop sample for the recovery assertions at :400-410.

## Findings

### Critical (blocking)

None open.

### Moderate

None open. Round-2 M1–M3 are resolved by Required Changes 1–3.

### Suggestions

None new.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **design.md:150 (round 2).** Replace the two day-scale clock-advance options with the stop, release, advance and restart sequence, including the 10-second step limit and the 30-second blocked-time limit. **Applied:** design.md:151.
2. **design.md:149 and :146 (round 2).** Add `supervisor.dart`, `stream_holder.dart` and `sync_progress.dart` to the clock inventory with manual-clock seams, and send the storage reason to the holder's paused status. **Applied:** design.md:150 and :147.
3. **Resource Bounds, Release Notes → Changed, and the E2E budget.** Quantify the per-pending-row headroom and require the readiness E2E budget to leave room for one candidate. **Applied:** design.md:136, proposal.md:59 and design.md:152.

CHANGES_APPLIED: yes

## Rebuttals

None. Required Changes 1–3 were applied as written. Suggestions S1–S3 were adopted; see the round-2 disposition table.