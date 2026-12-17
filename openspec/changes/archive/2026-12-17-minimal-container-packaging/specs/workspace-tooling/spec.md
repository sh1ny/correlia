# Workspace tooling delta

## ADDED Requirements

### Requirement: Gate the evaluation image on Linux

`Linux verification` SHALL require the evaluation bundle to build on Linux without registry publication. CI SHALL run the shipped bundle on every supported Docker Engine and Compose version pair and verify standalone startup, webhook-to-console delivery, network isolation, credentials, restart and upgrade. No Docker container, network or volume from another stack SHALL be used or removed by these checks.

#### Scenario: PK16 Every supported pair verifies the built bundle
- **WHEN** a pull request or a push to `main` runs Linux verification
- **THEN** each supported pair records its actual versions and passes the shipped-bundle checks, including a real Alertmanager, a real browser, a separate network peer and an isolated PostgreSQL 16 container

#### Scenario: PK17 A missing or failed evaluation check blocks Linux verification
- **WHEN** a required bundle build or check fails, is cancelled or skipped, or records no passing check on a supported version pair
- **THEN** `Linux verification` fails and names the failed or missing prerequisite

## MODIFIED Requirements

### Requirement: Tests use only their own PostgreSQL
Database tests SHALL use an embedded PostgreSQL whose data directory and socket directory both lie inside a
cluster root that the test package owns, one root per cluster. The evaluation packaging check instead
SHALL start and use its own isolated PostgreSQL 16 container and private data volume. No test or task
SHALL connect to, stop, signal or reuse any PostgreSQL server it does not own.

#### Scenario: Another PostgreSQL-like listener is present
- **WHEN** a decoy that is not the tests' own cluster listens on a loopback TCP port and on a
  `.s.PGSQL.<port>` socket outside the test's cluster root, and the `db` tests run
- **THEN** the tests pass against their own cluster, the decoy receives no connection, and the decoy process
  is still running

#### Scenario: Database identity
- **WHEN** a `db` test asks its database for its data directory and its socket directories
- **THEN** both lie inside the test's own cluster root

#### Scenario: Clusters started side by side
- **WHEN** a test run starts more than one cluster (the shared test cluster and a child server's)
- **THEN** each has its own cluster root, the same root on every run of the same test, and each root used by a
  single test is deleted once its server and its PostgreSQL have stopped

#### Scenario: Interrupted end-to-end run
- **WHEN** only the process running an `e2e` test is killed with SIGKILL while its child server is running,
  this is repeated once more, and the same test is then run to completion
- **THEN** the final run passes; afterwards no child server of the earlier runs and no PostgreSQL process of
  that test's cluster root remains; the number of cluster roots under the test package is the same as after
  the first run; and a decoy listener outside the test's roots received no connection and is still running

#### Scenario: Re-run while the previous server is still stopping
- **WHEN** a test's previous child server is held in its graceful shutdown and a replacement child for the same
  cluster root is started immediately
- **THEN** the replacement does not start or attach to the cluster while the previous child runs, starts and
  passes once the previous child has exited, and, if the previous child is still running at the replacement's
  deadline, exits non-zero naming the cluster root, with the previous child's cluster untouched

### Requirement: Tests use only their own NATS server
NATS-backed tests SHALL start their own embedded JetStream server on a free loopback port with private
scratch storage. The evaluation packaging check instead SHALL start and use its own isolated NATS
JetStream container on its private namespace's loopback and private volume. Both paths SHALL stop their
own server and remove their own test storage, and SHALL NOT connect to another NATS server.

#### Scenario: Test-owned server
- **WHEN** a NATS-backed test runs
- **THEN** it publishes only to a server it started on a loopback port, and after the run neither that server's process nor its storage remains

#### Scenario: Server fails to start
- **WHEN** the embedded server cannot start, for example because its storage folder is not writable
- **THEN** the test fails naming the NATS startup error rather than falling back to any other server
