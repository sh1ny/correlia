# rule-simulator

## MODIFIED Requirements

### Requirement: Simulate one event against active or draft rules

The system SHALL offer a read-only simulation on the local console API. Its input is exactly one of: a canonical event as CloudEvent JSON, or a stored event's ID and `observed_at`, with an optional disposition. An optional draft matcher section is also accepted. Without a draft it SHALL use the active snapshot's matcher section. A draft SHALL use only the active outputs and secrets, and SHALL always count as new matcher content. A request whose `Host` or `Origin` the transport filter refuses SHALL get an empty HTTP 403 before the local rule runs (method-access); every other failure of the local rule SHALL get the console access error. Neither SHALL evaluate the input.

#### Scenario: Simulate a pasted event against the active rules
- **WHEN** an operator submits a valid CloudEvent JSON event with no draft while a matcher snapshot is active
- **THEN** the result names the active snapshot ID and revision and contains one trace entry per active rule in document order

#### Scenario: Simulate a stored event against a draft
- **WHEN** an operator submits a stored event's ID and `observed_at`, whose kept member the stored fields identify, and a valid draft matcher section
- **THEN** the simulator decodes the event's raw row as the pipeline decoded it, including the admission metadata of a stream row, evaluates the member the pipeline kept, identified from stored fields, against the draft rules, and marks the rule source as `draft`

#### Scenario: Future-dated row and its later ready row
- **WHEN** a non-stream event was stored as `future_dated` and later stored again as `ready` at a later `observed_at`, and the operator simulates each key in turn
- **THEN** each simulation uses its own row's raw row, pin and disposition

#### Scenario: Several rows at one key
- **WHEN** more than one disposition is stored for the given ID and `observed_at` and no disposition is given
- **THEN** the simulator uses the non-`future_dated` row, and a given disposition selects that row

#### Scenario: Same-identity alerts in one raw batch
- **WHEN** a raw batch holds two alerts with the same fingerprint and observation key but different descriptions, and a rule matches only one description
- **THEN** the simulator selects the member whose fields the matcher does not change equal the stored event's, and its decision matches the stored event

#### Scenario: Stored duplicate from before this change
- **WHEN** a raw row stored before this change held two members with one event ID and the pipeline kept the second
- **THEN** the simulator selects the second member, because its description equals the stored event's

#### Scenario: Unknown stored event
- **WHEN** no stored event has the given ID, `observed_at` and disposition
- **THEN** the simulation fails with `event_not_found` and returns no trace

#### Scenario: Raw row no longer retained
- **WHEN** the stored event's raw row has been removed by retention
- **THEN** the simulation fails with `raw_unavailable` and returns no trace

#### Scenario: Both or neither input given
- **WHEN** a request carries both a pasted event and a stored event key, or neither
- **THEN** the simulation fails with `invalid_input` and evaluates nothing

#### Scenario: Partial or orphaned key fields
- **WHEN** a request carries a pasted event with a `disposition` or one stored-key field, only one of the event ID and `observed_at`, or a `disposition` alone
- **THEN** the simulation fails with `invalid_input` naming the field, before any lookup

#### Scenario: Invalid pasted event
- **WHEN** the pasted JSON is not a valid canonical CloudEvent
- **THEN** the simulation fails with the event validation field path and error code and returns no trace

#### Scenario: Oversized pasted event
- **WHEN** the pasted JSON exceeds the event wire bound
- **THEN** the simulation fails with `too_large` on the field `eventJson` and returns no trace

#### Scenario: Invalid draft
- **WHEN** the draft matcher section uses an unknown field, an unsupported language or version, an unknown output or a reserved label write in new content
- **THEN** the simulation fails with the field errors that publication reports for new content, and returns no trace

#### Scenario: A draft equal to earlier content is still new
- **WHEN** a draft's matcher text equals an earlier stored snapshot's that writes `correlia.noise_class` with `set_label`
- **THEN** the simulation rejects the draft with the reserved-key field error, although a guarded publication of the same text succeeds as a restore

#### Scenario: No active matcher configuration
- **WHEN** no snapshot is active, or the active snapshot has no matcher section, and no draft is supplied
- **THEN** the result has an empty trace, states that no rules are active, returns the input event's kind, labels, effective label origins (a label with no recorded origin shows `source`), links and severity, and adds no routes

#### Scenario: Refused outside the local console policy
- **WHEN** the request passes the transport filter but does not satisfy the local rule the mapping preview uses: it comes to a worker process or in production mode
- **THEN** the simulation is refused with the console access error and evaluates nothing

#### Scenario: RS1 an unlisted Origin is refused before the local rule
- **WHEN** a simulation request from loopback in development carries an `Origin` that is not on the allowed list, and in separate runs a `Host` that is not local, comes to a worker, and comes in production mode
- **THEN** the first two are refused by the transport filter with an empty HTTP 403 and never reach the local rule, the last two get the console access error, and a test hook shows the simulator input was evaluated in none of them
