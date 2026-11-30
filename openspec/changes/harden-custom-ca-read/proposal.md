# Proposal

## Why

The Icinga 2 sender should validate the same custom CA file it reads for HTTPS trust. This is an off-milestone follow-up to M2 Icinga 2 ingest. It does not change the roadmap or advance a separate M2 exit criterion.

## What Changes

- Validate and read `--ca-file` through one open file descriptor. Keep the existing file checks and the delivery deadline.
- Use the existing deadline to reject late CA results. Report a failed open as `unreadable --ca-file` without another pathname lookup.
- Test that valid private trust works and that the sender refuses invalid custom CA files before connecting.
- Refresh the qualified webhook captures for the hardened Linux x64 sender. The release gates stay unchanged.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `integration-icinga2`: Require the sender to validate and read the configured CA consistently.

## Impact

The Linux notification sender changes. The CLI arguments, credential handling, distribution trust selection and server ingress do not change.

The branch gate was checked by hand. The assigned `feat/harden-custom-ca-read` worktree was clean and its tip matched local `origin/main` (`1969d0a9489df7deacf530536e269c4a5f0d9f39`), not the older local `main`. The coordinator confirmed the owner's 2026-11-24 approval for this Orca worktree procedure. The initial work used local review only. The owner later approved a normal pull request in item 200.

## Decision Making

DECISION_MAKING: important

Source: setting

### S1. Limit the change to the configured CA

- Choice: Validate and read the explicit `--ca-file` from the same opened file. Leave the credential and distribution bundle paths outside this change.
- Rejected: Change file loading for the sender's other inputs in the same patch. The requested hardening concerns the configured CA.
- Reversal cost: low.
- Important: yes. This sets the scope of the sender's trust contract.
- Chosen by: user.
