## MODIFIED Requirements

### Requirement: Maintain production queues as a signed-in person

The bundle SHALL support listing and replaying dead deliveries locally with a current admin session obtained by email code. It SHALL NOT create, stage or use an operator credential pair. The shipped recipe SHALL request device sign-out for every session it obtains, after a completed replay as well as after a refusal.

#### Scenario: PK32 Maintenance with a code
- **WHEN** an invited admin obtains a code through the private mailbox, lists dead deliveries with the shipped recipe and replays one eligible occurrence after repairing its destination
- **THEN** the original delivery reaches the destination, the replay names that person and no session or code appears in command arguments, output or logs of the recipe

#### Scenario: PC8 Maintenance refuses other credentials
- **WHEN** an operator, a viewer, a caller with a wrong code or a holder of a machine token tries to list or replay deliveries
- **THEN** the caller gets no queue data, nothing is replayed, the recipe requests device sign-out for any session it obtained and the bundle never generates or stages queue secrets
