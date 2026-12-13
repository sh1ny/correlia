# Review

## Metadata

- **Round:** 2 (re-check of its Required Change only; not a new full review)
- **Prior round:** Round 2: APPROVE_WITH_CHANGES with one Required Change (M1, stale `ingress.dart` citations in `design.md`). Round 1's eight Required Changes were already confirmed as applied, except for the citation gap that became M1.
- **Reviewer:** cross-model CLI (Claude, claude-opus-5-5)
- **Reviewed:**
  - **Read:** round 2 `review.md`, `design.md`, `proposal.md`, the source-ingress delta, `tasks.md`, the installed schema and review template, and `correlia_server/lib/src/ingest/ingress.dart` in the working tree.
  - **Skills:** round 2's `review.md` names no installed project skill, so none was loaded.
  - **Not read:** `ingress.dart` at `1559861` and the `design.md` diff, because this run had no git access. The checks below say what that limits.
  - **Not run:** tests, Docker and `openspec validate`.

<!-- This verdict covers only the contents reviewed. Editing proposal, specs or design afterward (other than applying Required Changes, or an edit confined to the proposal's `## Release Notes` section) voids it. -->

## Findings

**The sole Required Change is applied, so all required fixes from round 2 are in place.** The author used the first permitted option, which was to pin the citations.

| Design line | Citation now | Result |
|---|---|---|
| `design.md:9` | `178-196` at `1559861` | Pinned |
| `design.md:10` | `419-429` at `1559861` | Pinned |
| `design.md:128` | `178-196,354-358,398-401` at `1559861` | Pinned |
| `design.md:130` | `36-62,155-161,225-228` at `1559861` | Pinned |

- **No unpinned citation remains.** A search of `design.md` finds six `ingress.dart` citations: these four and the two in Context (`design.md:18,20`). All six name `1559861`.
- **The pinned ranges fit the code.** This is an inference from line offsets, not a direct read of the base revision.
  - The slot checks and accounting are now at `194-212`, 16 lines below the pinned `178-196`. The `_reject` logging moved by the same amount, from `155-161` to `171-177`.
  - After the longer outcome log at `241-254`, the offset is 26 lines. The rate checks at `381-384` and `425-427` and the HTTP mapping at `444-455` then line up with the pinned ranges to within a line.
- **No decision changed.** S1, S2, D1 and D2 still match their summary rows, and S1 and S2 match `proposal.md:37-51`. A1 to A3 and C1, C2 and C4 to C6 are as round 2 describes them. Without a diff, this run cannot prove that no other wording in `design.md` changed.

### Critical (blocking)

None.

### Moderate

- **M1. Stale `ingress.dart` citations: fixed.** See the table above.

### Suggestions

- **G1. Name the carried constraints in `tasks.md`: done.** Task 1.3 names C1 and C2, and task 1.4 names C4 through C6 (`tasks.md:41-42`).

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **(M1)** Pin the `ingress.dart` citations on `design.md` lines 9, 10, 128 and 130 to `1559861`, or replace them with the current ranges. **Applied and re-checked.**

No Required Change is outstanding.

CHANGES_APPLIED: yes

## Rebuttals

None.