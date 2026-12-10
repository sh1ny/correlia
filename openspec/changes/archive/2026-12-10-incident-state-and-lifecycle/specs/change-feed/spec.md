# Spec Delta

## MODIFIED Requirements

### Requirement: Append-only activity ledger

Each visible change SHALL write one activity entry in the same transaction: alert creation, status, severity and display-field changes, and incident-lifecycle's incident changes. An entry SHALL hold its feed position (transaction id, sequence id), change time, entity kind, id and version after the change, change kind, and actor: the pipeline with its causing raw delivery and event, or an operator with an authentication reference and no causing event.

Entries SHALL never be updated or deleted.

#### Scenario: Firing then resolved writes two entries
- **WHEN** an alert is created firing and later resolved by a newer observation
- **THEN** two activity entries exist for it, with versions 1 and 2, kinds created and resolved, and each names its causing event id

#### Scenario: Rolled-back change leaves no entry
- **WHEN** a raw row's transaction applies a state change and then rolls back
- **THEN** no activity entry from that transaction exists, and the retry that commits writes exactly one entry per visible change

#### Scenario: An operator action names its actor
- **WHEN** an operator acknowledges an incident
- **THEN** one activity entry exists with entity kind `incident`, change kind `acknowledged`, actor kind operator and the operator's reference, and no causing event id

#### Scenario: An operator action without an actor is refused
- **WHEN** an operator action is submitted with an empty operator reference
- **THEN** it fails with `actor_required` and writes no entry
