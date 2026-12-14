# incident-output Specification

## Purpose

Defines who receives incident changes and which point in an incident's history each message describes.

## Requirements

### Requirement: Pin incident destinations independently

Format-version-2 configuration SHALL accept a deployment-wide `incident_output_ids` list of distinct registered webhook or `output-nats` IDs, independent of source and matcher routes. Empty and omitted lists SHALL produce identical snapshots. Publication SHALL guard changes with the expected active snapshot and preserve old pins. A publisher that cannot preserve incident routes SHALL NOT activate a snapshot.

#### Scenario: Explicit opt-in
- **WHEN** a row pinned with a webhook and NATS as incident outputs has no alert routes and the next publication removes both subscriptions
- **THEN** each pipeline incident entry from that row targets both original destinations, no canonical alert delivery is queued and later pins send neither incident copy

#### Scenario: Empty or absent subscription
- **WHEN** an existing alert-only configuration restarts with an empty list in place of omission
- **THEN** the snapshot ID is unchanged and no incident message reaches an alert output

#### Scenario: Invalid or stale publication
- **WHEN** a list contains duplicate, malformed, missing or unsupported output IDs, a change lacks a valid expectation or an obsolete publisher attempts activation
- **THEN** publication fails without changing the active snapshot, pins or credentials

### Requirement: Snapshot each pipeline incident effect

Each pipeline incident activity entry SHALL produce one structured CloudEvent per subscriber subject to output storage policy, even below threshold. Its stable UUID SHALL identify the effect, not the cause. The bounded v1 snapshot SHALL describe that version's state without group values, labels, members or credentials. Folded sub-effects and internal count changes SHALL NOT produce separate messages. Operator publications follow the close, merge and split rule.

#### Scenario: Threshold one
- **WHEN** one firing opens an incident and crosses at once
- **THEN** each subscriber gets `opened` at version 1 with crossed false and `threshold_crossed` at version 2 with crossed true, distinct IDs and equal bytes across destinations for each version

#### Scenario: Several effects in one batch
- **WHEN** joins, severity changes, departures, a resolution and a reopen occur in the same batch
- **THEN** each message identifies its own cause, incident, opening rule version, group digest, status, admission, counts and current and peak severity as of its ledger version, even if delivered out of order

#### Scenario: Folded and internal changes
- **WHEN** a member joins with a higher severity, then a repeat moves its host and increments an observation count without crossing, and an operator acknowledges
- **THEN** only the join produces a pipeline incident message, with the new severity and no separate severity, count, host or operator message

#### Scenario: Sender data stays private
- **WHEN** alerts contain sensitive or NUL-bearing group values, display text, labels and host names and the group grows
- **THEN** the payload contains the group digest but none of those values, member lists, secret references or signing material and remains within the fixed snapshot bound

### Requirement: Publish close and both sides of a merge or split

A manual close, merge or split SHALL publish a bounded v1 snapshot per effect to every incident subscriber under one active configuration. Each SHALL include its own stable UUID and null `cause_event_id` and omit actor, request key, notes and member data. Only move entries SHALL include a decimal `related_incident_id`. `already_closed` and other operator actions SHALL send nothing. Delivery SHALL be at least once with no order or atomicity across destinations.

#### Scenario: A message-only consumer sees a merged incident close
- **WHEN** a merge moves all firing members from an open incident into another and makes the target cross its threshold, while opted-in NATS and webhook subscribers are configured
- **THEN** each destination gets `merged_out` with closed status and zero members, `merged_in` with the target's updated count, and its separate `threshold_crossed` version; matching deliveries have identical bytes, distinct effects have distinct UUIDs, and applying per incident version leaves the source closed and the target current

#### Scenario: A message-only consumer sees the split child
- **WHEN** a split moves one firing alert into a new non-admitting incident while the source remains open
- **THEN** subscribers get `split_out` on the source and `split_opened` on the child, cross-referenced by incident ID, with each effect's count, version and status; a first crossing appears separately if it occurs

#### Scenario: Internal data and other operator actions do not publish
- **WHEN** an incident has a private note, a sensitive group display value and a member with sensitive labels, and operators acknowledge, clear ownership, link, add a note, merge or split, and close
- **THEN** only the merge, split and close effects create incident messages and their payloads contain no note, credential, actor, sender value, request key or member identifier

#### Scenario: Unsubscribed operations do not queue messages
- **WHEN** no incident destination is configured and an authorized operator closes, merges or splits an incident
- **THEN** the action and ledger commit, with any crossing work, and neither an alert-only destination nor any other output receives an intent

#### Scenario: A message-only consumer sees a manual close
- **WHEN** an operator closes an open incident with firing members, or closes a resolved incident, with NATS and webhook incident subscribers
- **THEN** each subscriber gets exactly one `closed` snapshot at the next version, with the same effect UUID and bytes, `cause_event_id` null and no `related_incident_id`; status is closed and any firing members stay attached
- **AND** applying the new version leaves a message-only consumer with the closed incident, even if an older open snapshot arrives afterwards

#### Scenario: A repeat close sends no new snapshot
- **WHEN** a caller closes an incident with a new request key after another close committed, including with a stale version
- **THEN** the call reports `already_closed` and the incident, ledger and delivery intents are unchanged
