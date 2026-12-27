# Proposal

## Why

M4 change 2c covers the snapshot, detail and stored simulation cases of SEC-7. An installation operator can still guess a stored event key, and a viewer can still count incidents they cannot operate. Part 2b protects actions and private notes, not these reads. The owner judges the outage exercise at M4 close, when teams can use both live lists. This part alone cannot demonstrate isolation.

## What Changes

- Use the existing decision for both snapshots, incident member pages and refresh, including all totals, links and history. Show "linked elsewhere" once, last under Related. Keep local times. Leave the name off screen for a merge into a hidden incident, not out of the reply. Even without teams, a departure with no time or destination loses its repeated phone label or empty compact line.
- Let any team of a crossed past or present incident grant alert access. Only if none supplies a team, use the stored alert key. A missing or unregistered key leaves the alert public to signed-in people. Membership details belong to the incident, even if the alert is absent from Alerts.
- Require installation operator access for simulation as before. Select only readable stored events. Even without teams, a non-admin looking up an internal notice gets `event_not_found` instead of `raw_unavailable`.
- Install the nullable label slot and the partial firing-alert index together. Only fixtures populate the slot here. Do not infer labels from expiring events. No supported way to create a team.
## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `team-access`: correct the eight-call limit introduced in 2b and state the alert rule.
- `call-access`: distinguish admission from permission to see a result.
- `change-feed`: scope snapshots, member pages, refresh, peer references and the incident window shared with the feed.
- `operator-console`: distinguish inaccessible references from readable but unlisted ones.
- `rule-simulator`: authorize candidate rows before choosing a disposition or inspecting raw evidence.

## Impact

One forward SQL step, server readers, generated reply fields, Flutter incident details, tests and operating instructions. No new call, dependency, service, setting or intake work. Stop old processes for the upgrade. Preserve HTTPS, systemd and Compose. Do not seed real installations. Until 2d the alert feed can restore unrestricted rows and incident entries can name hidden peers. Assignment waits for 2e, creation and management for 2f. No team screens, rule changes, output filtering, reassignment, audit or new history browser.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Scope reads before enabling teams

- **Choice:** Apply the existing check to these five reads and the shared incident window. Keep the installation role for tools and the team role for assigned incidents. Admins have all rights. Leave full live protection, assignment and administration to later parts.
- **Rejected:** Enabling teams with unfiltered feeds would expose data on the next poll. Combining the remaining changes would prevent independent checks of reads, cursor recovery and assignment.
- **Reversal cost:** high once teams exist.
- **Important:** yes, release boundary and access rights.
- **Chosen by:** user, six-part plan approved 2026-12-25.

### S2: The team wins

- **Choice:** Past and present crossed team incidents take precedence over the label. An unassigned incident exposes its own members but never grants access to the alert list or stored event by itself. A hidden peer gets only "linked elsewhere". Private notes stay with operators of the parent and admins.
- **Rejected:** Letting any unassigned incident grant access would leave old alerts public indefinitely. Naming inaccessible peers would confirm guessed numbers.
- **Reversal cost:** high, disclosure cannot be undone.
- **Important:** yes, visible data.
- **Chosen by:** user, 2026-12-25, "No, the team wins" and the approved plan.
