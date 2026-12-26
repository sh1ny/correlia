# Proposal

## Why

M4 change 2b covers the action and private note cases of SEC-7 and the single access check. The owner judges the outage exercise at M4 close, when two teams can actually use the console. This change cannot create a team and does not complete SEC-7.

## What Changes

- Add empty teams and memberships. Leave existing incidents unassigned. Remove memberships when an admin removes a person, even though a new invitation restores the same identity.
- Ask one database access check about every incident named in each of the eight `incidentOperator` calls. Require operator rights on both sides of a merge or link and on the parent of a note or split. Copy the source team to a split child. Keep each side's team on merge.
- Treat a hidden incident like a missing one. Recheck access on each retry and note page. Keep the person's own committed reply ahead of storage pressure for authorized retries.
- Preserve the current behavior of an installation without teams, including errors. No new method or client argument.

## Capabilities

### New Capabilities

- `team-access`: decide whether the current person may read or operate on a named incident. Keep membership separate from the installation role.

### Modified Capabilities

- `people`: clear team roles on removal, not on installation role change.
- `call-access`: distinguish the incident operator from the installation operator without opening more calls.
- `incident-operator-api`: apply the check to actions, retries and private notes, including mixed-access pairs and storage refusals.

## Impact

One forward SQL step, server admission, action and note queries, split creation, person removal, tests and operating instructions. No new dependency or service. Stop the old processes before upgrading. No supported call, rule or setting can populate the registry. Do not seed it outside tests.

Snapshots, members, relations and stored simulation wait for 2c. Feeds and live views wait for 2d, rule and alert assignment for 2e, and the admin API for 2f. No team screens, audit log, reassignment, team deletion, output filters, directory sync or API keys. Installation tools and the admin-only queue keep their roles.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Which role counts

- **Choice:** The owner approved a role per team on 2026-12-25. Only installation admins can manage members. They can act everywhere. Otherwise only the team's viewer or operator role counts there. The installation role covers unassigned incidents and tools. Notes require operator rights, as do both sides of a link or merge.
- **Rejected:** Taking the higher role would let an installation operator act in a team that granted only viewing rights. Requiring both roles would lock a team operator out.
- **Reversal cost:** high. Every later read and action relies on the distinction.
- **Important:** yes, access contract.
- **Chosen by:** user

### S2: Enable teams last

- **Choice:** The owner approved six changes on 2026-12-25. Prepare the action paths here. Only tests can supply teams until the last change. Keep keys stable, with display-name changes only and no deletion when administration arrives.
- **Rejected:** Allowing even an admin to create teams now would expose their incidents through ordinary reads.
- **Reversal cost:** high once an installation assigns data.
- **Important:** yes, deployment and security boundary.
- **Chosen by:** user
