# Read source names on both live lists

## Why

A reader looking for the monitor called `icinga-fra` has to know its UUID. A shared namespace cannot identify which monitor sent an alert. M4 change 3B adds the configured name wherever the lists already identify that source.

## What Changes

- Accept an optional `sources[].name` without changing the bytes of a configuration that omits it. Reject names shaped like a short or full ID. Keep the UUID as identity.
- Return the active name only with an authorized ID. Incident rows and members update in place. Alerts shows a rename on the next snapshot or a newer alert version, not an equal-version feed reply. Never copy a name to alert history or create activity for a rename.
- Show a name alone in wide tables. Keep the ID on hover and with Show full. Match names and IDs in the loaded Alerts filter. Unnamed sources keep the existing ID rules. Do not turn a shared namespace or a related incident number into a source.
- **BREAKING** for old publishers: raise the database minimum from 7 to 8. Upgrade offline even without names. Existing wire fields remain intact.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `source-ingress`: validate and publish optional names.
- `correlation-rules`: update the existing publisher contract, which currently accepts version 7.
- `change-feed`: add nullable labels to the existing projections under the existing access rules.
- `operator-console`: amend the prohibition on names and the scope wording. Preserve the ID controls.

## Impact

The change affects bootstrap, the SQL publisher check, three Serverpod model pairs, both live readers, member reads, Flutter web, operator guides and `changes/0.2.0.md`. It adds no call or access right. Protect against misconfiguration, stale writers, unauthenticated callers, outsiders, former members and late replies after access loss. A trusted installer can reveal information through a name. Document who can see it before showing how to set it.

Estimate including deletions: 15 tasks in four groups, four existing specs, 1,170 code and 1,200 test lines (2,370 by hand), 240 generated and 720 planning lines including review and evidence. Allow 261 kB and 107k review tokens. The code allowance rounds up 880 lines at part A’s actual ratio of 1,481 built to 1,120 planned. Stop at half again the original estimate or over 20 tasks, eight groups, three new specs, 4,000 hand-written lines, 1 MB or 250k tokens.

## Decision Making

DECISION_MAKING: important
- **Source:** `openspec/specwright.yaml`.

### S1: Keep names in part B

- **Choice:** Plan both lists together. Leave filters beyond existing local matching, sorting, server search and saved views to C through F. Leave source management to M4b.3. Exclude issues 154, 190, 191, 194 and 197, route titles, the version bump and release.
- **Rejected:** A separate directory would expose more than a reader's rows and add an extra request.
- **Reversal cost:** medium.
- **Important:** yes, sets scope.
- **Chosen by:** user, planning brief and the six-part order in `openspec/roadmap.md:96-109`. Approval of the split is not approval of this plan or build.

Revision 2 is the binding drawing. The owner answered four questions on item 757, not whether to approve the plan or build. Opus 5.6 returned APPROVE_WITH_CHANGES. The coordinator checks the revisions. Wait for owner approval before implementation. Judge the full incident-finding walk at milestone close because the query controls do not exist yet.
