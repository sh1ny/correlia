# Proposal

## Why

M3 needs one way to select correlation rules and identify their groups before it can create incidents. This first M3 change proves the key-collision case in ID-1 and the new-member admission boundary in COR-5 without incident storage. The full incident scenarios, the hot-group run, and the owner's recorded-traffic replay remain M3 exit checks.

## What Changes

- Select every eligible rule, at most one group per rule. Priority sets evaluation and display order without suppressing matches (D28).
- Produce structured group keys with canonical hashes and separate display parts. Support grouping by host, service across hosts, and a set of label keys without topology data.
- Define per-rule thresholds for distinct active alerts (default), distinct hosts, or distinct observations (D4). A rule can cap how long an open incident admits new members. The default has no cap or quiet period.
- Extend the existing read-only rule simulator from PR #87 with an opt-in correlation preview. It explains rule decisions, keys, and policy without predicting live membership or threshold crossings.
- Group-by edits apply to new matching events. Open incidents keep their stored keys and opening rule version, so a new incident can open beside an old one (D30).

## Capabilities

### New Capabilities

- `correlation-rules`: validated rules, selection order, group identity, threshold policy, and time boundaries.

### Modified Capabilities

- `rule-simulator`: explain hypothetical correlation decisions for a single event.

## Impact

The change affects ingest configuration snapshots, the publisher version fence, the server's condition and correlation modules, and the existing simulator RPC, generated client, and CLI. It introduces no incident tables or writes. Incident lifecycle (including D6 and linking), pipeline execution, the operator API, the console, and packaging belong to later changes.

## Decision Making

DECISION_MAKING: important

Source: setting

| # | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|
| S1 | Ship rules, group keys, policy, and simulation only, as the first M3 change. | Include incident storage or pipeline changes in the same PR. | Medium | yes: sets the boundary between M3 changes | user: dispatch |
| S2 | Select every eligible rule. Priority sets order only (D28). | Stop at the highest-priority eligible rule. That would not support COR-9's cross-rule membership. | High | yes: changes rule selection and binds the pipeline | user: item 295 |
| S3 | Preserve open incidents' keys and opening rule versions when a group-by edit takes effect (D30). | Re-key existing incidents and merge or split them during publication. | High | yes: changes stored identity and lifecycle | user: item 295 |
| S4 | Keep incidents open while any member is active. A rule can stop admitting new members after an optional maximum age. | Close or replace an incident on a time limit or quiet period while members still fire. | High | yes: changes the COR-5 contract and binds later incident state | user: item 295, 2026-12-03 |

The owner approved this proposal's scope on item 295: "Approve the scope".

## Branch gate

The pinned Specwright 0.39.1 CLI reported a clean checkout and refused the usual branch creation path because Orca had already created the feature branch. Under the dispatch's approved workaround, the branch stayed at `baf2e2098f47c4e88731d5fc2b4a477b697344ac`, the tip of both `main` and the refreshed `origin/main`. Neither ref contained an archive of this change. Code and planning use the same worktree.

## Release Notes

Correlia adds correlation rule configuration and a read-only preview. Incident creation is not part of this change.

### Added

- Configure ordered rule matches, structured group keys, per-rule thresholds, and an optional maximum age for admitting new incident members. Preview the decisions by opting in to correlation in the existing rule simulator. ([#103](https://github.com/sh1ny/correlia/pull/103))
