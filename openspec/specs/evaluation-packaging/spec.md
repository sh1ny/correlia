# evaluation-packaging Specification

## Purpose

Run a local Correlia evaluation with durable storage and a real Alertmanager sender, without a development checkout. The console needs sign-in and stays unreachable from other machines.

## Requirements

### Requirement: Standalone evaluation bundle

One slim Linux OCI image SHALL include the `all` server, built Flutter console, `output-nats`, dependencies and migrations. Compose SHALL run it with PostgreSQL 16 and NATS JetStream without a checkout, build tools or a Correlia registry. The image SHALL NOT be published. Supported pairs on Linux x86-64 are rootful Engine 29.6.0 with Compose 5.1.4 and Engine 29.10.2 with Compose 5.8.1.

#### Scenario: PK1 Start the shipped bundle in an empty folder
- **WHEN** an operator loads the image and starts the shipped Compose bundle from a clean folder on a supported Docker version pair
- **THEN** the server, PostgreSQL 16 and NATS JetStream run without a source checkout, a Correlia registry or a build tool, and the web server serves the built console at `/incidents`

#### Scenario: PK2 Start without loading the local image
- **WHEN** the expected Correlia image has not been loaded
- **THEN** startup fails and names the missing image without pulling a Correlia image or falling back to a build

### Requirement: Keep network access local

The setup SHALL serve API at `http://127.0.0.1:18080` and web at `http://127.0.0.1:18082` from successful startup until shutdown, with the local restrictions and sign-in requirements intact. No separate network peer SHALL reach a Correlia listener via any host or container address. Insights SHALL NOT start. PostgreSQL and NATS SHALL NOT have host listeners. Correlia SHALL NOT have a network path to external sources, enrichment services or brokers.

#### Scenario: PK3 Console reads and streams work from the host
- **WHEN** a browser on the Docker host opens the local evaluation URL
- **THEN** it loads `http://127.0.0.1:18082/incidents`, and shows sign-in, then completes a snapshot and opens the wake-up stream only after confirming a signed-in person, without a console access exception

#### Scenario: PK4 A separate peer cannot dial the stack
- **WHEN** a separate network peer can reach a control listener on the Docker host and tries the host's non-loopback addresses and all assigned Correlia container addresses
- **THEN** it cannot complete a TCP connection to API, web, Insights, PostgreSQL or NATS on the relevant ports; an HTTP error after connect is a failure of isolation
- **AND** if Correlia has no non-loopback address, the check proves that no such address, network attachment or Docker port publication exists instead of silently omitting the direct-address case

#### Scenario: PK5 Native and container console policy stays strict
- **WHEN** a read or a stream has a refused Host or Origin, or a native run receives a non-loopback peer
- **THEN** the console refuses access and returns no alert or incident data; a forwarded loopback address does not change the result

#### Scenario: PK18 Internal output works without an outbound path
- **WHEN** the stack is running and a reachable control service outside its private network is available by IP and by DNS
- **THEN** Correlia can reach the bundled PostgreSQL and NATS over its private loopback, but cannot resolve or dial the external service, and an external pull, enrichment query or NATS destination cannot contact its server

#### Scenario: PK20 An occupied port prevents the local relay from starting
- **WHEN** a different local process holds either of the two loopback ports before startup
- **THEN** startup identifies that port, does not move to a new address or port, and neither Correlia host listener remains open
- **AND** the process that owns the occupied port is left alone

### Requirement: Receive and process same-host alerts

A same-host Alertmanager sender or replay process SHALL be able to submit an authenticated webhook without opening a remote listener. A matching alert SHALL cross the configured incident threshold and appear in the console. With the evaluation output configured, the shipped plugin SHALL deliver the configured output to JetStream without changing stream ownership.

#### Scenario: PK6 A real Alertmanager alert reaches the console and JetStream
- **WHEN** a real Alertmanager container on the Docker host sends an alert that matches the evaluation source and rule
- **THEN** the console shows the matching crossed incident and member, and the configured JetStream stream retains the subscribed Correlia output with the matching alert or incident identity

#### Scenario: PK7 Unauthenticated input does not create an incident
- **WHEN** a local sender omits the source credential or sends a wrong one
- **THEN** ingress refuses the request before admission and creates no incident or JetStream record for that delivery

