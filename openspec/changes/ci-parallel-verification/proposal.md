# Run Linux verification checks in parallel

## Why

The CI job runs the test tiers in sequence with `mise run check` and the real Chrome demo. When a tier consumes the job budget, Chrome never starts. This maintenance change keeps the M3 integration and console checks runnable without replacing the existing acceptance tests or adding an owner-run check.

## What Changes

- Run the check gate, test tiers, Icinga2 sender suite, and real Chrome demo in parallel on Linux.
- Keep `Linux verification` as the required check. It fails if any required job fails, is cancelled, or skips its tests unexpectedly.
- Keep the same test coverage, pinned toolchain, least-privilege token, and pull request and `main` triggers. Do not change branch protection or run the load tier.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `workspace-tooling`: Linux CI verifies independent jobs and reports them through the existing required check.

## Impact

GitHub Actions workflow and its contract tests. Local `mise run check` and `mise run test:all` stay unchanged. No server, console, or plugin behavior changes.

## Decision Making

DECISION_MAKING: important

Source: setting

| ID | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | CI check and coverage | Run the same checks in parallel. Keep the required name and branch protection unchanged. | Rename the gate or remove a tier or the browser check. | Medium | yes: affects the merge requirement | user |

## Release Notes

The Linux verification workflow runs its test tiers and real Chrome demo in parallel. The required check keeps its existing name.

### Changed

- `Linux verification` now waits for the required jobs and fails if a job fails, is cancelled, or skips its check unexpectedly (#95).
