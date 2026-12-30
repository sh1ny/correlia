# correlation-rules Specification

## Purpose

Defines which correlation rules apply to an event, how they identify groups, and which threshold and time policies apply to each group.

## Requirements

### Requirement: Publish correlation rules with the ingest configuration

Format-version-2 ingest JSON and YAML SHALL accept an optional top-level `correlation` section. Publication SHALL validate the whole section and guard additions, edits, removal and rollback with `expected_active_snapshot` under the publication lock. An empty section SHALL be omitted from persisted snapshot content. Publication SHALL NOT change existing pins.

#### Scenario: Publish and restore a correlation section
- **WHEN** an operator publishes a valid correlation section with the current active snapshot ID, then restores earlier rules at a higher revision with the new active ID
- **THEN** each publication becomes active atomically and an already-pinned row still names its original snapshot

#### Scenario: Stale or omitted expectation for a rule edit
- **WHEN** a publication adds, changes or removes a nonempty correlation section and omits the expectation or names the wrong active snapshot
- **THEN** the publisher rejects it and the active snapshot does not change

#### Scenario: Exact restart with no rules
- **WHEN** a bootstrapped configuration is read with an omitted or explicitly empty correlation section
- **THEN** both forms produce the same public snapshot and ID as the configuration without correlation rules

#### Scenario: Explicit defaults canonicalize
- **WHEN** otherwise equal configurations differ only in spelling out default fields or the order of the selected label keys
- **THEN** they produce the same public snapshot and ID, and restarting with either does not require a new expectation

#### Scenario: Invalid rule blocks publication
- **WHEN** a document contains duplicate rule IDs, an invalid condition, or an invalid grouping or policy field
- **THEN** the publisher returns a field error and activates none of the rules

### Requirement: Select every eligible rule in priority order

Rule conditions SHALL use the shared matcher language. Each matching rule with all required grouping values SHALL select one group. Selection SHALL evaluate higher numeric priorities first and break ties in file order. No matching rule SHALL suppress another matching rule.

#### Scenario: Overlapping rules with a priority tie
- **WHEN** an event matches two rules with the same priority and one with a higher priority and all three can compute a group
- **THEN** the higher-priority rule appears first and both tied rules follow in file order, each with its own group

#### Scenario: Higher-priority rule cannot produce a group
- **WHEN** a higher-priority rule's condition matches but a required grouping field is absent and a lower-priority rule is eligible
- **THEN** only the lower-priority rule selects a group

### Requirement: Hash a structured group key

A group key SHALL have a SHA-256 digest of a canonical structured tuple of its dimensions and separate display parts. It SHALL preserve dimension names and full value identity, independent of display formatting. The rule ID scopes the group identity. Evaluation SHALL compute keys from the supplied rule's grouping, not from an active or stored rule it did not receive.

#### Scenario: ID-1 delimiter-bearing tuples
- **WHEN** the same rule computes keys for `(host='a|service=b', service='c')` and `(host='a', service='b|service=c')`
- **THEN** the two groups have distinct digests and each displays its own host and service parts

#### Scenario: A group-by edit changes the computed key
- **WHEN** a rule changes its grouping dimensions and an event can be grouped under each version
- **THEN** evaluation with the new rule computes a different key and evaluating with the old rule again returns the original key

#### Scenario: An identity component is stored as a digest
- **WHEN** a grouping selector reads a canonical identity component stored as a digest and another event carries inline text spelling that digest
- **THEN** the two groups have different keys, and the digest-form display part is marked as a digest rather than shown as the original value

#### Scenario: Long values share the same visible prefix
- **WHEN** two canonical values have the same first 256 scalars but differ beyond that prefix
- **THEN** both display parts indicate truncation and the digests differ

### Requirement: Group without topology data

Grouping SHALL support explicit selectors, same host, same service across hosts, and a specified set of labels. Same host SHALL include the alert namespace. Service and label helpers SHALL include the namespace unless the rule explicitly groups across namespaces. A rule SHALL be ineligible if a required grouping value is absent. Host and service helpers SHALL default to `identity_fields.host` and `identity_fields.service` and allow explicit selectors instead.

