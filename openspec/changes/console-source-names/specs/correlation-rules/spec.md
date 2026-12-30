## MODIFIED Requirements

### Requirement: Fence configuration publishers that do not understand correlation rules

The database SHALL reject configuration publications below version 7 after step 29 and below version 8 after step 30, even when the publication's active-snapshot expectation matches. Operators SHALL use an offline upgrade. The fence does not authorize mixed-version operation or a downgrade.

#### Scenario: An older publisher attempts to erase correlation rules
- **WHEN** a publisher at version 3 attempts to activate a new revision after the fence is installed
- **THEN** PostgreSQL rejects the write and the prior active snapshot stays active

#### Scenario: The previous publisher cannot erase a reopen window
- **WHEN** a rule has `reopen_seconds: 0` and a version-4 publisher submits a later revision from an older file that omits the field, with a matching active-snapshot expectation
- **THEN** PostgreSQL rejects the write with `outdated configuration publisher`, the active snapshot is unchanged and the rule's window stays 0

#### Scenario: The current publisher changes the configuration
- **WHEN** a version-8 publisher submits a valid revision under the snapshot guard
- **THEN** the revision can become active without changing prior pins

#### Scenario: A version-5 publisher cannot erase incident subscriptions
- **WHEN** a version-5 publisher submits a later revision with a matching active-snapshot expectation
- **THEN** PostgreSQL rejects the write with `outdated configuration publisher` and the active snapshot is unchanged

#### Scenario: AS5 An old publisher cannot erase assignment
- **WHEN** a version-6 publisher submits a higher revision that omits an assigned team with the right expectation, or attempts a new publication on an empty registry
- **THEN** PostgreSQL rejects the write with `outdated configuration publisher` and the active snapshot stays unchanged

#### Scenario: SN4 The previous publisher cannot drop names
- **WHEN** step 30 meets a version-7 publication holding the publication lock
- **THEN** the step waits for that transaction to finish. Once the step commits, an absent marker or version 7 cannot insert a snapshot or secret commitment, even on an empty installation or with the right expectation
- **AND** the error is `outdated configuration publisher` with SQLSTATE `55000`. No partial revision becomes active. A failed step leaves the previous check in place until a successful restart
