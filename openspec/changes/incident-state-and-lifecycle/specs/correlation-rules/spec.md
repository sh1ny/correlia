# Spec Delta

## MODIFIED Requirements

### Requirement: Count threshold contributions per rule

Each threshold SHALL be a positive count. It SHALL count distinct active alert fingerprints by default. When configured for hosts, it SHALL count distinct namespace and host pairs among active members. When configured for observations, it SHALL count distinct applied firing event IDs assigned to the incident while it is open: from opening until resolution or manual close, and again from each reopen, with no rolling window. A crossing occurs only when a count moves from below the threshold to at least the threshold.

#### Scenario: An active alert updates without adding a member
- **WHEN** a new firing observation applies to an active member with the same fingerprint
- **THEN** the active-alert contribution still has the same fingerprint and the observation contribution has the new event ID

#### Scenario: Hosts are distinct by namespace and unknown hosts add zero
- **WHEN** active members have two service alerts on the same host in one namespace, an identically named host in another namespace, and a member with no host value
- **THEN** the contribution identities contain two distinct host keys and the missing host adds none without changing rule selection

#### Scenario: Recovery, stale event and duplicate cannot inflate the count
- **WHEN** a recovery, a stale observation, or a duplicate is presented to the contribution policy
- **THEN** the function returns no observation contribution for any of them, and a member supplied as inactive adds no active-alert contribution

#### Scenario: Crossing at, above, and while already over the threshold
- **WHEN** a threshold is three and the count moves from two to three or from two to four
- **THEN** each change is a crossing, while a move from three to four or three to two is not

#### Scenario: The count drops below and recrosses
- **WHEN** a threshold is three and the count moves from three to two and then back to three
- **THEN** the function reports no crossing on the decrease and one crossing on the increase
- **AND** this is the pure threshold predicate only: an incident that already crossed keeps its first crossing (see the incident-lifecycle latch requirement) and gains no new `threshold_crossed` entry

### Requirement: Fence configuration publishers that do not understand correlation rules

The database SHALL reject configuration publications below publisher version 5, the first version that reads and writes `reopen_seconds`, once this change's schema step is installed, even when the publication's active-snapshot expectation matches. Operators SHALL use an offline upgrade. The fence does not authorize mixed-version operation or a downgrade.

#### Scenario: An older publisher attempts to erase correlation rules
- **WHEN** a publisher at version 3 attempts to activate a new revision after the fence is installed
- **THEN** PostgreSQL rejects the write and the prior active snapshot stays active

#### Scenario: The previous publisher cannot erase a reopen window
- **WHEN** a rule has `reopen_seconds: 0` and a version-4 publisher submits a later revision from an older file that omits the field, with a matching active-snapshot expectation
- **THEN** PostgreSQL rejects the write with `outdated configuration publisher`, the active snapshot is unchanged and the rule's window stays 0

#### Scenario: The current publisher changes the configuration
- **WHEN** a version-5 publisher submits a valid revision under the snapshot guard
- **THEN** the revision can become active without changing prior pins

## ADDED Requirements

### Requirement: A rule sets a reopen window

A rule SHALL accept an optional integer `reopen_seconds` from 0 to 2147483647, default 300; 0 turns reopening off. At the incident-lifecycle selection order's reopen step, after rejoin and admitting, only the group's latest incident can reopen, for an alert observed before its automatic resolve plus this window, with no lower bound. Canonical content SHALL omit it at 300, so configurations that never set it keep their snapshot IDs. The incident's opening rule version SHALL supply the window.

#### Scenario: Default and explicit default canonicalize
- **WHEN** two otherwise equal configurations differ only in leaving `reopen_seconds` out and setting it to 300
- **THEN** both produce the same public snapshot and ID as a configuration published before the field existed

#### Scenario: Zero is kept
- **WHEN** a rule sets `reopen_seconds: 0`
- **THEN** the snapshot content holds `reopen_seconds: 0` and has a different ID from the default

#### Scenario: The opening rule version supplies the window
- **WHEN** an incident opens under a rule with `reopen_seconds: 0` and resolves, the rule is published again with `reopen_seconds: 300` and the same group key, and a matching alert fires 10 seconds after the resolve
- **THEN** a new incident opens, linked to the resolved one with reason `resolved`, and the resolved incident stays `resolved`

#### Scenario: The preview shows the window
- **WHEN** a simulation matches three rules that set `reopen_seconds` to 0, leave it out, and set it to 3600
- **THEN** their previews show reopen windows of 0, 300 and 3600, and the simulate CLI's text output shows reopening off, a 300-second window and a 3600-second window

#### Scenario: Invalid window
- **WHEN** a rule sets `reopen_seconds` to a negative number, a non-integer or 2147483648
- **THEN** validation reports a field error naming `reopen_seconds` and nothing is published