#### Scenario: Same service across two hosts
- **WHEN** two events in the same namespace have the same service identity but different host identities
- **THEN** a same-service rule gives them the same service key and a same-host rule gives them different host keys

#### Scenario: Group by a selected label set
- **WHEN** two events in the same namespace have the same values for the selected labels but different values for unselected labels
- **THEN** a label-set rule gives them the same key regardless of label iteration order

#### Scenario: Missing host or service
- **WHEN** a host-only event matches a same-service rule's condition and has no service value
- **THEN** the rule selects no group and identifies the missing service selector

#### Scenario: A present empty label is not missing
- **WHEN** two events match the rule's condition and one explicitly carries an empty value for a selected label while the other omits the label
- **THEN** the empty value produces a key and the absent value reports the missing selector

#### Scenario: Separate namespaces unless explicitly shared for grouping
- **WHEN** two events have the same host, service and selected labels in different namespaces
- **THEN** their same-host keys differ, and their service or label keys match only for a rule that enables grouping across namespaces

#### Scenario: An explicit selector supplies a host value
- **WHEN** two events in the same namespace lack `identity_fields.host` but carry the same `labels.instance` value and the rule names `labels.instance` as its host selector
- **THEN** the events share the same host key without an alias lookup or a fallback

### Requirement: Count threshold contributions per rule

Each threshold SHALL be a positive count, of distinct active alert fingerprints by default. For hosts, it SHALL count distinct namespace and host pairs among active members. For observations, it SHALL count distinct applied firing event IDs assigned to the incident while it is open: from opening until resolution or manual close, and again from each reopen, with no rolling window. A crossing occurs only when a count moves from below the threshold to at least the threshold.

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

### Requirement: An optional cap limits admission of new members

A rule SHALL have no admission cap unless it sets a positive `max_open_seconds`. For a capped rule, the policy SHALL return `not_admitting` for a new member observed at or after the incident's opening observed time plus the cap. It SHALL return `admit` for an active member regardless of elapsed time. The policy SHALL return no incident lifecycle transition. There is no quiet period.

#### Scenario: COR-5 uncapped policy keeps admitting
- **WHEN** an uncapped rule evaluates a new member observed any amount of time after the incident's opening observed time
- **THEN** the policy returns `admit`

#### Scenario: COR-5 cap boundary and active-member exemption
- **WHEN** a rule capped at 300 seconds evaluates new members observed one nanosecond before the deadline, at the deadline, and one second after it, and an active member observed one second after it
- **THEN** the policy returns `admit`, `not_admitting`, `not_admitting` and `admit`, without any lifecycle transition

#### Scenario: Only observed time is an input
- **WHEN** a caller supplies opening and candidate observed times and the event's source and processing times disagree with them
- **THEN** the result depends only on the supplied observed times, cap and active membership, not on any other timestamp

#### Scenario: Invalid cap
- **WHEN** a rule declares a zero, negative or non-integer `max_open_seconds`
- **THEN** validation reports a field error rather than accepting an immediately capped or uncapped rule

### Requirement: Evaluate policy from the supplied rule version

Threshold contribution, crossing and admission functions SHALL use only the threshold unit, host selector, threshold count and cap of the rule version their caller supplies. They SHALL NOT read the active snapshot or any rule version they did not receive, so a later publication cannot change their result for a supplied version.

#### Scenario: Two versions of one rule give their own admission answers
- **WHEN** the same opening and candidate observed times are evaluated for a new member observed 301 seconds after opening, once with an uncapped version of a rule and once with a later version of the same rule ID capped at 300 seconds
- **THEN** the uncapped version returns `admit` and the capped version returns `not_admitting`

#### Scenario: An edited or removed rule's earlier version still answers
- **WHEN** a publication changes a rule's threshold count from three to five, or removes the rule, and a caller then evaluates a count move from two to three with the earlier rule version
- **THEN** the function reports a crossing, and its result is the same whichever snapshot is active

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

#### Scenario: AS4 Guarded restore
- **WHEN** a publisher restarts with an assigned file, edits or removes the assignment, then restores it at a higher revision
- **THEN** exact restart preserves the pin, changes need the current expectation and restore requires the key locally
