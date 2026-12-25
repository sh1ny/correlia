# Proposal

## Why

`deadLetter` lets an operator inspect and replay failures across the installation, including work that never became an alert. M4 change 2a closes that path and updates the queue rows of the access matrix and the bundle check. It does not complete SEC-7. The owner judges the outage exercise at M4 close, when two teams and incident actions exist in the console.

## What Changes

- **BREAKING** Only an active installation admin may call `deadLetter.list`, `status`, `replay` or `replayBatch`. This applies even when no teams exist. A continuation or occurrence number grants no rights.
- Keep the current sign-in, refusal format, replay attribution and queue semantics. An operator can still work incidents and run the existing tools.
- Use an admin for the private demo runner and the shipped maintenance recipe. Keep the visitor a viewer. Explain the upgrade to anyone running a queue script.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `call-access`: move all four methods to the admin row.
- `dead-letter-operations`: require a current admin before queue work, including reads and retries.
- `evaluation-packaging`: require admin sign-in to list or replay deliveries.
- `workspace-tooling`: use an admin session for the demo runner.

## Impact

Server admission, generated client comments, role fixtures, demo, maintenance script and operating instructions. No new method, package, setting, database object or migration. Stop old API processes before restarting. An older API still admits operators.

This proposal covers only the queue endpoint. It does not limit the existing activity feed, create teams, change alert intake, restrict machine outputs, add API keys or build screens. The proposed split and owner approval remain separate from this change's access decision.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Who can inspect and retry failed work

- **Choice:** Installation admins only, for the entire endpoint. The owner answered "Only admins" on 2026-12-25, including reads.
- **Rejected:** Keep operator reads and restrict only replay. Listing and status still reveal failures and pressure across teams.
- **Reversal cost:** medium. Scripts and demo callers must sign in with the right role.
- **Important:** yes, changes user access and binds later queue clients.
- **Chosen by:** user
