# Spec Delta

## MODIFIED Requirements

### Requirement: Operator-owned stream
The plugin SHALL never create, update or delete a stream. Configuration SHALL fail when no stream captures the event subject prefix. An incident subscription SHALL also require that same configured stream to capture all `correlia.v1.incident.>` subjects. The plugin SHALL report the capturing stream's duplicate window.

#### Scenario: Stream captures the subjects
- **WHEN** a stream capturing `correlia.v1.ev.>` exists at configuration
- **THEN** configuration succeeds and the plugin reports that stream's name and duplicate window

#### Scenario: No stream for the subjects
- **WHEN** no stream captures the configured subject prefix
- **THEN** configuration is rejected with field error `stream` and error class `stream_missing`, and no stream is created

#### Scenario: Opted-in stream covers both families
- **WHEN** the configured stream covers all event and incident subjects with one or more complete filters
- **THEN** configuration succeeds for an incident subscription and reports that stream's duplicate window

#### Scenario: Incident coverage is partial or separate
- **WHEN** the selected stream captures all events but only some incident statuses or a different stream captures incidents
- **THEN** incident-enabled configuration fails with `stream_missing`, no stream changes and the event-only configuration still succeeds

## ADDED Requirements

### Requirement: Publish incident effects on status subjects

The plugin SHALL publish v1 incident CloudEvents to `correlia.v1.incident.<tenant>.<status>` using only safe tenant tokens and `open`, `resolved` or `closed` status. It SHALL preserve exact bytes and CloudEvent headers, use the effect UUID for `Nats-Msg-Id` and require acknowledgement from the configured stream. Invalid messages SHALL NOT affect valid siblings.

#### Scenario: Mixed delivery and redelivery
- **WHEN** an alert and incident effects for all three statuses share an output and one effect is redelivered within the duplicate window
- **THEN** the event subject is unchanged, each incident appears once under its status with the stored bytes, matching headers and UUID, and the duplicate acknowledgement completes delivery

#### Scenario: Invalid incident subject
- **WHEN** an incident tenant contains a wildcard or the status is unknown beside a valid message
- **THEN** only the invalid item is rejected with `invalid_subject_token` and the valid sibling publishes