### Requirement: Accept only private runtime credentials

One setup command SHALL create private passwords, a webhook credential and a storage key, and supply an editable sample source and rule. It SHALL print `http://127.0.0.1:18082` but no secret. No generated value SHALL reach the build context, image, history, Compose arguments or logs. Startup SHALL refuse missing, invalid or sample credentials before initializing PostgreSQL. Restart SHALL preserve the files and key.

#### Scenario: PK8 First use and restart keep private credentials
- **WHEN** a fresh install prepares its runtime files and then stops and starts again with its data
- **THEN** the setup command reports the IPv4 console URL, creates private non-sample values without printing them, and a repeated setup or restart leaves the files unchanged and can still authenticate as the configured source and open the same stored secrets

#### Scenario: PK9 Missing or invalid credentials fail closed
- **WHEN** the passwords file or required secret is missing, malformed, still contains a sample value or disagrees with the corresponding database password file
- **THEN** startup fails with a remedy that identifies the file or field, reveals no value, does not bring up Correlia and does not initialize PostgreSQL with the rejected credential

#### Scenario: PK10 Known runtime values do not leave private files
- **WHEN** the test supplies unique credential values, builds and saves the image, and exercises successful and failed starts
- **THEN** the values are absent from the transferred build context, image config and layer bytes, image build history, container arguments and the resulting logs

#### Scenario: PK21 Interrupted setup leaves no usable partial credentials
- **WHEN** setup is interrupted before it installs the complete private file set
- **THEN** startup does not accept a partial set, and rerunning setup either completes a fresh install or diagnoses the files the operator must restore without overwriting existing credentials

### Requirement: Publish edits to the evaluation configuration
The operator SHALL be able to read the active revision and snapshot ID locally without opening PostgreSQL to the host. A restart SHALL use the normal guarded publication rules when the operator replaces the sample configuration with a higher revision.

#### Scenario: PK22 Edit the sample rule and add a sender
- **WHEN** the operator reads the active revision and snapshot ID, then adds a source credential, publishes an edited rule with the next revision and matching guard, and restarts the stack
- **THEN** the new source can send an authenticated alert, and the console shows the incident under the edited rule

#### Scenario: PK23 A stale config edit is refused
- **WHEN** a restart has a new config revision but its snapshot guard is stale
- **THEN** startup reports a snapshot mismatch and leaves the active configuration and credentials unchanged

### Requirement: Start, stop and retain state in dependency order

Correlia SHALL wait for the intended database and JetStream setup and apply pending migrations before serving incident reads or accepting webhooks. An orderly stop SHALL exit cleanly before its dependencies stop. A failed startup SHALL be visible without discarding data. The stack SHALL preserve PostgreSQL and JetStream data across stops and require a manual start after a crash or daemon restart.

#### Scenario: PK11 First start waits for dependencies and schema
- **WHEN** the database is paused in startup or creation of the JetStream stream is held, and the stack is then allowed to continue
- **THEN** Correlia does not report ready before both dependencies are ready, and its first successful webhook and console read use the initialized schema

#### Scenario: PK12 A bad startup does not become ready
- **WHEN** database authentication, migration or JetStream setup fails
- **THEN** the start does not report ready, the failing stage is identified without secrets, and the stack does not erase any data or start against another service

#### Scenario: PK13 Clean stop and restart preserve data
- **WHEN** the operator stops the evaluation stack after an incident and an output have committed, then starts it again with the same project and volumes
- **THEN** Correlia exits cleanly before its dependencies stop, and the same incident and retained output are readable after restart without resubmitting the alert

#### Scenario: PK19 A crash or daemon restart requires manual startup
- **WHEN** the Correlia process fails or the Docker daemon is stopped and started
- **THEN** Docker does not run a replacement Correlia process or make the stack ready; the operator can see the stopped or failed service and start the same installation again

#### Scenario: PK24 A restart under storage pressure leaves the console readable
- **WHEN** the stack restarts with a functioning database whose storage is at its watermark
- **THEN** the console can read stored incidents, `/readyz` reports pressure, and a new authenticated webhook gets `503` with `Retry-After`

