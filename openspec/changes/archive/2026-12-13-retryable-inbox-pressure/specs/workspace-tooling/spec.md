## MODIFIED Requirements

### Requirement: Queue recovery evidence

The demo SHALL use protected queue RPCs to list and replay a real raw failure and a real delivery dead letter. It SHALL demonstrate and report inbox and storage backpressure and recovery without editing queue state. Retention expiry, partition cutover and Icinga2 Event Streams are not simulated by the command.

#### Scenario: Replays reach their intended destinations
- **WHEN** the demo replays a listed raw failure after a configuration correction and replays a listed delivery after its destination recovers
- **THEN** JetStream receives the corrected event from the original raw input
- **AND** the destination receives the replayed delivery with the original identity and exact payload bytes
- **AND** the demo reports both dead letters and replay outcomes without printing credentials or raw bodies
- **AND** the delivery lane has released its reservation and has no dead letter for the recovered delivery

#### Scenario: New work meets queue pressure
- **WHEN** the demo exceeds its private database's storage budget and then, in a separate phase, fills its inbox
- **THEN** new webhook work receives `503` with a positive `Retry-After` in both phases, and the protected status identifies `storage` and `inbox` pressure respectively
- **AND** after pressure clears, retrying the refused work succeeds and the accepted observations reach their expected destinations

#### Scenario: Replay is refused or does not match the listed failure
- **WHEN** the replay response refuses work, identifies a different occurrence, or the recovered event has the wrong pin or receipt
- **THEN** the demo reports the failed replay case and exits non-zero without reporting recovery

#### Scenario: Destination accepts before delivery recovery commits
- **WHEN** the replay destination responds with success but the relay has not committed delivery
- **THEN** the demo does not report recovery until the reservation is released and the scoped dead-letter listing is clear
