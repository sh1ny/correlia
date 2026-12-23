# Review

## Metadata

- **Change:** `console-code-sign-in` (M4 1b)
- **Round:** 2 of 2, a narrow recheck of the three wording edits required in round 1
- **Prior round:** Round 1 ended in approval with changes, with 0 Critical findings and three required wording edits outstanding.
- **This round:** Approval with changes is retained, with 0 Critical findings and all three edits confirmed applied.
- **Reviewer:** Claude, independent design reviewer, not the author
- **Reviewed files:**
  - The round 1 report in `review.md`
  - `design.md:174-188` and the adjacent paragraphs
  - `correlia_server/lib/src/console/console_access_policy.dart`, for the list denial correction
- **Limits:**
  - I read files only and ran no tests.
  - I did not re-review other material or open the owner's drawings, PR 132 or anything outside the repository.
  - This report replaces the round 1 report. It records no owner approval. The proposed wording still needs the owner's approval with the design.

## Changes after this review

On 2026-12-22, after round 2, the coordinator replaced the pinned package `serverpod_auth_idp_flutter` with `serverpod_auth_core_flutter`, same version. The design gives the reason. This change was not reviewed again. The first code review checks it.

## Correction about the code reviews

This report covers the design. The code went through four review rounds afterwards, on 2026-12-22 and 2026-12-23. The reviewer in those rounds did not have the owner's scope and review rules, the owner's decisions or the round limits. The builder passed them with `--prompt-file`, which Specwright 0.39.1 ignores for a pre-ship review. Any statement that the reviewer had the rules in rounds 1 to 4 is wrong. The owner allowed one last review with the rules in the prompt.

## Findings

### Critical (blocking)

None.

### Moderate

No new findings. The round 1 notes remain nonblocking and are not repeated here.

### Suggestions

No new suggestions.

**What can we delete?** Nothing in the three edits or the text they affected. The unnecessary "When you enter it…" replacement is already gone. The owner explicitly requires the three-engine proof, so my round 1 suggestion to delete the Firefox and WebKit runs is withdrawn, as is my description of them as beyond the brief.

**Beyond the brief:** nothing in the three edits. They add no scope, behavior or machinery.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

All three round 1 changes are complete:

1. **Replacement wording: applied.** The seven proposed sentences in `design.md:178-184` match the round 1 final text for rows 1, 2, 3, 4, 5, 7 and 8. The full refusal at `design.md:186` also matches: "This code did not work. Ask for a new one."
2. **Row 6 removed: applied.** The table no longer replaces "When you enter it, you become the admin and the token stops working." `design.md:186` keeps that sentence verbatim for a valid setup code.
3. **List denial body: applied with a factual correction.** `design.md:188` keeps the heading and "Try again", and marks the body as subject to owner approval. It differs from my round 1 text only by saying "development or test mode". That correction is right: `console_access_policy.dart:10` permits both run modes, so my "only in development mode" was false. I accept the revised sentence as satisfying this change.

No required changes remain outstanding.

CHANGES_APPLIED: yes