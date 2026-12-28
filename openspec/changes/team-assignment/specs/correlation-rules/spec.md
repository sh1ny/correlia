# Spec Delta

## ADDED Requirements

### Requirement: An optional team names a registered key

In ingest formats 2 and 3 a correlation rule MAY name a team with `team`. The publisher SHALL require an exact team key, validate in file order before activation and never create teams. Canonical rules SHALL preserve a supplied key and omit the field otherwise. Publication guards apply to this field as to any other rule edit. A draft checks syntax only.

#### Scenario: AS1 JSON and YAML preserve keys
- **WHEN** equivalent JSON and YAML rules name the same registered key in each format, or both omit it
- **THEN** equal input gives equal snapshot bytes and IDs, omission matches the pre-upgrade bytes and ID, and changing only the key changes the ID but not the group digest

#### Scenario: AS2 Malformed assignment
- **WHEN** a rule supplies null, a non-string, empty text, unpaired surrogate after decoding or a NUL in its team
- **THEN** the document fails at `correlation.rules[i].team` with `invalid_team`, without quoting the value or changing the active configuration

#### Scenario: AS3 First missing key
- **WHEN** a valid guarded publication names two absent teams in reverse priority order, a display name, a case or space variant, or any team on an empty installation
- **THEN** the first absent key in file order gets `ingest bootstrap config correlation.rules[i].team: unknown_team`, without key text, registry changes, imports or activation, while a syntactically valid draft can still be simulated

#### Scenario: AS4 Guarded restore and transfer
- **WHEN** an assigned file is restarted, edited, removed, restored at a higher revision or published against another registry
- **THEN** exact restart preserves the pin, changes need the current expectation, and publication including restore requires the key locally even if another installation has accepted the file

## MODIFIED Requirements

### Requirement: Fence configuration publishers that do not understand correlation rules

The database SHALL reject configuration publications below publisher version 7, the first version that preserves team assignments, after step 29, even when the publication's active-snapshot expectation matches. Operators SHALL use an offline upgrade. The fence does not authorize mixed-version operation or a downgrade.

#### Scenario: An older publisher attempts to erase correlation rules
- **WHEN** a publisher at version 3 attempts to activate a new revision after the fence is installed
- **THEN** PostgreSQL rejects the write and the prior active snapshot stays active

#### Scenario: The previous publisher cannot erase a reopen window
- **WHEN** a rule has `reopen_seconds: 0` and a version-4 publisher submits a later revision from an older file that omits the field, with a matching active-snapshot expectation
- **THEN** PostgreSQL rejects the write with `outdated configuration publisher`, the active snapshot is unchanged and the rule's window stays 0

#### Scenario: The current publisher changes the configuration
- **WHEN** a version-7 publisher submits a valid revision under the snapshot guard
- **THEN** the revision can become active without changing prior pins

#### Scenario: A version-5 publisher cannot erase incident subscriptions
- **WHEN** a version-5 publisher submits a later revision with a matching active-snapshot expectation
- **THEN** PostgreSQL rejects the write with `outdated configuration publisher` and the active snapshot is unchanged

#### Scenario: AS5 An old publisher cannot erase assignment
- **WHEN** a version-6 publisher submits a higher revision that omits an assigned team with the right expectation, or attempts a new publication on an empty registry
- **THEN** PostgreSQL rejects the write with `outdated configuration publisher` and the active snapshot stays unchanged
