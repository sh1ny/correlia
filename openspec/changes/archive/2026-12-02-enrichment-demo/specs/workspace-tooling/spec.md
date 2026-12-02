# Enrichment demo

## ADDED Requirements

### Requirement: Simulated enrichment run

`mise run demo:enrichment` SHALL build the pinned demo tools and console, then use an isolated development server and JetStream to check simulated Alertmanager, Thanos Ruler, Icinga2 webhook and generic webhook input. It SHALL print one expected row per alert and compare deliveries without assuming order. `--check` SHALL run the same checks, including recoveries, without terminal input.

#### Scenario: Four webhook variants reach JetStream
- **WHEN** the demo sends firing and recovery observations through its four webhook variants
- **THEN** the delivered subjects and canonical fields match the expected rows, including source, kind, status, matcher changes and noise class where expected
- **AND** recoveries have the corresponding firing fingerprints and distinct observation IDs
- **AND** `--check` completes without Enter or Ctrl-C

#### Scenario: Delivered evidence differs
- **WHEN** a delivery is missing, unexpected, duplicated, invalid or differs from its expected row
- **THEN** the command reports the case and mismatch, stops its children, and exits non-zero without a pass result

### Requirement: Enrichment and simulator evidence

The demo SHALL verify enrichment from local matcher actions and a simulated instant query on the delivered events. It SHALL use the simulator CLI against a stored observation and compare the reported effects with expected results. A failed matcher patch SHALL be distinguishable from a failed ingest or delivery.

#### Scenario: Matcher and instant-query results agree with the demo table
- **WHEN** the demo submits a matching event and runs the simulator CLI on its stored key
- **THEN** the delivered event has the expected local enrichment and query result, and the CLI shows the expected rule outcomes, final labels and query action effect

#### Scenario: An instant query sends the wrong observation time
- **WHEN** a query returns the expected value and its request agrees with the delivered event's time, but both differ from the independently identified raw receipt
- **THEN** the demo reports the mismatched query request and does not pass

#### Scenario: A capture exceeds the canonical label bound
- **WHEN** a demo matcher rule extracts a capture longer than the canonical label value limit
- **THEN** the event still reaches JetStream with the expected rule failure, none of that rule's patch, and the other rule's expected changes
- **AND** the simulator CLI reports the same failed rule

#### Scenario: The simulator disagrees or fails
- **WHEN** the simulator CLI returns a non-zero exit, invalid trace, or an unexpected rule or action outcome
- **THEN** the demo reports the failed simulator case, stops its children, and exits non-zero without a pass result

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
- **THEN** new webhook work receives `503` for storage and `429` for the inbox, each with a positive `Retry-After`, and the protected status identifies the respective pressure
- **AND** after pressure clears, retrying the refused work succeeds and the accepted observations reach their expected destinations

#### Scenario: Replay is refused or does not match the listed failure
- **WHEN** the replay response refuses work, identifies a different occurrence, or the recovered event has the wrong pin or receipt
- **THEN** the demo reports the failed replay case and exits non-zero without reporting recovery

#### Scenario: Destination accepts before delivery recovery commits
- **WHEN** the replay destination responds with success but the relay has not committed delivery
- **THEN** the demo does not report recovery until the reservation is released and the scoped dead-letter listing is clear

### Requirement: Interactive console check

The demo SHALL print the console URL and a retained-message inspection command. It SHALL hold firing alerts until Enter, send the recoveries, and keep the console available until Ctrl-C. The runbook SHALL document both manual checks. In development only, `CORRELIA_DEMO_CONSOLE_DIR` SHALL select a console directory instead of the default bundle; the demo SHALL patch only its own copy.

#### Scenario: Firing rows clear without a reload
- **WHEN** the owner opens the printed console URL, verifies the expected firing rows and presses Enter in the demo
- **THEN** the owner confirms the expected firing rows disappear from the same console page without a reload
- **AND** the separate headless CI test does not substitute for either manual check

