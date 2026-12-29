# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Script calls the endpoint, which calls People. |
| T2 State | No | The same grant or absence represents membership. |
| T3 Concurrency | Yes | Admin edits can race removal. |
| T4 Boundaries | Yes | The JSON argument and generated client change. |
| T5 Volume | No | One existing edit, no new collection. |
| T6 Risk | Yes | A mistake revokes access. |

TIER: FULL

## Context

See proposal.md. Baseline 641d60ec. Paths below start in `correlia_server`. The coordinator runs the independent design review, at most two rounds. The draft authorizes neither design nor build.

## Decisions

### D1: Require a string on the existing call

- **Choice:** Recommend `teams/setMember {"key":"blue","email":"sam@example.org","role":"remove"}`. Use `viewer` or `operator` to grant. Only an exact match removes. A stale but valid removal value or wrong existing address can still remove someone.
- **Rejected:** `teams/removeMember {"key":"blue","email":"sam@example.org"}` makes intent clearer and keeps deletion out of the role field. But a copied removal path still deletes, even with an extra `role` intended to grant. It needs a sixth authorized method.
- **Reversal cost:** Low now, high once clients ship.
- **Important:** yes, caller contract.
- **Chosen by:** agent recommendation only, pending owner approval of the form and script.

Both options require a non-nullable setter. Estimated changed lines, counting both sides:

| Form | Code including script | Tests | Generated |
|---|---:|---:|---:|
| Required string through People | 25 | 105 | 12 |
| Separate method delegating removal to existing nullable People, setter rejects `remove` | 35 | 115 | 85 |

The first changes two dispatch lines, a client argument and comment, and a test argument. The second adds about 25 dispatch, 14 client, 35 test helper and one protocol line. Compare `lib/src/generated/endpoints.dart:1142-1173`, `../correlia_client/lib/src/protocol/client.dart:651-665`, `test/integration/test_tools/serverpod_test_tools.dart:1610-1646` and `lib/src/generated/protocol.yaml:47`. The second saves internal test edits but needs independent allowed, denied and effect cases plus entries in the lists below.

### Authorization and errors

Serverpod 4.1.0 checks login before parsing declared parameters. A missing key in the JSON map and a null value take the same branch. It ignores undeclared names. See `package:serverpod/src/server/endpoint_dispatch.dart:159-200`, `endpoint_parameter_helper.dart:15-38` and `server.dart:258-260`. No custom decoder. With otherwise valid arguments on a ready server:

| Input | Anonymous | Signed-in non-admin | Admin |
|---|---|---|---|
| Omitted, only `rol`, or null | 401 empty | 400 plain text `Missing required query parameter: role` | Same 400 text |
| Unknown string | 401 | 400 `PeopleException` reason `notAdmin` | 400 `TeamException` reason `invalidRole` |
| `remove` for an active member | 401 | 400 `notAdmin` | 200, no result |

Two temporary real HTTP tests on main passed. Using `operatorRpc` against the test server, `people/changeRole` gave the first row for all three inputs and caller classes. Omitting or nulling the required string `key` on `teams/setMember` gave the admin the same text ending in `key`. The current nullable `role` cannot prove its own future response. TM10 and TM11 exercise that exact path during apply.

The parser runs before Correlia's admin check. It reveals a required parameter name, no team, person, membership or admin status. AC15 explicitly covers business inputs and the access list requires authorization before business work. Neither needs rewriting. Keep `lib/src/people/sign_in_module.dart:98`, `test/support/approved_calls.dart:70` and AC16's decodable cases in `test/e2e/call_access_e2e_test.dart:349-352,701-734`. A new method would need its own entry in each and in AC1. Test malformed requests separately. Narrow “whatever they sent” in `lib/src/endpoints/teams_endpoint.dart:8-12` and `../docs/sign-in.md:194` to decoded requests.

### Edit and script

Require `String role` in `lib/src/endpoints/teams_endpoint.dart:50-60` and `lib/src/people/people.dart:174-213`. Keep validation inside `_asAdmin`. Check admin before email, lock all active admins and the target by UUID, recheck admin, validate key then role, find team then active target. No team lock. Delete only for `remove`, omit the role binding on delete, otherwise upsert. Never store `remove`. Both repetitions succeed. See `people.dart:242-282`.

In `tool/team_session.py:63-97`, retain the path allowlist and JSON object check. Check `body.get('role')` against a tuple of the three exact strings for this call only. This catches missing, null, unknown and even unhashable JSON values locally. Name the choices, send no later lines and sign out. Leave authorization, mailbox and team checks to the server.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Timing | Before 0.2.0 | Null compatibility | Low | yes | user |
| D1 | Removal | Required string | Sixth call | Low now | yes | agent proposal, owner pending |

## Assumptions

None.

## Carried constraints

- **C1:** Only explicit `remove` clears membership through this call. Kind: invariant. Destination: ADR 0061

## Diagrams (FULL)

T1
```mermaid
flowchart LR
  Script --> TeamsEndpoint --> People --> PostgreSQL
```
T3
```mermaid
flowchart LR
  Edit --> Locks[Ordered person locks]
  Removal --> Locks
  Locks --> Recheck --> Write
```
T4
```mermaid
flowchart LR
  Login --> Decode{Required string?}
  Decode -->|No| Error[400]
  Decode -->|Yes| Admin --> Validation
```

## State & Ownership (FULL)

| State | Writer | Lifetime | Invalidation | Authority |
|---|---|---|---|---|
| Grant | People | Until replaced or removed | Next committed edit or person removal | PostgreSQL team_member |

## Failure & Visibility (FULL)

| Failure | Effect | Recovery | Retry | Who sees it |
|---|---|---|---|---|
| Script or server refusal | No edit | Correct input | New script session | Admin sees diagnostic |
| Connection lost | Commit uncertain | Read members first | Repeat only if still intended | Caller sees transport error |

## Resource Bounds (FULL)

| Work | Bound | At limit | Timeout | At 10x / 100x |
|---|---|---|---|---|
| One request | Three literal comparisons, existing admin set plus one target | Wait on same locks | Existing DB policy, script 30 s at line 32 | More admins increase lock work, no extra query |

## Flow & State Gaps (FULL)

One transaction rolls back on failure before commit. Last authorized edit wins. Person removal clears an earlier grant or makes the later edit fail. A lost reply is not proof of rollback.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Revisit when |
|---|---|---|---|
| Required parameter | Reuse Serverpod | Null cannot reach deletion | Decoder changes |
| Script check | Extend existing | Reject before sending | Accepted values change |

## Risks / Trade-offs

A valid wrong target still passes. Check the member list before repeating an uncertain edit.

## ADRs

- **In force, constraining this change:** 0046, 0048, 0055, 0060. Keep the five calls and lock rules.
- **To record during apply:** ADR 0061 extends 0060 for C1 because the wire contract binds clients and server. Do not edit 0060.
