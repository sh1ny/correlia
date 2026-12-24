# Proposal

## Why

After [PR 158](https://github.com/sh1ny/correlia/pull/158), a reader sees a long person ID where they need to know who took an incident or closed it. This part of M4 advances the access checks and the desktop and phone takeover flow. The owner judges the two-team outage at milestone close, when teams and actions exist.

## What Changes

- Show the current email in place of a person's ID in the incident list and its existing explanations. Keep machine names and missing facts as they are.
- Resolve the people in each signed-in read. Add no call, stored address, rewrite or new activity display.
- Keep the existing rules for who can read incidents and who can act. The two questions below concern what an admitted reader learns.

## Questions for the owner

These are proposals, not decisions. The draft specs and estimates use the recommendations. Record the answers before approving the design. The build needs separate permission.

1. **What should readers see after someone leaves?** Recommend the address with `Person removed` beneath it in the row and ` (since removed from Correlia)` after it elsewhere. Readers can tell former operators apart and see who lost access. A crossed person icon saves height but needs explanation. The address alone hides removal, a generic label hides who acted and an ID is hard to read. Removal keeps the person, address and ID. Inviting the same address restores that account, so the indication goes away even on old incidents. A different new address inherits nothing. Reusing a mailbox does not prove the same human controls it.

   Nothing in Correlia deletes a person's address. If the address stays visible after removal, there is no way to take it off old incidents later.

   **Only if the owner chooses no removal notice:** keep the email alone and drop all three flags, their generated code, both new texts, the second line and the corresponding checks.

2. **May viewers see these addresses too?** Recommend yes, on incidents they can already read. Today a viewer can see their own email and role, other actors' IDs and old machine names. They cannot list people or read private notes. This adds other actors' addresses and, with the first recommendation, whether they have been removed. This includes the incident views in feed replies, not just the rows in sight. A viewer could collect those addresses and request sign-in codes for them. The alternative is to keep IDs for viewers and show addresses only to operators and admins. That needs a server-side distinction and leaves viewers unable to tell who took an incident. No setting or new role.

   **Only if the owner says no to viewers:**

   `IncidentConsoleEndpoint.snapshot` and `feed` use the person that `People.admit` already returns. They tell the reader whether that person is an operator or admin. For a viewer the three joins match nobody, so the reply keeps the stored references and all three flags stay false. A role change counts from the next read. AE1 and AE2 apply to operators and admins. A new scenario checks that a viewer receives neither an address nor a true flag in `rows`, `window` or `updates`.

   In that case revise C1, both spec deltas, the test map and both guides before building. Use an operator for the picture pairs and for the successful reads in AE6 and AE7. Test both operator and viewer replies. Allow about 6 more product lines and 15 test lines.

Claude's [drawing and hashes](design.md#drawing-reference) await approval. Approval includes keeping today's one-line cut. Two long addresses can look the same until the reader opens the row. The accessible name always gives the full address.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `change-feed`: resolve only the people named by incident display fields, within the existing read and disclosure limits.
- `operator-console`: identify the person in the row, accessible name and expanded facts, including changes while the list is open.

## Impact

**BREAKING for callers treating display text as an ID:** `ConsoleIncidentView.owner`, `closedBy` and `splitBy` can carry an email instead of `person:<id>` in `incidentConsole.snapshot` and `incidentConsole.feed`. The strings stay nullable. The reply adds `ownerRemoved`, `closedByRemoved` and `splitByRemoved`, each defaulting to false. Regenerate the server and client models. Older clients display addresses without removal notices. Older servers still return references. Document this in `docs/console-feed.md` and `docs/sign-in.md`. No database, migration, request or dependency change.

One PR against `ea2e6d72`. Count additions and deletions.

| Item | Estimate |
|---|---:|
| Tasks and groups | 9 in 3 groups |
| New and changed specs | 0 new, 2 changed |
| Hand-written product lines, including model YAML | 150 |
| Test lines | 240 |
| ADR and guide lines | 55 |
| Generated lines, both models | 100 |
| Planning lines including review and evidence | 500 |
| Diff size | 80 kB |
| Input tokens for one code review including instructions | 30,000 |

Stop for growth of 50% or more, over 12 tasks or about 1,000 hand-written lines including tests.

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

Prevent wrong or missing attribution, disclosure of addresses or removal facts to signed-out callers, copies in history or logs and caller-selected actors. Access to the server, database, configuration or secrets is outside this threat model. Do not change intake, dead letters, simulator, lab, demo recording, exports, evaluation instructions or `drive.py`. Do not add a table, background job, cache or setting. Stop and ask the coordinator if one proves necessary.
