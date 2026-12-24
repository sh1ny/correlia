## MODIFIED Requirements

### Requirement: Standalone evaluation bundle

The bundle SHALL run the locally loaded Linux production image with its compiled `all` server, console, installed `output-nats`, runtime dependencies and migrations, a dedicated PostgreSQL 16 server and NATS JetStream. It SHALL NOT publish the image. Require rootful Linux Docker Engine 28.3.3 or later. The supported x86-64 Engine/Compose pairs are 29.6.0/5.1.4 and 29.10.2/5.8.1. Both x86-64 and arm64 SHALL run natively.

#### Scenario: PK1 Start the shipped bundle in an empty folder
- **WHEN** an operator loads the image for the host CPU and starts the shipped Compose bundle from a clean folder on a supported Docker version pair
- **THEN** the server, PostgreSQL 16 and NATS JetStream run without a source checkout, a Correlia registry or a build tool, and the web server serves the built console at `/incidents`
- **AND** the console's packaged `assets/assets/config.json` contains `{"apiUrl":"http://127.0.0.1:18080/"}` and the browser uses that API

#### Scenario: PK2 Start without loading the local image
- **WHEN** the expected Correlia image has not been loaded
- **THEN** startup fails and names the missing image without pulling a Correlia image or falling back to a build

#### Scenario: PC1 Old Docker daemon
- **WHEN** setup finds a server version below 28.3.3 or cannot establish that the minimum is met
- **THEN** it stops before starting services, names the Engine requirement and publishes no port

### Requirement: Receive and process same-host alerts

A same-host Alertmanager sender or replay process SHALL be able to submit an authenticated webhook without opening a remote listener. A matching alert SHALL cross the configured incident threshold and appear in the signed-in console. The installed plugin SHALL deliver configured output to JetStream without changing stream ownership. The bundled `CORRELIA_EVENTS` stream SHALL keep the newest 900 MiB by discarding the oldest messages first. Stream eviction SHALL NOT remove PostgreSQL incidents.

#### Scenario: PK6 A real Alertmanager alert reaches the console and JetStream
- **WHEN** the operator starts the optional demo and sends the example through the real Alertmanager on the project bridge
- **THEN** the signed-in console shows the matching crossed incident and member, and the configured JetStream stream retains the matching event and incident output
- **AND** no demo port is published and another bridge service cannot open the demo inbox

#### Scenario: PK7 Unauthenticated input does not create an incident
- **WHEN** a local sender omits the source credential or sends a wrong one
- **THEN** ingress refuses the request before admission and creates no incident or JetStream record for that delivery

#### Scenario: PC9 The bundled stream has a fixed retention policy
- **WHEN** the stack initializes a missing `CORRELIA_EVENTS` stream
- **THEN** JetStream reports `max_bytes` of 943718400 and `discard` of `old`
- **AND** if an existing stream differs in either setting, stream setup refuses it without changing its configuration or records and the app does not start

### Requirement: Accept only private runtime credentials

One setup command SHALL generate private passwords, a source bearer and a storage key and install an editable sample source and rule. It SHALL print `http://127.0.0.1:18082` but no secret. No generated value SHALL reach the build context, image, history, Compose arguments or logs. Setup SHALL NOT overwrite existing credentials. Only the server user SHALL own its private directory and files. The app SHALL mount them read-only.

#### Scenario: PK8 First use and restart keep private credentials
- **WHEN** a fresh install prepares its files, repeats setup and restarts with its data
- **THEN** setup reports the console URL, creates private nonsample values without printing them and leaves them unchanged on repeat, and the original source credential and stored secrets still work

#### Scenario: PK9 Missing or invalid credentials fail closed
- **WHEN** the server's database password fails authentication or its storage key has the wrong owner
- **THEN** the stack cannot become ready and identifies the failing stage without disclosing credentials, even if PostgreSQL has initialized

#### Scenario: PK10 Known runtime values do not leave private files
- **WHEN** the test supplies unique credential values, builds and saves the image, and exercises successful and failed starts
- **THEN** the values are absent from the transferred build context, image config and layer bytes, image build history, container arguments and the resulting logs

#### Scenario: PK21 Interrupted setup leaves no usable partial credentials
- **WHEN** first setup stops after creating private inputs but before installing the public configuration
- **THEN** a repeat refuses to overwrite those inputs and the incomplete installation cannot serve requests

### Requirement: Start, stop and retain state in dependency order

Correlia SHALL wait for the intended database and JetStream setup and apply pending migrations before serving incident reads or accepting webhooks. An orderly stop SHALL exit cleanly before its dependencies stop. A failed startup SHALL be visible without discarding data. The stack SHALL preserve PostgreSQL and JetStream data across stops and require a manual start after a crash or daemon restart. Every service SHALL use `restart: 'no'`.

