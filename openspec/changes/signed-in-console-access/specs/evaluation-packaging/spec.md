# Spec Delta

## MODIFIED Requirements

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
