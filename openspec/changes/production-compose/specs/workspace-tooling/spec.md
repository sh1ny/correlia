## MODIFIED Requirements

### Requirement: Tests use only their own NATS server
NATS-backed tests SHALL start their own embedded JetStream server on a free loopback port with private scratch storage. The packaging check instead SHALL use its own isolated NATS JetStream container on its project bridge and private volume. Both paths SHALL stop their own server and remove their own test storage, and SHALL NOT connect to another installation's NATS server.

#### Scenario: Test-owned server
- **WHEN** a NATS-backed test runs outside the packaging check
- **THEN** it publishes only to a server it started on a loopback port, and after the run neither that server's process nor its storage remains

#### Scenario: Server fails to start
- **WHEN** the embedded server cannot start, for example because its storage folder is not writable
- **THEN** the test fails naming the NATS startup error rather than falling back to any other server

#### Scenario: PC3 No host fallback
- **WHEN** the packaging check starts the shipped stack on a disposable runner with control listeners on the host's PostgreSQL and NATS ports
- **THEN** authenticated requests and internal delivery use the project's database and broker, neither control receives traffic from the stack and both controls still answer after teardown

### Requirement: Native Linux image proof
The packaging check SHALL exercise the shipped Compose bundle on native Linux x86-64 and arm64 for the same revision without publishing the image. Each run SHALL use only its own isolated services, private files and volumes. `Linux verification` SHALL require both native results as well as the bundle build and both supported x86-64 Engine/Compose jobs.

#### Scenario: LI9 Prove sign-in and delivery on both CPUs
- **WHEN** both native jobs run with their own PostgreSQL 16, JetStream and private demo inbox
- **THEN** each job serves the console, rejects a wrong code, accepts a mailed code backed by an Argon2id hash, reads the signed-in person and proves delivery of the matching alert through the installed output
- **AND** each job checks both compiled bind choices, publishes only the two loopback ports for the Compose launch and none for the local launch, and neither uses a host database or broker, uploads runtime secrets or leaves its test resources behind on normal completion

#### Scenario: LI10 An incomplete proof blocks the gate
- **WHEN** either required native job fails, skips, is cancelled while the gate is active or supplies no successful verification output
- **THEN** the gate names the missing or failed prerequisite and cannot report success even if both supported Docker pairs passed