#### Scenario: Windows forwards the WSL demo through IPv6 loopback
- **WHEN** a Windows browser opens the demo console hosted in WSL and the WSL relay serves `localhost` through IPv6 loopback
- **THEN** the printed console URL and the API URL in the run-owned asset use `localhost` and the current web and API ports, respectively
- **AND** the app can load its snapshot and receive live updates after the recoveries on the same page
- **AND** the demo's own HTTP and RPC requests still verify the accepted socket for the exact run attempt

#### Scenario: A check-mode port is stolen
- **WHEN** a foreign listener claims an API port selected for `--check` before the child can bind it
- **THEN** the demo proceeds against the successful retry and verifies that the served `/assets/assets/config.json` points to that child's API, not the foreign listener
- **AND** a separate headless browser CI test proves that the actual built app calls the successful child's API; the demo command and `--check` do not require a browser
- **AND** readiness sends no HTTP bytes to the foreign listener, even if it can answer `/startupz`
- **AND** a retry on the same root starts only after the failed attempt has a clean stop receipt or separately verified bind-rollback proof

#### Scenario: Served asset does not identify the owned API
- **WHEN** the console serves a missing, invalid or mismatched configuration asset
- **THEN** the demo stops and exits non-zero without offering a console URL

#### Scenario: An interactive fixed port is occupied
- **WHEN** another process holds a fixed port required by the interactive demo
- **THEN** the demo reports the collision without retrying on a different port, leaves the foreign listener alone, and exits non-zero

#### Scenario: Serve a run-owned console in development only
- **WHEN** a server starts with `CORRELIA_DEMO_CONSOLE_DIR` set
- **THEN** development serves that directory and other run modes ignore it
- **AND** the demo leaves the checkout's bundle unchanged

### Requirement: Private demo Serverpod settings

Only the demo entry point SHALL select the run's private Serverpod configuration, working directory, passwords and embedded PostgreSQL. It SHALL use no outside runtime service. Ordinary startup SHALL use normal Serverpod settings. The runner SHALL verify the exact current Serverpod attempt accepted each socket before sending HTTP bytes for readiness, assets, fixtures or RPCs, including reconnections. A replacement listener may see TCP but SHALL NOT receive HTTP.

#### Scenario: Conflicting checkout settings
- **WHEN** the checkout's development YAML or environment configures a different database, Redis or passwords
- **THEN** the demo starts with its private settings and none of those inherited destinations receives a connection

#### Scenario: Foreign web listener before bind
- **WHEN** a process claims the selected web port before the demo child binds it
- **THEN** the demo sends no credentials or fixture bodies to the foreign listener

#### Scenario: Listener changes after the ownership check
- **WHEN** another process takes the port after the listener check and before a new or replacement HTTP connection, or offers a redirect
- **THEN** the demo sends it no HTTP bytes and rejects the unowned destination

### Requirement: Ordered JetStream inspection

`natsdev consume` SHALL read retained Correlia messages using an ordered JetStream consumer. It SHALL stop at the requested count or deadline. Without a count it SHALL read one retained snapshot of the stream generation that existed at invocation. An incomplete read in either mode SHALL fail rather than claim completion.

#### Scenario: Start consuming after publication
- **WHEN** an event is stored before `natsdev consume` starts and the requested count is available
- **THEN** the command prints each retained subject and event body in stream order up to the count and exits successfully

#### Scenario: Requested count is not available
- **WHEN** the deadline expires before the requested count arrives
- **THEN** the command reports the shortfall and exits non-zero

#### Scenario: Consume without a count
- **WHEN** the command starts without a count
- **THEN** it prints the messages retained at the start without waiting for later publication, and exits successfully

#### Scenario: The captured snapshot has earlier deletions
- **WHEN** earlier deletions left interior and tail gaps before the command captured the snapshot
- **THEN** the command prints all remaining messages in order and succeeds without waiting for a missing sequence

#### Scenario: A captured message is lost or later publication arrives
- **WHEN** the retained snapshot changes while the ordered consumer reads it
- **THEN** later publications do not replace missing snapshot messages
- **AND** a missing snapshot message causes a non-zero exit instead of partial success

#### Scenario: The captured stream is recreated
- **WHEN** a nonempty count-free read captures a stream and that stream is recreated under the same name before or during ordered consumption
- **THEN** the command exits non-zero without counting replacement rows, even if they have the same sequence numbers

