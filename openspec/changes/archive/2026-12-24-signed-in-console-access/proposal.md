# Require sign-in for the local console

## Why

M4 change 1d completes sign-in after `signed-in-operators`. Anyone on this computer can still read both lists, follow activity and use three operator tools. This change advances SEC-4, the four-caller access matrix, widget coverage and the evaluation check. The owner judges the outage walk at M4 close because it needs teams and actions. Here the owner checks the changed screens before the PR.

## What Changes

- **BREAKING** Require a current viewer for Alerts, Incidents, their detail reads and their shared wake-up method. Require a current operator for Icinga status, mapping preview and simulation. Higher roles inherit lower permissions. End removed users' access on the next call and their live views within a minute.
- Refuse every unlisted method, even to admins. Keep the existing people, sign-in, incident and queue rules, local restrictions, health checks and source credentials.
- Show sign-in instead of opening either list without a confirmed person. Clear both lists on session loss. Distinguish an ended session from a sign-out that the server did not confirm.
- **BREAKING** Sign in the simulator command, lab readers, demo and tests. An existing installation needs working sign-in mail and invited readers. No migration, new secret, listener or external service.

## Capabilities

### New Capabilities

- `call-access`: the complete list of admitted calls and views, current authority and revocation.

### Modified Capabilities

- `code-sign-in`: retire staged anonymous access without restoring machine access.
- `operator-console`: require a confirmed person before either list starts, handle refusal and sign-out.
- `change-feed`: protect incident reads and stop live subscriptions.
- `icinga2-event-streams`: restrict consumer status to operators and admins.
- `integration-generic-webhook`: restrict preview, not ingestion.
- `rule-simulator`: restrict simulation before it examines inputs.
- `workspace-tooling`: sign in the command and both modes of the demo.
- `evaluation-packaging`: require sign-in on the host without changing network isolation.

## Impact

Serverpod dispatch, five endpoint classes, the feed subscriber, Flutter session and list controllers, native tools, browser checks, fixtures and operating instructions change together. Keep the wire types and pinned dependencies. Replace the anonymous-read provisions of ADRs 0044, 0046 and 0047 by a new decision. Packaging may revisit production mode later. Teams and later identity work depend on this change. Close #132 without merging only after this lands.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: One access change after the operator calls

- **Choice:** Apply the approved role table and minute limit in the fourth sign-in PR. Migrate remaining readers with it, including both #151 corrections.
- **Rejected:** Leaving a local exception for a tool or a transition period. It would also let a removed person read again.
- **Reversal cost:** high, all callers rely on the same contract.
- **Important:** yes, changes who can read and binds future methods.
- **Chosen by:** user (four-PR plan and role table, 2026-12-22; PR 4 brief).

### S2: Local access only

- **Choice:** Keep the existing installation boundary and approved forms. Defer actor email display, operator controls, people and session screens, teams, audit, production, public names and HTTPS.
- **Rejected:** Combining sign-in with identity display, team permissions or a new deployment mode. Each has a separate owner decision or milestone.
- **Reversal cost:** medium, affects clients and installers.
- **Important:** yes, visible scope and network boundary.
- **Chosen by:** user (PR 4 brief, 2026-12-24). The detailed design, wording and build still await the owner.
