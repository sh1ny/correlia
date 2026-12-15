# Proposal

## Why

M3 change 5 gives the owner a live incident list for checking how Correlia grouped the alerts in a recorded day of traffic (D34). The owner judges the replay at milestone close, after the console and evaluation packaging are available. This change proves the read path against a running server and PostgreSQL; it does not mark the owner's replay as passed.

## What Changes

- Add a live `/incidents` tab with in-place member details. Keep `/alerts` and the existing alert filter and live behavior. Alerts still open first. Both tabs use the same visual foundation.
- Return the first 500 eligible incidents in list order and the full open and ended totals. Report groups that are open or that resolved without crossing their thresholds as separate counts. Keep both counts live, even when no incident row changes.
- Page an incident's members, including earlier members and their recorded departure facts. Preserve the list and the reader's place during changes or a lost connection. Clear console data on access denial.
- Keep existing local read access. Add no actions, notes, incident search or filters, settings, credentials, REST API, or packaging. Do not change correlation, notification work or incident messages.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `change-feed`: add bounded incident snapshots, current incident views, paired counts and a member read beside the existing alert feed.
- `operator-console`: add the read-only incident list and expansion, preserve Alerts, and specify accessibility, change presentation and connection states.

## Impact

Serverpod exposes typed console reads behind the existing access policy. PostgreSQL still owns incident state; reads do not take writer locks or copy the incident output payload into the browser. The Flutter shell keeps both lists live. The implementation uses one PR so the server contract and the screen that proves it are reviewed together.

## Decision Making

DECISION_MAKING: important

Source: setting

| # | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|
| S1 | D34 read-only console for the M3 replay. Keep local access; leave actions, notes, incident filters, settings and identity to M4, packaging to change 6. | Bring the M4 console or packaging into this change. | Medium | yes: sets the milestone boundary | user, dispatch and D34 |
| S2 | Layout A: open incidents in place and keep Alerts as the landing page. Use the approved shared foundation and show the shared group values in the console only. | Side-by-side details or rule identifiers without values. | Medium | yes: changes the replay view and its data | user, approved screen and dispatch |
| S3 | Show crossed incidents, open first, then the latest ended, at most 500. Count uncrossed open and resolved groups separately in plain lines. A hidden group closed by hand or merged counts in neither. | Show uncrossed rows or include manually closed hidden groups in the resolved total. | Medium | yes: determines what the operator can count and inspect | user, approved screen and dispatch |
| S4 | Show manual links as visible changes and keep notes out of the list and its last-change time. Preserve D6, D8, D28, D30 and D37. | Let notes move the list or reinterpret membership, severity or ownership on read. | Medium | yes: changes list order and the meaning of the history | user, approved screen and dispatch |

## Branch gate

Orca created `feat/read-only-incident-console` before the Specwright gate. Specwright 0.39.1 (interface 3) reported a clean feature branch and refused the on-main check. Under the dispatch's manual-gate exception, the pinned binary was copied to an isolated local directory for this workspace. The branch, local `main` and the refreshed `origin/main` all pointed to `4bd6800423232893443e8c060116cbc0504aaccd`. Neither main ref had an archive for this name. Code and planning share the worktree.