#### Scenario: Retained snapshot is empty
- **WHEN** the command starts without a count on an empty stream
- **THEN** it prints no rows and succeeds without waiting for later publication

#### Scenario: Output blocks past the consume deadline
- **WHEN** a caller stops draining `natsdev consume` output before all requested rows are written, including when both output pipes are full
- **THEN** the command exits non-zero at the deadline rather than waiting indefinitely or reporting success

### Requirement: Private demo broker

Setup, inspection and publishing SHALL authenticate every connection to the private broker with only that run's TLS trust root. Unexpected broker exit SHALL fail the demo. Check mode SHALL report a pass only after the broker proves that it received the intentional stop request and stopped, its guard reaps it and its log drain, and remaining owned resources stop.

#### Scenario: A replacement broker uses the same port
- **WHEN** the private broker leaves and another broker accepts connections on that address without its TLS identity
- **THEN** guarded setup and inspection fail without writing its stream or printing its messages
- **AND** an output plugin reconnect cannot publish to that broker or acknowledge delivery through it
- **AND** the demo fails and stops its owned children instead of switching brokers

#### Scenario: An alternate broker endpoint is advertised
- **WHEN** a broker advertises an address other than the configured URL
- **THEN** private-trust setup, automated and printed inspection, and publishing never dial the alternate address, even on reconnect

#### Scenario: The broker exits at a phase boundary
- **WHEN** the broker exits while the demo waits for Enter or after its final check-mode verification but before the exact broker receives the intentional stop request, even if its exit notification is delayed
- **THEN** the demo reports a failure, exits non-zero and stops its owned children without starting recoveries or reporting a check-mode pass, respectively

#### Scenario: Parent death closes the broker lease
- **WHEN** the parent dies before the broker receives the intentional stop request
- **THEN** a later run can sweep after bare EOF produces clean shutdown and reap proof, but this proof alone cannot authorize a check-mode pass

#### Scenario: The broker receipt survives without its guard's proof
- **WHEN** a later sweep finds the broker's own stop receipt but cannot verify that the exact launch guard reaped the broker and every writer
- **THEN** the sweep keeps the run and reports the missing shutdown proof

### Requirement: Managed NATS stream setup

With `--exit-on-stdin-close`, `natsdev stream` SHALL cancel setup and close its connection when its stdin reaches EOF. Without the flag it SHALL keep its one-shot behavior regardless of stdin.

#### Scenario: One-shot stream setup without a parent pipe
- **WHEN** a caller runs `natsdev stream` without the flag and with stdin closed
- **THEN** it creates the stream and exits successfully

#### Scenario: Parent closes stdin during stream setup
- **WHEN** the managed invocation receives stdin EOF before setup completes
- **THEN** it stops waiting, closes its connection and exits without reporting successful setup

#### Scenario: Managed setup completes with parent alive
- **WHEN** stream setup finishes with the parent pipe still open
- **THEN** the command reports the created stream and exits successfully

### Requirement: Demo run ownership and shutdown

Each demo SHALL own its folder, PostgreSQL and JetStream. The child launcher SHALL hold the shared run lock during folder checks and across child `exec`. Cleanup SHALL require the exclusive lock, verified identities and proof all children and PostgreSQL stopped. The lock persists.

Final bind rollback proof SHALL match the run and data directory identities, token and exact server, and prove every writer stopped. A candidate SHALL NOT allow retry, reuse or deletion.

#### Scenario: Completed run releases its resources
- **WHEN** a fresh `--check` run succeeds
- **THEN** its processes and listeners exit, its private run folder is removed, and its lock file remains
- **AND** each ready server's verified clean receipt acknowledges the intentional stop command over that attempt's stdin lease

#### Scenario: An unexpected clean server exit precedes the final stop
- **WHEN** the current server exits cleanly after verification but before receiving the intentional stop command, even if its exit notification is delayed
- **THEN** check mode fails without printing a pass, and cleanup can still sweep the proved stopped run

