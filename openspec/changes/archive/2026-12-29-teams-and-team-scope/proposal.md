# Proposal

## Why

M4 change 2f, the last of six parts, lets an installation admin register the teams that the existing access checks use. Before anyone relies on that protection, prove SEC-7 for today's calls, both M4 access tests and the local limits for existing lists, details and feeds. The full incident page comes in M4 change 4. The owner judges the outage exercise at milestone close, when the console and bundle exist.

## What Changes

- Add five admin calls to create, rename and find teams, page through members and set or remove a role. No deletion or key changes. Start with no teams.
- **BREAKING** Registering an exact key can hide existing alerts and stored events at the next read, even before anyone joins. Explain how to check labels, add members and only then publish assigned rules. Keep the existing database query for diagnosis.
- Check every registered call and stream against independent expectations. Prove that outsiders and former members cannot obtain protected data or act by guessing identifiers. Measure actual calls locally, including quiet teams and competing writes.
- Give self-hosters one ordered upgrade in `changes/0.2.0.md`. Correct the M4 roadmap. Incident actions already identify their authors. The audit log for team changes arrives in M4b.

## Capabilities

### New Capabilities

- `teams`: the admin API, stable identity, search and member pages.

### Modified Capabilities

- `team-access`: replace the temporary ban on creation with explicit activation.
- `people`: settle membership writes racing removal, role changes and another invitation.
- `call-access`: list the five calls and enforce the complete access boundary.

## Impact

Serverpod endpoints, generated protocol and client, People administration, tests, guides, a Python API example, ADR 0060 and the architecture index. No schema change, new dependency, screen, separate management command, rule format, output restriction or server setting. Do not edit `VERSION` or the published 0.1.0 notes. The coordinator runs the independent FULL review. This draft authorizes neither implementation nor release.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Enable administration last

- **Choice:** Installation admins alone manage flat teams by API. Enable the five calls together with the cross-call proof. Keep assignment, visibility, private notes and ongoing access checks as shipped. No directory sync, sharing, team admins, moves or backfill.
- **Rejected:** Earlier creation would let people rely on incomplete protection. Screens and auditing belong to M4b.
- **Reversal cost:** high
- **Important:** yes, who sees existing data.
- **Chosen by:** user, 2026-12-25, "Yes, approve the plan" for the six parts.

### S2: Explain missing alerts with the guide

- **Choice:** Keep the read-only database query until M4b. Say when a database operator must help.
- **Rejected:** A sixth call would duplicate information admins can already obtain with database access.
- **Reversal cost:** low
- **Important:** yes, what a self-hoster can diagnose without database access.
- **Chosen by:** user, 2026-12-28, "Yes, the guide is enough".
