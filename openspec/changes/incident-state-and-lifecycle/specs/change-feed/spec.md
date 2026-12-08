# Spec Delta

## MODIFIED Requirements

### Requirement: Append-only activity ledger

Every visible alert state change and every visible incident change SHALL write one activity entry, in the transaction that makes the change. A visible alert change is creation, a status change, a severity change or a display-field change; visible incident changes are listed by the incident lifecycle. An entry SHALL hold:
- a feed position of (transaction id, sequence id);
- the change time;
- the entity kind, entity id and entity version after the change;
- the change kind;
- the actor: the pipeline, with the raw delivery and event that caused it, or an operator, with the operator's reference from authentication and no causing event.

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
