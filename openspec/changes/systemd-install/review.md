# Review

## Metadata

- **Round:** 2, confirmation of required changes.
- **Prior round:** Round 1, REVISE. Both blockers, B1 and B2, were fixed.
- **Reviewer:** OpenAI Codex (OMP).
- **Reviewed:** `design.md`, `proposal.md`, `tasks.md` and `specs/source-releases/spec.md` in `openspec/changes/systemd-install/`. Limited to the requested passages.

## Findings

### Critical (blocking)

None open. Round 1 identified two blockers. Moving pre-start checks to installation and updates fixed B1. Repairing SELinux labels before execution on RHEL 9 fixed B2.

### Moderate

Round 2 required replacing attestation polling with a bounded `gh release verify` loop for #178. The requested replacement text is present word for word.

### Suggestions

Both round 2 notes are applied: the NATS unit instructions in D3 step 2 and the unit installation command in D4.

## Required Changes

All requested passages match the round 2 replacement text, allowing for line breaks.

1. `design.md`: D8 in full, all three table rows and the Resource Bounds wording.
2. `proposal.md`: the #178 sentence.
3. `specs/source-releases/spec.md`: the requirement and scenarios SD15 and SD16.
4. `tasks.md`: both scenario rows, the count sentence, the #178 size row, task 4.2 and the README replacement sentence in task 4.3.
5. `design.md`: both installation notes.

## Rebuttals

None. All requested changes were applied and rechecked.

## Pre-ship review exception

The pre-ship review (OMP, `openai-codex/gpt-6.3-astra`) ran three rounds. Round 3 reviewed `4e6c65dd` and left two P1 findings open, both in `docs/systemd.md`:

- F1: the update steps never reload nginx after its site file changes.
- F2: the install steps accept an existing release folder and copy into it.

Both are fixed in the commit that adds this section. No pre-ship review has passed on that commit or a later one, so `sw review gate` does not report `pass`. The findings are fixed, not waived.

The owner accepted opening the pull request without that pass on 2026-12-26, in these words: "Fix both, open the pull request". Codex reviews the change there. This exception covers only these two fixes.

## Verdict

VERDICT: APPROVE_WITH_CHANGES
CHANGES_APPLIED: yes