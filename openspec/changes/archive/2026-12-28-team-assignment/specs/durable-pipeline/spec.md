# Spec Delta

## ADDED Requirements

### Requirement: Assignment commits under the processing pin

Step 29 SHALL install assignment writes and require processor 3 for changes to pending raw rows. Alert and incident assignments SHALL commit with the raw outcome or not at all. Retries use the original pin. Explicit raw replay uses the active snapshot at replay commit. Delivery replay SHALL NOT assign anything.

#### Scenario: AS18 Offline cutover
- **WHEN** a populated step-28 database upgrades twice or fails inside step 29, and an old processor tries to finish, fail, defer or delete pending work after success
- **THEN** failure rolls back the step, success preserves old rows and pins, processor 2 gets `outdated pipeline processor` with no partial effects and processor 3 can finish once

#### Scenario: AS19 Retry and replay
- **WHEN** a delivery insert aborts an assigned batch under A, B activates, and work is retried automatically or explicitly replayed as failed raw under B before C activates
- **THEN** nothing leaks on abort, retry uses A, raw replay uses B for enrichment and new openings, and replaying the delivery later changes neither key

#### Scenario: AS21 Query under a pin
- **WHEN** a staged query supplies an accepted team label under A and B activates before commit
- **THEN** the stored key follows the final label from A and the opening uses A even when that label differs from the rule team
