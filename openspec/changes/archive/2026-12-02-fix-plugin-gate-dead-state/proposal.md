# Proposal

## Why

The Linux plugin gate rejected a watched child in `/proc` state `X` (dead) even though its exact pidfd signalled exit and the stdin-EOF and decoy receipts matched. This flake blocked verification of the M2 enrichment demo on [PR #93](https://github.com/sh1ny/correlia/actions/runs/46830549325/job/143320347207); the fix supports M2 verification without changing its exit criteria.

## What changes

- Accept `X` for the expected process identity only after its pidfd signals exit. Keep accepting a same-identity `Z` or an absent entry after that signal.
- Keep the exit deadline, stdin-EOF marker, identity and parent checks, decoy checks, and transport receipts. Do not retry the process-state assertion.
- Add deterministic coverage and check the other process-death assertions for the same assumption.

## Capabilities

### New capabilities

None.

### Modified capabilities

- `external-plugin-host`: clarify which Linux process states can confirm the existing child-lifetime scenario.

## Impact

Plugin tests and the `external-plugin-host` scenario only. No production code, runtime contract, or dependency changes.

## Decision Making

DECISION_MAKING: important

Source: setting

### S1: Scope

- **Choice:** Fix terminal-state evidence as M2 maintenance. Keep the existing exit deadline and five-second proof. Track the elapsed-time assertion separately.
- **Rejected:** Change the process-exit deadline and time-based assertions in this fix.
- **Reversal cost:** Low.
- **Important:** yes, because the alternative changes the specified exit contract.
- **Chosen by:** user
