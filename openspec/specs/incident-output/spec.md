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

Each pipeline incident activity entry SHALL produce one structured CloudEvent per subscribed destination subject to output storage policy, including below threshold. Its stable UUID SHALL identify the effect, distinct from the cause. The bounded v1 snapshot SHALL describe that version's state without group values, labels, members or credentials. A folded sub-effect, an internal count change alone and an operator action SHALL produce no separate message here.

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
