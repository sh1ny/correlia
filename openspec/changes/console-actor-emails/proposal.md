# Proposal

## Why

After [PR 158](https://github.com/sh1ny/correlia/pull/158), a reader sees a long person ID where they need to know who took an incident or closed it. This part of M4 advances the access checks and the desktop and phone takeover flow. The owner judges the two-team outage at milestone close, when teams and actions exist.

## What Changes

- Show the current email in place of a person's ID in the incident list and its existing explanations. Keep machine names and missing facts as they are.
- Resolve the people in each signed-in read. Add no call, stored address, rewrite or new activity display.
- Keep the existing rules for who can read incidents and who can act. The two questions below concern what an admitted reader learns.

## Questions for the owner

These are proposals, not decisions. The draft specs and estimates use the recommendations. Record the answers before approving the design. The build needs separate permission.

1. **What should readers see after someone leaves?** Recommend keeping the address and saying the person was removed. Readers can still tell two former operators apart and know neither can act now. Showing just the address hides the removal. Showing only that someone was removed hides who acted. Keeping the ID instead distinguishes them but makes the history hard to read again. Removal keeps the person, address and ID. Inviting the same address restores that account, so the removal indication goes away even on old incidents. Inviting a different new address creates a separate person. Old work never moves to them. Reusing a mailbox does not prove the same human controls it.
2. **May viewers see these addresses too?** Recommend yes, on incidents they can already read. Today a viewer can see their own email and role, other actors' IDs and old machine names. They cannot list people or read private notes. This adds other actors' addresses and, with the first recommendation, whether they have been removed. This includes the incident views in feed replies, not just the rows in sight. A viewer could collect those addresses and request sign-in codes for them. The alternative is to keep IDs for viewers and show addresses only to operators and admins. That needs a server-side distinction and leaves viewers unable to tell who took an incident. No setting or new role.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `change-feed`: resolve only the people named by incident display fields, within the existing read and disclosure limits.
- `operator-console`: identify the person in the row, accessible name and expanded facts, including changes while the list is open.

## Impact

**BREAKING for callers treating display text as an ID:** `ConsoleIncidentView.owner`, `closedBy` and `splitBy` remain nullable strings but can carry a readable label instead of `person:<id>`. This affects `incidentConsole.snapshot` and `incidentConsole.feed`, not writes, private notes or the activity ledger. Document the distinction in `docs/console-feed.md` and `docs/sign-in.md`. No schema, generated client, dependency or migration change.

One PR against `ea2e6d72`. Count additions and deletions.

| Item | Estimate |
|---|---:|
| Tasks and groups | 9 in 3 groups |
| New and changed specs | 0 new, 2 changed |
| Hand-written product lines | 145 |
| Test lines | 360 |
| ADR and guide lines | 55 |
| Generated lines | 0 |
| Planning lines including review and evidence | 450 |
| Diff size | 80 kB |
| Input tokens for one code review including instructions | 30,000 |

Recount after the drawings and before building. Stop for growth of 50% or more, over 12 tasks or about 1,000 hand-written lines including tests.

## Decision Making

DECISION_MAKING: important

- **Source:** setting. The owner requested a separate change after PR 4 on 2026-12-24, item 636.

### S1: Make existing incident attribution readable

- **Choice:** Show the person's current email where an incident already names them. Keep earlier machine names and store only the original identity in history.
- **Rejected:** Changing history would lose the stable identity. A directory, profiles, email changes, person filters and a new activity view all go beyond the requested substitution.
- **Reversal cost:** low for the display. No stored conversion.
- **Important:** yes, readers see different information.
- **Chosen by:** user. This does not decide the two disclosure questions above.

## Scope limits

Prevent wrong or missing attribution, disclosure to signed-out callers, addresses in history or logs and caller-selected actors. Access to the server, database, configuration or secrets is outside this threat model. Do not change intake, dead letters, simulator, lab, demo recording, exports, evaluation instructions or `drive.py`. Do not add a table, background job, cache or setting. Stop and ask the coordinator if one proves necessary.