#### Scenario: Foreground Ctrl-C while starting or ready
- **WHEN** the terminal sends a foreground-group interrupt during startup or while the demo is ready
- **THEN** the demo stops starting work, shuts down only its owned children, waits for them and its embedded database to exit, and releases its run state

#### Scenario: An in-flight startup fails after cancellation
- **WHEN** a cancelled server attempt finishes its startup step with an error and exits nonzero after orderly shutdown
- **THEN** the demo reports the startup failure and exits nonzero rather than treating it as a normal stop

#### Scenario: Demo parent is killed
- **WHEN** the demo parent is killed while its server and JetStream are running
- **THEN** its children exit on stdin EOF without another run signalling them
- **AND** a later demo safely reclaims the stale folder without interrupting an active run or a foreign listener

#### Scenario: Demo parent dies during a build or one-shot command
- **WHEN** the demo parent dies while a build or CLI helper is running
- **THEN** the launcher stops and reaps only its own commands and descendants
- **AND** a later sweep preserves the run if any started writer's stop remains unproven

#### Scenario: A descendant exits before escalation
- **WHEN** an owned helper descendant exits between discovery and escalation
- **THEN** the guard reaps its own child without risking a signal to a reused process ID
- **AND** the demo keeps the run if it cannot prove the writer stopped

#### Scenario: Sweeping races with a live postmaster or delayed child
- **WHEN** a sweep sees a live postmaster after the run lock is released, or an earlier launch reaches the lock after its folder was swept
- **THEN** the sweep preserves the live cluster and the delayed launch refuses to enter the removed or retired folder

#### Scenario: Launch started without shutdown proof
- **WHEN** a started server is killed before PostgreSQL publishes its PID, or exits without a clean shutdown receipt or verified bind rollback
- **THEN** cleanup preserves and reports the run and refuses to reuse its cluster

#### Scenario: Pre-ready bind rollback permits retry
- **WHEN** pinned Serverpod rethrows only the cached bind error for the selected port and the run verifies the attempt, writers, and witnessed postmaster and socket have stopped
- **THEN** check mode records final rollback proof before starting any replacement in that root
- **AND** the foreign listener receives no HTTP bytes

#### Scenario: A bind rollback cannot be proved
- **WHEN** a pre-ready bind failure has another error, incomplete observation, stale proof, an unwitnessed, reused or still-live database process, missing or remaining socket evidence, or an extra writer; the parent dies after the candidate; or the failure occurs after readiness
- **THEN** the demo keeps the root, never starts a replacement there, and reports the failure
- **AND** a later sweep preserves a root with only a candidate, even if its processes have since stopped

#### Scenario: An adopted writer is reaped after the failed server
- **WHEN** the guard adopts and reaps a descendant that outlives the exact pre-ready failed server
- **THEN** that reap does not make the bind rollback eligible for retry, reuse or sweeping

#### Scenario: Run path or lock is substituted
- **WHEN** the run folder, lock file or database directory no longer matches the checked identity during cleanup
- **THEN** cleanup leaves unverified data untouched and reports the unsafe path

#### Scenario: Sweep is interrupted after retirement
- **WHEN** a sweep is interrupted after retirement or during recursive removal
- **THEN** the folder still counts toward the retained limit
- **AND** a later sweep resumes only if the held lock and remaining folder identities match the recorded proof

### Requirement: Bounded demo resource use

The demo SHALL admit at most two active runs and retain at most eight run folders per checkout. It SHALL bound private JetStream storage and diagnostics, and SHALL report exhausted capacity without reclaiming an active or unproven run.

#### Scenario: A second check runs independently
- **WHEN** there is capacity and two `--check` runs overlap
- **THEN** each uses its own cluster, listeners, bundle and JetStream and neither stops or changes the other

#### Scenario: The active or retained limit is reached
- **WHEN** another invocation cannot free capacity without reclaiming an active or unproven run
- **THEN** it refuses before creating another run folder or starting a server and reports the exhausted limit

#### Scenario: An active lock entry is replaced
- **WHEN** a run's lock or writer state cannot be proved
- **THEN** the demo keeps the folder and counts it toward the active limit
- **AND** a verified retired folder awaiting deletion counts only toward the retained limit
