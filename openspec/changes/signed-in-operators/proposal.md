# Proposal

## Why

The server knows who signed in but still records shared machines as operators. M4 change 1c covers the incident and queue rows of the milestone's access matrix and keeps the evaluation upgrade usable. The owner judges the outage exercise at M4 close, when teams and console actions exist.

## What Changes

- **BREAKING** Require a signed-in, active operator or admin on every `incidentOperator` and `deadLetter` call. This includes reading notes, listing failures and checking queue status. Read the current role on every call.
- Record the person who acted. Keep earlier machine names and results intact. Never treat a machine's receipt as a person's retry.
- **BREAKING** Remove both operator credential files as inputs, their header checks and the bundle's queue setup. Existing files give no access. Migrate the native callers, demo, maintenance recipe and tests together.
- Leave source authentication, health, other local calls, both lists and live updates as they are. Signing in is still optional for the lists.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `incident-operator-api`: protect all eight calls, attribute writes and separate receipts.
- `dead-letter-operations`: protect all four calls and identify the person who replayed work.
- `evaluation-packaging`: support maintenance with an emailed code and a session, including upgrades with old files present.
- `code-sign-in`: end the temporary promise that a machine can still call the operator APIs.
- `change-feed`: correct the actor in activity and distinguish local reads from permission to act. No new read restriction.

## Impact

Serverpod endpoints and startup, replay activity, the private demo, the M2 lab driver, evaluation setup and upgrade, callers, tests and instructions. Supersede only the machine access and attribution parts of ADRs 0035 and 0042. No change to RPC arguments, stored columns, retention, output formats, mail transport or Flutter.

Estimate against `0fbcdea8`, counting additions and deletions. The overview missed two existing scenarios and the lab driver. The existing sign-in fixtures and text actor fields reduce the code needed.

| Part | Lines | Decimal kB |
|---|---:|---:|
| Hand-written code and settings | 1,100 | 55 |
| Tests and fixtures | 2,350 | 118 |
| Generated client and server comments, including any test tools | 80 | 4 |
| Planning files including review, tasks and deltas | 680 | 55 |
| ADR, architecture and operator instructions | 240 | 16 |
| Total | 4,450 | 248 |

16 tasks in five groups, five changed capabilities, none new. Allow about 95,000 input tokens for one pre-ship review including context and instructions. The 3,450 hand-written lines including tests leave 550 before 4,000. Recount during the build. Stop and report at 50% growth or before exceeding 20 tasks, about 4,000 hand-written lines with tests, eight groups, three new specs, 1 MB or about 250,000 review tokens. Split into independently usable changes rather than assume a waiver.

## Decision Making

DECISION_MAKING: important
- **Source:** setting. The owner approved the four changes and role table on 2026-12-22. This proposal does not authorize implementation.

### S1: Replace both machine permissions together

- **Choice:** Require current operator or admin access for the twelve named calls and move every affected caller in this change. Preserve source credentials and historical attribution.
- **Rejected:** Retaining a machine fallback would let a removed operator keep working. Moving the remaining reads and streams here would combine two separate upgrades. M4 1d handles those calls and the console entry point.
- **Reversal cost:** high
- **Important:** yes, changes access and setup for existing installations.
- **Chosen by:** user

### S2: Keep the local pilot boundary

- **Choice:** Protect against uninvited network callers, excessive privileges, removed people, SQL injection and caller-selected disk writes. Keep the existing code and session service. No operator buttons, new screens, team policy or session management.
- **Rejected:** Passwords, open registration, custom pools or SQL builder, secret watcher, installation ID, sign-out retries and a process per message. Server, database, config or secret access, a second install at the same address, changing secrets during a run and extreme load are outside the pilot. Audit waits for M4b, restore for its own change, load tests and remote access for M10.
- **Reversal cost:** medium
- **Important:** yes, sets the access boundary.
- **Chosen by:** user
