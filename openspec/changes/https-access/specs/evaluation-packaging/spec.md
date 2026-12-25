# evaluation-packaging

## MODIFIED Requirements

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

## ADDED Requirements

### Requirement: Enable HTTPS separately
The production bundle SHALL supply `compose.https.yaml` for use alongside `compose.yaml` and the selected mail file. It SHALL require a public origin and fix secure cookies on. Only profile `https` in that combination SHALL add the stock nginx service with read-only site and TLS inputs and TCP port 443. Startup after a crash or reboot remains manual.

#### Scenario: H17 Operator's own nginx
- **WHEN** an operator selects `compose.smtp.yaml` and `compose.https.yaml` with the HTTPS origin and no profile
- **THEN** the app receives that one origin and Secure enabled, submission still uses the selected mail server, and the operator can serve the site through the two loopback ports without a packaged web server or certificate mount

#### Scenario: H18 Packaged nginx
- **WHEN** the operator also selects `--profile https` with the configured site and a private key readable only by its owner
- **THEN** only nginx publishes 443 in addition to the two loopback ports, and an admitted external client can use the site without direct access to any other service
- **AND** after Compose replaces Correlia at a different bridge address and the operator brings the complete stack up, the site serves the replacement without editing upstream addresses

#### Scenario: H19 Incomplete settings
- **WHEN** the operator selects the HTTPS file with an absent or empty public origin, or starts the packaged site without the required site or key
- **THEN** the former configuration fails before startup and in the latter case no working HTTPS site or fallback HTTP site opens
- **AND** the app ports stay restricted to loopback and no private value enters the image, command arguments or logs
