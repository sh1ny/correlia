# Spec Delta

## MODIFIED Requirements

### Requirement: Wake-up stream liveness

The api role SHALL offer a viewer stream that carries only wake-ups, never entries. Each api instance SHALL check the watermark at least every 500 ms. It SHALL push a wake-up to its authorized connected streams when the watermark passes entries the stream's clients may not have read. This includes a watermark released by a transaction that wrote no activity. A client SHALL be able to reconnect and resume from its cursor.

#### Scenario: UI-3b blocker without activity
- **WHEN** a transaction that writes no activity holds the watermark while transaction B commits an activity entry, and the blocker then ends
- **THEN** a connected client receives a wake-up within one watermark poll after the blocker ends, and its next feed read returns B's entry, without any further activity write

#### Scenario: Stream dropped and resumed
- **WHEN** a client's stream disconnects, two changes commit, and the client reconnects and pulls from its last cursor
- **THEN** it receives both changes exactly once from the feed

#### Scenario: AC7 A quiet stream loses authority
- **WHEN** an open subscription loses authority while the watermark is unchanged or a read is stalled
- **THEN** the server ends that subscription within the call-access deadline and no subsequent advance reaches it

### Requirement: Read incidents through the local console boundary

Incident console reads SHALL use the existing development and test console access policy and require a current viewer before validating incident inputs or reading data. Replies SHALL contain only console display fields and the metadata needed to page and follow changes. They SHALL NOT contain note text, raw or canonical payloads, rule bodies, fingerprints, credentials, or database diagnostics.

#### Scenario: CF1 local reads are separate from operator access
- **WHEN** a loopback client with an allowed Host and Origin uses an API or all process in development or test as a signed-in viewer
- **THEN** it can read the incident console and cannot use that read access for an operator mutation or a private note read

#### Scenario: CF2 denied requests do not inspect incidents
- **WHEN** a request has a non-loopback peer, a refused Host or Origin, an absent request context, a disallowed run mode the worker role or no current viewer
- **THEN** each new read refuses access before inspecting identifiers or reading incident data, and returns no incident data; a forwarded address does not change the result

#### Scenario: CF3 sensitive fields stay inside their boundaries
- **WHEN** an incident has shared values, an operator note, associated raw and canonical events, and output subscribers
- **THEN** the authorized console receives the approved display values but no private or raw content, the values and notes do not appear in transport output, logs or errors, and the change does not add or modify any delivery intent

### Requirement: Bound incident read work without blocking correlation

Incident reads SHALL use short read-only database transactions and SHALL NOT acquire incident writer locks. When concurrent read capacity is full, the server SHALL return a retryable busy result without starting another incident read. A read that exceeds its request budget SHALL stop issuing database work and return a sanitized error without a partial result.

#### Scenario: CF25 competing reads get a bounded busy result
- **WHEN** both incident reader slots are occupied and another authorized read arrives
- **THEN** it receives a typed busy result before incident database admission, after checking access, neither existing read is cancelled, and a fresh request can succeed after a slot becomes available

#### Scenario: CF26 the read deadline closes its transaction
- **WHEN** one incident read exhausts its shared deadline at pool admission or between database steps, with another writer able to commit independently
- **THEN** it returns no partial page, releases any read transaction and slot, and a later read can see the independent writer's commit without changing that writer's outcome
