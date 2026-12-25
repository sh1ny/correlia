# Proposal

## Why

After [PR 158](https://github.com/sh1ny/correlia/pull/158), a reader sees a long person ID where they need to know who took an incident or closed it. This part of M4 advances the access checks and the desktop and phone takeover flow. The owner judges the two-team outage at milestone close, when teams and actions exist.

## What Changes

- Show the current email in place of a person's ID in the incident list and its existing explanations. Keep machine names and missing facts as they are.
- Resolve the people in each signed-in read. Add no call, stored address, rewrite or new activity display.
- Keep the existing rules for who can read incidents and who can act. All signed-in roles see the addresses and removal notices.
- On `/first-admin`, return focus to the token field after the server refuses a setup token. The next keystroke must not edit the address.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `change-feed`: resolve only the people named by incident display fields, within the existing read and disclosure limits.
- `operator-console`: identify the person in the row, accessible name and expanded facts, including changes while the list is open. The first-admin fix restores the existing CS2 and CS8 behavior.

## Impact

**BREAKING for callers treating display text as an ID:** `ConsoleIncidentView.owner`, `closedBy` and `splitBy` can carry an email instead of `person:<id>` in `incidentConsole.snapshot` and `incidentConsole.feed`. The strings stay nullable. The reply adds `ownerRemoved`, `closedByRemoved` and `splitByRemoved`, each defaulting to false. Regenerate the server and client models. Older clients display addresses without removal notices. Older servers still return references. Document this in `docs/console-feed.md` and `docs/sign-in.md`. No database, migration, request or dependency change.

One PR against `ea2e6d72`. Count additions and deletions.

| Item | Estimate |
|---|---:|
| Tasks and groups | 10 in 4 groups |
| New and changed specs | 0 new, 2 changed |
| Hand-written product lines, including model YAML | 158 |
| Test lines | 282 |
| ADR and guide lines | 55 |
| Generated lines, both models | 100 |
| Planning lines including review and evidence | 550 |
| Diff size | 85 kB |
| Input tokens for one code review including instructions | 32,000 |

Stop for growth of 50% or more, over 12 tasks or about 1,000 hand-written lines including tests.

## Decision Making

DECISION_MAKING: important

- **Source:** setting. The owner requested a separate change after PR 4 on 2026-12-24, item 636.

### S1: Make existing incident attribution readable

- **Choice:** Show the person's current email where an incident already names them. Keep earlier machine names and store only the original identity in history.
- **Rejected:** Changing history would lose the stable identity. A directory, profiles, email changes, person filters and a new activity view all go beyond the requested substitution.
- **Reversal cost:** low for the display. No stored conversion.
- **Important:** yes, readers see different information.
- **Chosen by:** user, 2026-12-24.

### S2: Approve the drawing, plan and build

- **Choice:** Approve the drawing and the plan, and build it? -> Approve and build
- **Rejected:** A custom cut or comparison across rows. The [approved drawing](design.md#drawing-reference) keeps today's one-line cut. Two long addresses can look alike until expanded. The accessible name always gives the full address.
- **Reversal cost:** low. A different presentation needs a new approved reference.
- **Important:** yes, this binds what readers see.
- **Chosen by:** user, item 636, 2026-12-24.

### S3: Identify removed people

- **Choice:** What should the list show for someone who was removed? -> Address and "Person removed"
- **Rejected:** A crossed icon needs explanation. The address alone hides removal and a generic label hides who acted.
- **Reversal cost:** high for disclosure. Nothing in Correlia deletes a person's address. If the address stays visible after removal, there is no way to take it off old incidents later.
- **Important:** yes, the row shows `Person removed` below the address. Elsewhere the full address ends with ` (since removed from Correlia)`.
- **Chosen by:** user, item 636, 2026-12-24.

Removal retains the row. Inviting the same address restores that account and clears the notice on old incidents. A different new address inherits nothing. Reusing a mailbox does not prove the same person controls it.

### S4: Show addresses to every signed-in role

- **Choice:** May viewers see these email addresses too? -> Yes, every signed-in role
- **Rejected:** Keeping IDs for viewers would make it harder for them to tell who acted.
- **Reversal cost:** high. A later restriction cannot recall addresses already seen.
- **Important:** yes, viewers gain access to other actors' addresses and removal status. Today they see their own email and role, other actors' IDs and old machine names. They still cannot list people or read private notes.
- **Chosen by:** user, item 636, 2026-12-24.

A viewer who calls the API directly can go through every listed incident, including those beyond the 500 on screen, and collect the address of each person it names at that moment as its owner, as the one who closed or merged it, or, while a split-off incident is still open, as the one who split it off. They could also request sign-in codes for those addresses.

### S5: Include the first-admin cursor fix

- **Choice:** Fix the cursor on the first-admin page in this change too? -> Yes, add it here
- **Rejected:** Leaving the cursor in the email field after token refusal risks changing the wrong value.
- **Reversal cost:** low. Only focus during and after the code request is in scope.
- **Important:** yes, the first keystroke after refusal must go to the offending field.
- **Chosen by:** user, item 636, 2026-12-24.

## Scope limits

Prevent wrong or missing attribution, disclosure of addresses or removal facts to signed-out callers, copies in history or logs and caller-selected actors. Access to the server, database, configuration or secrets is outside this threat model. Do not change intake, dead letters, simulator, lab, demo recording, exports, evaluation instructions or `drive.py`. Do not add a table, background job, cache or setting. Stop and ask the coordinator if one proves necessary.
