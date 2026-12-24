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

A same-host Alertmanager sender or replay process SHALL be able to submit an authenticated webhook without opening a remote listener. A matching alert SHALL cross the configured incident threshold and appear in the signed-in console. The installed plugin SHALL deliver configured output to JetStream without changing stream ownership.

#### Scenario: PK6 A real Alertmanager alert reaches the console and JetStream
- **WHEN** the operator starts the optional demo and sends the example through the real Alertmanager on the project bridge
- **THEN** the signed-in console shows the matching crossed incident and member, and the configured JetStream stream retains the matching event and incident output
- **AND** no demo port is published and another bridge service cannot open the demo inbox

#### Scenario: PK7 Unauthenticated input does not create an incident
- **WHEN** a local sender omits the source credential or sends a wrong one
- **THEN** ingress refuses the request before admission and creates no incident or JetStream record for that delivery

### Requirement: Start, stop and retain state in dependency order

Correlia SHALL wait for the intended database and JetStream setup and apply pending migrations before serving incident reads or accepting webhooks. An orderly stop SHALL exit cleanly before its dependencies stop. A failed startup SHALL be visible without discarding data. The stack SHALL preserve PostgreSQL and JetStream data across stops and require a manual start after a crash or daemon restart.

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

## REMOVED Requirements

### Requirement: Keep network access local
**Reason**: The offline namespace prohibits direct outbound connections and requires a separate relay. Its Host and peer assumptions do not describe production access.
**Migration**: Use the production bridge requirement below. PK3, PK4, PK5, PK18 and PK20 keep their IDs. The server still publishes only on host loopback.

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
- **WHEN** Correlia starts with the bundled services and an external destination is unavailable, then a configured TLS destination becomes reachable by DNS name
- **THEN** startup and internal delivery do not depend on that destination, PostgreSQL accepts authenticated service traffic, the local output reaches `nats:4222` and the external destination receives the matching output over verified TLS
- **AND** production HTTP destinations still require HTTPS

#### Scenario: PK20 An occupied port prevents startup
- **WHEN** a different local process holds either of the two loopback ports before startup
- **THEN** startup identifies that port, does not move to a new address or port, and neither Correlia host listener remains open
- **AND** the process that owns the occupied port is left alone
