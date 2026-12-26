# evaluation-packaging Specification

## Purpose

Install and run Correlia on one Linux server with Docker Compose, without a development checkout. PostgreSQL and NATS JetStream store its data. The console needs sign-in, and by default other machines cannot reach any port of the installation. An optional demo adds a real Alertmanager sender.

## Requirements

### Requirement: Standalone evaluation bundle

The bundle SHALL build its Linux production image locally with one Compose command. It SHALL run the compiled `all` server, console, installed `output-nats`, runtime dependencies and migrations with dedicated PostgreSQL 16 and NATS JetStream. Require rootful Docker Engine 28.3.3 or later. Test x86-64 Engine/Compose pairs 29.6.0/5.1.4 and 29.10.2/5.8.1. Both x86-64 and arm64 SHALL run natively. Never publish or pull a Correlia image.

#### Scenario: PK1 Start the shipped bundle in an empty folder
- **WHEN** an operator extracts a verified source release on either CPU, runs `docker compose build correlia`, runs setup, selects mail and starts the stack with `docker compose up -d --wait`
- **THEN** the server, PostgreSQL 16 and NATS JetStream run without a Git checkout or host mise, Dart, Flutter or Go, and the web server serves the built console at `/incidents`
- **AND** the console's packaged `assets/assets/config.json` contains `{"apiUrl":"http://127.0.0.1:18080/"}` and the browser uses that API

#### Scenario: PK2 Start without loading the local image
- **WHEN** the expected local image is absent and the operator runs setup or tries to start the stream initializer alone without a build
- **THEN** setup fails before creating private files and names the build command, and the initializer cannot fetch a Correlia image

#### Scenario: PC1 Old Docker daemon
- **WHEN** setup finds a server version below 28.3.3 or cannot establish that the minimum is met
- **THEN** it stops before starting services, names the Engine requirement and publishes no port

#### Scenario: SR11 Enforce the tested inputs
- **WHEN** an installed plugin input differs from its reviewed checksum or dependency resolution would change the locked packages
- **THEN** the build fails without installing the new image or modifying the running stack, saved choices or previous version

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

### Requirement: Publish edits to the evaluation configuration
The operator SHALL be able to read the active revision and snapshot ID locally without opening PostgreSQL to the host. A restart SHALL use the normal guarded publication rules when the operator replaces the sample configuration with a higher revision.

#### Scenario: PK22 Edit the sample rule and add a sender
- **WHEN** the operator reads the active revision and snapshot ID, then adds a source credential, publishes an edited rule with the next revision and matching guard, and restarts the stack
- **THEN** the new source can send an authenticated alert, and the console shows the incident under the edited rule

#### Scenario: PK23 A stale config edit is refused
- **WHEN** a restart has a new config revision but its snapshot guard is stale
- **THEN** startup reports a snapshot mismatch and leaves the active configuration and credentials unchanged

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

Production SHALL start empty in a separate folder with project `correlia-production` and its own named volumes. It SHALL NOT adopt or change an evaluation installation. From 0.1.0 onward production upgrades SHALL reuse the same production project, credentials and both data volumes. Setup SHALL NOT generate replacements if either volume already exists. Building another version SHALL preserve the previous image and operator files.

#### Scenario: PK28 Replacing bundle artifacts preserves an existing installation
- **WHEN** an operator builds a different version, stops and backs up production, transfers the private files and choices to the new bundle and recreates the stack without removing volumes
- **THEN** the same credentials, storage key, configuration, sign-in identity, incident, member and retained output remain usable without resubmitting the alert
- **AND** both image tags remain local, and `.env`, mail, nginx and TLS settings survive the switch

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

### Requirement: Publish locally and connect out through the production bridge

Compose SHALL use its default bridge with NAT and direct routing off. Correlia SHALL publish only `127.0.0.1:18080:18080` for API and `127.0.0.1:18082:18082` for web and hooks over TCP. Only the optional HTTPS site may accept outside connections. No other service SHALL be reachable from outside through host or container addresses. Insights SHALL stay off. Outgoing connections SHALL use ordinary DNS, ports and existing trust settings without requiring an external service for startup.

