# Proposal

## Why

M4 change 2e supplies the two facts that the access check needs. An incident must keep the team of the rule that opened it. An alert without a crossed team incident must follow the latest applicable label, even if a team registers that key later. Today both writers leave the keys empty. The owner judges the outage exercise at M4 close, not here.

## What Changes

- Accept an optional exact team key on a correlation rule. Reject publication against a registry that lacks the key. Omitting it preserves existing configuration hashes. No supported installation can name a team successfully until part 2f.
- Assign ordinary incidents at creation, before threshold crossing. Preserve existing assignments through changes of rule, reopen, merge and link. A split still copies its source.
- Store the final enriched `team` label with each applied or repaired alert, including recovery. Retain unknown keys. Never infer earlier assignments from expiring events.
- **BREAKING** Upgrade offline. Fence older publishers and raw processors even without teams. Explain the cutover, public old alerts and the risk of trusting labels in `changes/0.2.0.md`.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `correlation-rules`: parse, preserve and validate assignment. Raise the publication minimum.
- `incident-correlation`: use the opening candidate's team, not the current configuration or alert label.
- `alert-state`: store the winning label even without a visible change.
- `durable-pipeline`: commit assignments with their batch, respect pins and fence obsolete workers.
- `team-access`: replace TR4's temporary promise that no winner writes a key. Keep the existing access rule.

## Impact

One Correlia SQL step replaces three functions. No new table, column, index, setting, call, job, dependency, generated type or screen. Server configuration, pipeline, fixtures, operator guides and ADR 0059 change. Do not edit `VERSION` or 0.1.0. The coordinator runs the independent FULL review. The task map is a draft for that review. Neither this proposal nor review authorizes a build.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Assign before allowing team creation

- **Choice:** Part five of six writes keys. Leave team creation, membership administration and the complete access exercise to 2f. No supported way to seed teams, no sharing, reassignment, audit log, output filtering or team UI here.
- **Rejected:** Enabling team creation now would let people rely on incomplete protection.
- **Reversal cost:** high
- **Important:** yes, release order and access to stored work.
- **Chosen by:** user, 2026-12-25, "Yes, approve the plan" for the six parts.

### S2: Use the existing access decision

- **Choice:** Past and present crossed team incidents win. Otherwise use the exact registered label. Missing and unknown labels leave alerts public to signed-in people. Keep old incidents unassigned and old alerts without keys until a winning observation.
- **Rejected:** An unassigned incident granting public access against an assigned one contradicts the owner's decision. A backfill cannot recover expired evidence.
- **Reversal cost:** high
- **Important:** yes, who can see an alert.
- **Chosen by:** user, 2026-12-25, "No, the team wins" and the approved upgrade plan.
