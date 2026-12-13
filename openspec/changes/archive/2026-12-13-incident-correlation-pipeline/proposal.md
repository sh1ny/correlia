# Proposal

## Why

M3 change 3 connects the incident writer to real observations so an alert and its incident changes cannot commit separately. It covers ID-1, COR-1 through COR-7 and the automatic recovery race in COR-9, including 10,000 alerts in 60 seconds on one group. COR-2 and COR-7 exercise the existing writer's operator methods. Change 4 covers races through the new operator API. The owner judges the recorded-day replay at milestone close because it needs change 5's console.

## What Changes

- Reserve observation keys, select groups on enriched events under the processing pin and apply eligible alert changes in fence order. Recheck memberships after locking alerts. Commit incident state, membership, ledger entries, crossing work, delivery intents and the raw outcome together.
- Record per-effect counts and distinguish serialization retries from other failures. Retry contention without splitting an accepted batch. Never apply a partial set of correlation rules.
- Publish one bounded, versioned incident CloudEvent per pipeline incident ledger entry to the pinned incident destinations. Use signed webhooks and JetStream subjects `correlia.v1.incident.<tenant>.<status>`. Existing alert routes do not opt in.
- Keep the simulator's correlation preview consistent with the pipeline's evaluation policy.

## Capabilities

### New Capabilities

- `incident-correlation`: batch selection, membership races, incident effects, threshold work and hot-group correctness.
- `incident-output`: opt-in publishing and the incident CloudEvent contract.

### Modified Capabilities

- `durable-pipeline`: include correlation in atomic processing, lock order and retries.
- `incident-lifecycle`: bound shared lock use across all writers without weakening exact group checks.
- `correlation-rules`: reject publishers below version 6 so old binaries cannot erase incident subscriptions.
- `matcher-rules`: distinguish a skipped optional patch from a row that cannot fit mandatory incident deliveries.
- `rule-simulator`: explain correlation failures and the independent evaluation allowance.
- `output-delivery`: account for incident routes, immutable deliveries and replay alongside alert deliveries.
- `integration-nats`: validate stream coverage and publish incident subjects.

## Impact

The server changes configuration publication, processing, incident effect capture, queue accounting and simulation. The NATS plugin and local JetStream tooling gain incident support. A schema step protects pins and crossing work and fences old processors. A superseding ADR corrects ADR 0017's split-after-five rule and replaces the lock mapping in ADRs 0017 and 0039. No operator API, console, packaging, notification sender or new plugin protocol is part of this change.

## Decision Making

DECISION_MAKING: important

Source: setting

| # | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|
| S1 | Complete automatic correlation, durable crossing work and NATS/webhook delivery. Keep one incident per operator transaction. | Bring in M3 changes 4 to 6 or M6 notification policies. | Medium | yes: milestone boundary | user, dispatch and ADR 0039 |
| S2 | Select every matching rule once. Priority only orders evaluation and display. Keep stored keys and opening policy on edits. | First match wins or publication regroups members. | High | yes: membership | user, D28 and D30 |
| S3 | No quiet period or default cap. A cap only ends new admissions. A successor links back. Resolve only on the last clear. Count observations across reopens, including eligible observations processed after resolve but observed before it. | Split active members, reset counts or impose a lower time bound. | High | yes: lifecycle | user, D37, ADR 0039 and dispatch |
| S4 | Manual close is final. A re-fire links the destination to the closed incident. Acknowledgement only records ownership. Fold sub-effects into one entry per effect. | Reopen a closed incident, silence on acknowledgement or log each sub-effect. | High | yes: operator and ledger semantics | user, D6, D8 and dispatch |
| S5 | Use a deployment-wide list of incident output IDs from the processing pin, empty by default. | Intersect with the causing alert's routes and risk an incomplete stream. | High | yes: config and recipients | user, item 388, 2026-12-12, Q1 A |
| S6 | Send one message per pipeline incident entry, including entries below threshold, with the crossing flag. | Publish only after crossing. The console and notifications still filter on crossing. | High | yes: subscriber contract | user, item 388, Q2 A |
| S7 | Send a bounded versioned snapshot at the effect, without group values, raw labels or member lists. | Include display values that may reveal secrets. | High | yes: wire format | user, item 388, Q3 A |
| S8 | Retry the whole row with backoff for contention, serialization and changed lock sets without charging attempts. Park repeated non-transient failures for replay after five attempts. | Split a raw row or exhaust its budget on contention. | High | yes: recovery policy | user, item 388, Q4 A |

## Branch gate

Orca created `feat/incident-correlation-pipeline` before the branch gate. Specwright 0.39.1 (interface 3) reported a clean feature branch. Under the dispatch's manual gate exception, HEAD matched refreshed `origin/main` at `f4e8e17176a49a1c756cf405b7415703985bba66`. Local `main` was 98 commits behind. Neither ref had an archive with this name. Code and planning share the worktree.