#### Scenario: PK3 Console reads and streams work from the host
- **WHEN** a browser on the Docker host with the default local settings opens `http://127.0.0.1:18082/incidents` without a session
- **THEN** it shows sign-in without loading protected lists or subscribing to their streams
- **AND** after sign-in and confirmation of the person it completes a snapshot and opens the wake-up stream, including after reload

#### Scenario: PK4 A separate peer cannot dial the stack
- **WHEN** with the HTTPS service off, a separate peer reaches a control listener on the Docker host and tries the host's non-loopback addresses and the stack's assigned container addresses via that host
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

The bundle SHALL support listing and replaying dead deliveries locally with a current admin session obtained by email code. It SHALL NOT create, stage or use an operator credential pair. The shipped recipe SHALL request device sign-out for every session it obtains, after a completed replay as well as after a refusal.

#### Scenario: PK32 Maintenance with a code
- **WHEN** an invited admin obtains a code through the private mailbox, lists dead deliveries with the shipped recipe and replays one eligible occurrence after repairing its destination
- **THEN** the original delivery reaches the destination, the replay names that person and no session or code appears in command arguments, output or logs of the recipe

#### Scenario: PC8 Maintenance refuses other credentials
- **WHEN** an operator, a viewer, a caller with a wrong code or a holder of a machine token tries to list or replay deliveries
- **THEN** the caller gets no queue data, nothing is replayed, the recipe requests device sign-out for any session it obtained and the bundle never generates or stages queue secrets

### Requirement: Save the installation choice once
The base file SHALL work alone without `.env`. For other installs the guide SHALL set `COMPOSE_FILE` and `COMPOSE_PROFILES` once in the installation's `.env`, explain that explicit `-f` overrides `COMPOSE_FILE`, and use neither file nor profile flags in operator commands, except to stop the example sender. Setup and the optional Alertmanager example SHALL preserve that selection.

#### Scenario: H21 Base and mail without HTTPS
- **WHEN** an operator uses plain `docker compose` commands with no selection, then separately with just the demo mailbox or authenticated mail saved alongside the base
- **THEN** the base passes no mail settings, the demo uses only the local catcher and authenticated mail uses only the configured submission server
- **AND** none starts nginx, and running and stopping the example sender leaves the selected stack running and the next start unchanged

### Requirement: Enable HTTPS separately
The production bundle SHALL supply `compose.https.yaml` for use alongside `compose.yaml` and the selected mail file. It SHALL require a public origin and fix secure cookies on. Only profile `https` in that combination SHALL add the stock nginx service with read-only site and TLS inputs and TCP port 443. Startup after a crash or reboot remains manual.

#### Scenario: H17 Operator's own nginx
- **WHEN** an operator saves the base, `compose.smtp.yaml`, `compose.https.yaml`, the HTTPS origin and an empty profile list in `.env` and runs `docker compose up -d --wait`
- **THEN** the app receives that one origin and Secure enabled, submission still uses the selected mail server, and the operator can serve the site through the two loopback ports without a packaged web server or certificate mount

#### Scenario: H18 Packaged nginx
- **WHEN** the operator also saves `COMPOSE_PROFILES='https'` with the configured site and a private key readable only by its owner
- **THEN** only nginx publishes 443 in addition to the two loopback ports, and an admitted external client can use the site without direct access to any other service
- **AND** after Compose replaces Correlia at a different bridge address and the operator brings the complete stack up, the site serves the replacement without editing upstream addresses
- **AND** `docker compose stop` stops nginx too, and the same start command brings the site back

#### Scenario: H19 Incomplete settings
- **WHEN** the operator selects the HTTPS file with an absent or empty public origin, or starts the packaged site without the required site or key
- **THEN** the former configuration fails before startup and in the latter case no working HTTPS site or fallback HTTP site opens
- **AND** the app ports stay restricted to loopback and no private value enters the image, command arguments or logs