#### Scenario: PK25 A stop completes with a delivery in flight
- **WHEN** Docker stops the stack while a NATS delivery is held in flight and then allowed to finish or defer via the existing shutdown path
- **THEN** Correlia exits cleanly before PostgreSQL or NATS stops, and the delivery is either acknowledged in JetStream or stays queued for restart

### Requirement: Upgrade with all old processes stopped

An evaluation upgrade SHALL reuse preserved data, require a backup and a stop of all old Correlia processes before step 0026, and apply pending migrations before admitting work. A different plugin binary SHALL NOT start while queued or replayable work needs the old executable. An upgraded database SHALL reject the old pipeline and operator writer markers. Downgrade in place SHALL NOT be supported.

#### Scenario: PK14 Offline upgrade retains pre-0026 incidents
- **WHEN** the old Correlia processes are gone and the new image starts against a backed-up database with committed pre-0026 incident state
- **THEN** startup applies step 0026 once, the new console reads the same incident and member without inventing missing history, and a later start does not reapply the step

#### Scenario: PK15 Old writers cannot mutate upgraded state
- **WHEN** processing or an operator write uses its pre-0026 marker after the upgrade
- **THEN** PostgreSQL rejects the write and retains the incident and queue state; recovery uses the upgraded image or restores the pre-upgrade backup before running an old image

#### Scenario: PK26 Both plugin versions deliver their work across an upgrade
- **WHEN** the installed and candidate bundles contain different NATS executables, the operator delivers the old bundle's queued and replayed work, stops all writers and stages the candidate checksum and next guarded revision
- **THEN** the new bundle starts on the same volumes, and JetStream retains the acknowledged old delivery and receives a new delivery from the new executable
- **AND** stopping and starting the upgraded bundle again with the unchanged configuration succeeds

#### Scenario: PK27 Old plugin work or a mismatched pin blocks replacement
- **WHEN** a candidate has a different plugin binary and pending input, queued or delivering output, or a retained dead delivery still needs the old binary, including work enqueued just before the old process stopped
- **THEN** the candidate fails before applying migrations and names the blocker category without payloads, and the previous bundle can still finish the work
- **AND** if the staged checksum does not match the candidate executable, startup refuses the bundle without changing the active configuration or queue

#### Scenario: PK30 Normal dead-letter expiry can clear a blocked upgrade
- **WHEN** a failed NATS delivery cannot be repaired and the old installation processes normal expiry for it
- **THEN** the expiry records an undelivered discard without removing the incident, and with no other pinned work the drain check allows replacement
- **AND** the bundle does not provide an abandon action, shorten retention or report an acknowledgement for the expired delivery

#### Scenario: PK31 Restore the pre-upgrade backup
- **WHEN** an operator follows the restore instructions after an upgrade, using the matching old bundle, configuration, key, database volume archive and JetStream copy
- **THEN** the old bundle starts under the same project name, and the pre-upgrade incident and retained output are readable
- **AND** restored pending input can finish, retention can delete an expired restored row, and the console feed does not report restored activity as held back
- **AND** if the database archive or JetStream copy is missing or unreadable, the procedure stops before removing either current volume

### Requirement: Keep the install identity stable

The provided Compose project SHALL have a fixed name and reuse its volumes across bundle upgrades in the same folder. Setup SHALL NOT create new credentials if either data volume already exists and the original files are missing. It SHALL identify the missing inputs without altering the volumes.

#### Scenario: PK28 Replacing bundle artifacts preserves an existing installation
- **WHEN** an operator replaces only the bundle's shipped files in its existing folder
- **THEN** Compose uses the same project identity, PostgreSQL and NATS volumes, ingest config and private files

#### Scenario: PK29 Existing data cannot silently acquire new credentials
- **WHEN** the fixed project already has a PostgreSQL or JetStream data volume and setup is run without its matching private files
- **THEN** setup fails, leaves both volumes and files unchanged, and directs the operator to recover the existing configuration and key

### Requirement: Prepare sign-in without opening the installation
Setup SHALL provide separate private values for email and session hashing. They SHALL survive restart and repeated setup without disclosure. An upgrade from a complete pre-auth install SHALL add only the missing pair and preserve intake credentials, storage keys and data. A local SMTP receiver SHALL be usable without external network access or a new published port.