#### Scenario: PK11 First start waits for dependencies and schema
- **WHEN** the database is paused in startup or creation of the JetStream stream is held, and the stack is then allowed to continue
- **THEN** Correlia does not report ready before both dependencies are ready, and its first successful webhook and signed-in console read use the initialized schema

#### Scenario: PK12 A bad startup does not become ready
- **WHEN** database authentication, migration or JetStream setup fails
- **THEN** the start does not report ready, the failing stage is identified without secrets, and the stack does not erase any data or start against another service

#### Scenario: PK13 Clean stop and restart preserve data
- **WHEN** the operator stops the stack after an incident and an output have committed, then starts it again with the same project and volumes
- **THEN** Correlia exits cleanly before its dependencies stop, and the signed-in person can read the same incident and the broker retains the same output without resubmitting the alert

#### Scenario: PK19 A crash or daemon restart requires manual startup
- **WHEN** the Correlia process fails or the Docker daemon is stopped and started
- **THEN** Docker does not run a replacement Correlia process or make the stack ready; the operator can see the stopped or failed service and start the same installation again

#### Scenario: PK24 A restart under storage pressure leaves the console readable
- **WHEN** the stack restarts with a functioning database whose storage is at its watermark
- **THEN** the signed-in console can read stored incidents, `/readyz` reports pressure, and a new authenticated webhook gets `503` with `Retry-After`

#### Scenario: PK25 A stop completes with a delivery in flight
- **WHEN** Docker stops the stack while a NATS delivery is held in flight and then allowed to finish or defer via the existing shutdown path
- **THEN** Correlia exits cleanly before PostgreSQL or NATS stops, and the delivery is either acknowledged in JetStream or stays queued for restart

### Requirement: Keep the install identity stable

Production SHALL start empty in a separate folder with project `correlia-production` and its own named volumes. It SHALL NOT adopt or change an evaluation installation. From 0.1.0 onward production upgrades SHALL reuse the same production project, credentials and both data volumes. Setup SHALL NOT generate replacements if either volume already exists.

#### Scenario: PK28 Replacing bundle artifacts preserves an existing installation
- **WHEN** an operator stops production, replaces only shipped files in its folder and recreates the stack without removing volumes
- **THEN** the same credentials, storage key, configuration, sign-in identity, incident, member and retained output remain usable without resubmitting the alert

#### Scenario: PK29 Existing data cannot silently acquire new credentials
- **WHEN** either production data volume exists and setup would otherwise generate new credentials
- **THEN** setup fails, leaves volumes and files unchanged and directs the operator to recover the existing configuration and key

#### Scenario: PC4 Evaluation stays separate
- **WHEN** the operator uses the shipped project defaults in a new folder
- **THEN** the project is `correlia-production` and its only durable service volumes are `correlia-production_postgres-data` and `correlia-production_nats-data`, distinct from evaluation

### Requirement: Prepare sign-in without opening the installation

Setup SHALL create distinct private email and session hashing values under `production:`. They SHALL survive restart and repeated setup without disclosure. The app SHALL use the server-owned files directly.

#### Scenario: B1 Fresh setup
- **WHEN** an installer runs setup, starts the image with the demo catcher, stops it and repeats setup and startup
- **THEN** the two distinct private values survive unchanged, a real code arrives and signs the installer in, neither value appears in the image, arguments, output or logs, and the catcher has no published port

#### Scenario: B2 Existing installation
- **WHEN** the same production installation starts again with its original private inputs
- **THEN** `.private/server` belongs to 10001 with mode 0700, its three files belong to 10001 with mode 0600, the app cannot write them and sign-in still succeeds

#### Scenario: B3 Incomplete inputs
- **WHEN** the server lacks a required private input such as a usable storage key
- **THEN** startup does not become ready, the error identifies the input without its contents, and no new credential replaces the original

## REMOVED Requirements

### Requirement: Keep network access local
**Reason**: The offline namespace prohibits direct outbound connections and requires a separate relay. Its Host and peer assumptions do not describe production access.
**Migration**: Use the production bridge requirement below. PK3, PK4, PK5, PK18 and PK20 keep their IDs. The server still publishes only on host loopback.

### Requirement: Upgrade with all old processes stopped
**Reason**: Production starts empty. No evaluation release is a supported predecessor. Retire PK14, PK15, PK26, PK27, PK30 and PK31 from packaging only.
**Migration**: Leave evaluation intact. Use a new folder and the production volumes in PK28–PK29 and PC4. Back up stopped production before future production upgrades.

