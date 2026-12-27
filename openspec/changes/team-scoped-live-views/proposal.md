# Proposal

## Why

M4 change 2d advances SEC-7. The next live reply can put back an alert the snapshot excluded, name a hidden incident or leave yesterday's access on screen. The owner judges the outage exercise at M4 close, after assignment and administration make real teams possible.

## What Changes

- Apply the same read decision to both feeds, including their paging and delay signals. Keep one global wake-up with no data.
- **BREAKING** Even without teams, only installation admins receive operational entries in `alertConsole.feed`. Clients must not infer inactivity from an empty page or assume every ledger entry is available. The wire changes and migration advice belong in `changes/0.2.0.md` during implementation.
- Return an opaque access stamp on both snapshots and feed pages. When rights change, replace both lists, including held rows and expansions. Refresh Alerts periodically even when neither the alert nor the reader changed.
- Keep the existing screens, offline warning and session boundary. Remove the held-back warning on successful reads, require note access for Alerts note markers and keep ten-second partial refills despite slower catch-up on long hidden gaps. Do not enable teams yet.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `team-access`: extend the one decision to live data and remove the global paging exception.
- `call-access`: recheck both feeds in the view that supplies the data.
- `change-feed`: scope entries, references, current rows and paging. Include the access stamp.
- `operator-console`: replace stale views and distinguish a quiet timed refresh from a reset.

## Impact

Server readers, three response models and their generated clients, Flutter list ownership and scheduling, tests, API guidance and ADR 0058. No migration, new call, process, dependency or setting. The coordinator runs the FULL design review separately. Round one returned REVISE. The task map is a draft for that review, not permission to build.

## Decision Making

DECISION_MAKING: important

- **Source:** setting, `openspec/specwright.yaml`.

### S1: Protect live reads before enabling teams

- **Choice:** Part four of six covers both feeds and open lists. Keep assignment in 2e and team administration and the full access exercise in 2f.
- **Rejected:** Enabling team creation now would let administrators rely on incomplete assignment. A screen-only fix would leave direct callers unrestricted.
- **Reversal cost:** high. A caller can keep a disclosed row.
- **Important:** yes, access boundary and release order.
- **Chosen by:** user, 2026-12-25, "Yes, approve the plan" for the six parts.

### S2: Restrict operational activity even without teams

- **Choice:** Only installation admins receive operational entries. Leave the ledger, output recipients and empty wake-up alone.
- **Rejected:** Waiting for a first team would leave ordinary viewers able to follow global failures and replays.
- **Reversal cost:** high. External consumers depend on this distinction.
- **Important:** yes, changes API results.
- **Chosen by:** user, same approved plan, `alertConsole.snapshot`, `.feed` and `.wakeUps` rows.