#### Scenario: B1 Fresh setup
- **WHEN** an installer runs setup, starts the image with a local mail receiver, stops it and repeats setup and startup
- **THEN** two distinct private values survive unchanged, a real code arrives and signs the installer in, and neither value appears in the image, command arguments, output or logs
- **AND** the console still opens at `http://127.0.0.1:18082` and no external network path opens

#### Scenario: B2 Existing installation
- **WHEN** the stopped previous installation contains an incident, member, retained output and its original credentials and the installer prepares and starts the new bundle twice
- **THEN** sign-in succeeds, the migration runs once, and the original intake credentials, storage keys, incident, member and output remain usable

#### Scenario: B3 Incomplete inputs
- **WHEN** only one new value is present, one is malformed, or the previous private files are missing with existing data
- **THEN** setup refuses to replace credentials and startup fails before database initialization with the field or file named but no secret value

### Requirement: Maintain queues as a signed-in person

The bundle SHALL support listing and replaying dead deliveries locally with a current operator or admin session obtained by email code. It SHALL NOT create, stage or use an operator credential pair. Upgrading SHALL preserve source access, sign-in inputs and data without granting any rights through retired files. The stack that owns unfinished work SHALL finish it before replacement.

#### Scenario: PK32 Maintenance with a code
- **WHEN** an invited operator obtains a code through the private mailbox, lists dead deliveries with the shipped recipe and replays one eligible occurrence after repairing its destination
- **THEN** the original delivery reaches the destination, the replay names that person and no session or code appears in command arguments, output or logs of the recipe
- **AND** a refused code or a viewer session yields no queue data and replays nothing

#### Scenario: PK33 Retired secrets have no effect
- **WHEN** a stopped installation with the old queue files upgrades, runs setup and starts with its existing private files and volumes
- **THEN** old tokens cannot read or replay anything, current operator access works, source authentication and stored data survive and no retired file is regenerated, copied into runtime inputs or needed for a restart
- **AND** a fresh setup creates no queue secrets and rejects the former queue setup command

#### Scenario: PK34 Finish with the matching release
- **WHEN** an earlier bundle still needs its own plugin to replay an output and the candidate refuses to start before migration
- **THEN** the earlier bundle can finish with its matching configuration and private files using its own access rules, and the replacement accepts only signed-in operators or admins for queue work

### Requirement: Say how a maintenance run ended

When the maintenance recipe cannot confirm that it signed out, it SHALL warn that the session stays valid until it expires and exit with 1, except that an earlier interruption of the listing or replay SHALL retain exit code 130. It SHALL still print the result it received and any earlier error, and SHALL NOT suggest that a completed replay is in doubt. Without a six-digit code it SHALL say that nothing was listed or replayed and exit with 1.

#### Scenario: PK35 The connection drops during sign-out
- **WHEN** a signed-in run was refused, replayed nothing or completed its replay, and the connection drops before the sign-out is answered
- **THEN** the run prints the warning, then the earlier error if there was one, and exits with 1
- **AND** it does not print that Correlia did not answer

#### Scenario: PK36 The server does not accept the sign-out
- **WHEN** a replay completed and the sign-out is answered with a status other than 200
- **THEN** the run prints the result and the warning, and exits with 1

#### Scenario: PK37 No code at the prompt
- **WHEN** the operator presses Ctrl-D at the empty code prompt in a terminal
- **THEN** the run prints "That is not a six-digit code. Nothing was listed or replayed.", exits with 1 and sends no sign-in

### Requirement: End an interrupted maintenance run

An operator's interrupt during the sign-out SHALL count as a sign-out that is not confirmed, with the same warning and exit code 1. After an interrupt of the listing or the replay, the maintenance recipe SHALL still ask for the sign-out, SHALL warn if it is not confirmed, and SHALL exit with 130 in either case.

#### Scenario: PK38 The operator interrupts the sign-out
- **WHEN** a signed-in run was refused or completed its replay, and the operator presses Ctrl-C while the sign-out is unanswered
- **THEN** the run prints the warning, then the earlier error if there was one, and exits with 1

#### Scenario: PK39 The operator interrupts the replay
- **WHEN** the operator presses Ctrl-C while the replay is unanswered
- **THEN** the run requests sign-out and exits with 130 whether or not sign-out is confirmed
- **AND** it prints the warning only if the sign-out is not confirmed
