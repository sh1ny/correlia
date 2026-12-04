## MODIFIED Requirements

### Requirement: Sync rows that changed nothing are removed

A sync row whose items stored no event SHALL be deleted in the transaction that processes it, after its counts are added to its sync. Stream rows, sync rows that stored an event and failed rows SHALL follow the same shared storage and retention rules as webhook rows. The stream documentation SHALL distinguish the pending-and-failed row cap from the shared storage envelope.

#### Scenario: Steady installation
- **WHEN** a sync of 10,000 objects that only confirm or tombstone is processed
- **THEN** none of its raw rows remain, and its counts are on the sync

#### Scenario: Kept rows follow stored events
- **WHEN** a sync of 10,000 objects whose 3 repairs fall in 3 different rows is processed, and 50 stream rows are processed
- **THEN** exactly those 3 sync rows and the 50 stream rows remain before their retention windows expire

#### Scenario: Draining stream spans two retention windows
- **GIVEN** an enabled Icinga 2 stream routed to an output, finite storage and retention limits, and prompt processing and delivery that keep pending work below its per-source cap
- **WHEN** the source sends distinct valid observations through two successive retention boundaries, with a burst that would exceed the available storage envelope before retention runs
- **THEN** the committed raw bodies, canonical events, output copies and outstanding reservations stay within the configured envelope, admission visibly pauses before committing the over-budget batch, and reclamation lets it resume
- **AND** every accepted observation reaches the configured output once in the failure-free run, delivered copies count until removed, and maintenance does not reclaim protected pending or failed work early

### Requirement: Sustained read lag closes the connection

The consumer SHALL measure each event's lag as its receipt time minus its Icinga `timestamp`, relative to the smallest lag seen on the connection. Excess lag above 60 seconds for 120 seconds SHALL close the connection with `lag`, record a gap and reconnect, even if no single pause reached 30 seconds. Below that excess, a consumer MAY stay behind while input matches drain; the documentation SHALL state it.

#### Scenario: Repeated short pauses
- **WHEN** Icinga 2 produces events faster than flushes drain them, so the consumer pauses many times for under 30 seconds each and the excess lag grows past 60 seconds and stays there for 120 seconds
- **THEN** the connection is closed with `lag` and one gap is recorded

#### Scenario: Initial backlog with constant excess lag
- **WHEN** Icinga 2 holds 100,000 queued events when a subscription starts, and new events then arrive as fast as the consumer drains, so the excess lag over the connection's smallest lag stays below 60 seconds
- **THEN** no lag disconnect happens, admission can pause at the retained-work cap, under shared capacity pressure, for an insert or for the in-flight slot, and it closes with `backpressure` only if the reader is blocked for 30 seconds

#### Scenario: Initial backlog with growing excess lag
- **WHEN** Icinga 2 holds 100,000 queued events when a subscription starts, and new events then arrive faster than the consumer drains, so the excess lag grows past 60 seconds and stays there for 120 seconds
- **THEN** the connection is closed with `lag` and one gap is recorded

#### Scenario: Constant clock offset
- **WHEN** Icinga 2's clock is 10 minutes behind Correlia's and the consumer keeps up
- **THEN** no lag disconnect happens