### Requirement: Maintain queues as a signed-in person
**Reason**: PK33 and PK34 describe an evaluation upgrade and release-specific replay that no longer exist. Signed-in queue maintenance still applies.
**Migration**: Use the production queue requirement below and the same signed-in recipe. Existing command exit and interruption behavior stays in force.

## ADDED Requirements

### Requirement: Publish locally and connect out through the production bridge

Compose SHALL use its default bridge with NAT and direct routing off. Only Correlia SHALL publish ports, exactly `127.0.0.1:18080:18080` for API and `127.0.0.1:18082:18082` for web and hooks over TCP. No outside machine SHALL reach a service through host or container addresses. Insights SHALL stay off. Outgoing connections SHALL use ordinary DNS, ports and existing trust settings without requiring an external service for startup.

#### Scenario: PK3 Console reads and streams work from the host
- **WHEN** a browser on the Docker host opens `http://127.0.0.1:18082/incidents` without a session
- **THEN** it shows sign-in without loading protected lists or subscribing to their streams
- **AND** after sign-in and confirmation of the person it completes a snapshot and opens the wake-up stream, including after reload

#### Scenario: PK4 A separate peer cannot dial the stack
- **WHEN** a separate peer reaches a control listener on the Docker host and tries the host's non-loopback addresses and the stack's assigned container addresses via that host
- **THEN** it cannot complete a TCP connection to API, web, Insights, PostgreSQL, NATS, monitoring, the demo inbox, its delivery port or Alertmanager; even an HTTP error after connect fails isolation
- **AND** the running stack has exactly the two IPv4 loopback publications, including with the demo services running

#### Scenario: PK5 Production access requires a person
- **WHEN** a client sends a protected read or stream request without a session but with local-looking Host and forwarding headers
- **THEN** the server returns no list or stream data, while an authorized person can read and subscribe through the bridge
- **AND** a browser cannot sign in from an unlisted origin, and a cookie alone without cookie mode does not authorize an RPC

#### Scenario: PK18 Direct connections by name
- **WHEN** Correlia starts with a configured external submission server unavailable and that server later becomes reachable by name
- **THEN** startup and internal delivery do not depend on that destination, PostgreSQL accepts authenticated service traffic, the local output reaches `nats:4222` and the submission server receives a requested code after verified TLS and login
- **AND** production HTTP destinations still require HTTPS

#### Scenario: PK20 An occupied port prevents startup
- **WHEN** a different local process holds either of the two loopback ports before startup
- **THEN** startup identifies that port, does not move to a new address or port, and neither Correlia host listener remains open
- **AND** the process that owns the occupied port is left alone

### Requirement: Select one mail destination

The base service SHALL pass no `CORRELIA_SMTP_*` settings. The optional `compose.mail.yaml` SHALL select only the local catcher. `compose.smtp.yaml` SHALL select authenticated submission with required nonblank settings and a private password supplied by file only. An invalid remote configuration SHALL NOT select the catcher.

#### Scenario: PC5 No accidental remote settings
- **WHEN** all SMTP names exist in the operator environment with empty values and the base and demo configurations are rendered separately
- **THEN** none is passed by the base, and the demo passes only a nonempty sender and port, reaches its own catcher and exposes no host listener

#### Scenario: PC6 Authenticated mail by file
- **WHEN** an installer selects the SMTP file, supplies the host, port, sender and username and places a private password file in the install directory's `.private` folder
- **THEN** the server reads that file through a read-only mount as UID 10001, delivers a usable code over authenticated TLS and starts no demo inbox
- **AND** the password is absent from rendered Compose settings, image, container metadata, arguments and logs

#### Scenario: PC7 Incomplete mail selection
- **WHEN** the SMTP file is selected with a required substitution missing or empty
- **THEN** Compose refuses the configuration and identifies the setting before it can pass an empty value to the server
- **AND** a missing password bind source prevents startup without creating a directory, while a whitespace-only setting or invalid mounted password disables only mail and names the setting without its value or a local fallback

### Requirement: Maintain production queues as a signed-in person

The bundle SHALL support listing and replaying dead deliveries locally with a current operator or admin session obtained by email code. It SHALL NOT create, stage or use an operator credential pair.

#### Scenario: PK32 Maintenance with a code
- **WHEN** an invited operator obtains a code through the private mailbox, lists dead deliveries with the shipped recipe and replays one eligible occurrence after repairing its destination
- **THEN** the original delivery reaches the destination, the replay names that person and no session or code appears in command arguments, output or logs of the recipe

#### Scenario: PC8 Maintenance refuses other credentials
- **WHEN** a viewer, a caller with a wrong code or a holder of a machine token tries to list or replay deliveries
- **THEN** the caller gets no queue data, nothing is replayed and the bundle never generates or stages queue secrets
