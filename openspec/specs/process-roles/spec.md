# process-roles Specification

## Purpose

Defines how the single Correlia server binary is started in a process role (`api`, `worker` or `all`), which
subsystems each role runs, how its health is reported and how it shuts down.

## Requirements

### Requirement: Role selection at startup
The server SHALL start in exactly one role, `api`, `worker` or `all`, chosen by an operator setting read at
startup. When no role is set, the role SHALL be `all`. The role in force SHALL be written to the startup log.

#### Scenario: Role set explicitly
- **WHEN** the server is started with the role setting `worker`
- **THEN** it runs in the `worker` role and its startup log names the role `worker`

#### Scenario: No role set
- **WHEN** the server is started without a role setting
- **THEN** it runs in the `all` role and its startup log names the role `all`

#### Scenario: Unknown role
- **WHEN** the server is started with the role setting `frontend`
- **THEN** it exits with a non-zero status before opening any listener or database connection, and its error
  output names the value `frontend` and the valid roles `api`, `worker`, `all`

### Requirement: Role selection keeps the other startup options
Choosing a role SHALL NOT change how any other startup option is read: the run mode, server id, logging
mode and migration options given on the command line keep their meaning in every role.

#### Scenario: Production mode with a role
- **WHEN** the server is started with run mode `production` and role `api`
- **THEN** it runs in run mode `production` and role `api`

#### Scenario: Startup options rejected as a whole
- **WHEN** the server is started with a command-line option it does not recognise, together with run mode
  `production`
- **THEN** it exits with a non-zero status naming the unrecognised option, rather than starting in a default
  run mode

### Requirement: Subsystems per role
Each subsystem SHALL declare the roles it runs in, and the server SHALL start exactly the subsystems of its
role. The console and HTTP ingress subsystems run in `api` and `all`; background subsystems run in `worker`
and `all`.

#### Scenario: api role
- **WHEN** the server starts in role `api`
- **THEN** the console is served and no background subsystem is started

#### Scenario: worker role
- **WHEN** the server starts in role `worker`
- **THEN** background subsystems are started and a request for the console is answered with 404

#### Scenario: Subsystem fails to start
- **WHEN** a subsystem of the role fails while starting
- **THEN** the server exits with a non-zero status and its error output names that subsystem

### Requirement: Health endpoints in every role
In every role the server SHALL answer `/livez`, `/readyz` and `/startupz` on its API port, without
authentication: 200 when healthy, 503 when not. `/readyz` SHALL report 503 while the database is unreachable.
`/startupz` SHALL report 503 until every subsystem of the role has started and the server is ready to stop
them on shutdown.

#### Scenario: Healthy server
- **WHEN** a server in any role has finished starting and its database is reachable
- **THEN** `/livez`, `/readyz` and `/startupz` each answer 200

#### Scenario: Subsystem still starting
- **WHEN** a subsystem of the role has not finished starting
- **THEN** `/startupz` answers 503, and it answers 200 once that subsystem has started

#### Scenario: Database unreachable
- **WHEN** the server's database stops accepting connections after startup
- **THEN** `/readyz` answers 503 while `/livez` still answers 200

### Requirement: Graceful shutdown
On SIGTERM or SIGINT the server SHALL stop accepting requests, then stop its started subsystems one at a time
in the reverse of their start order, waiting for each to finish, and only then close its database connections
and exit. A SIGTERM shutdown that completes
without error SHALL exit with status 0.

#### Scenario: SIGTERM
- **WHEN** a running server receives SIGTERM
- **THEN** it stops its subsystems in reverse start order, each finishing before the next starts stopping,
  all before its database connections close, and exits with status 0

#### Scenario: Subsystem fails to stop
- **WHEN** a background subsystem raises an error while stopping
- **THEN** the remaining subsystems are still stopped and the remaining shutdown steps still run, the error is
  logged with the subsystem's name, and the process exits with status 1

### Requirement: Repeated worker stop
Stopping the worker's ingest subsystems SHALL happen once. The first stop request SHALL report any error of that stop, as "Graceful shutdown" requires, after attempting to stop every subsystem. A further stop request, during or after the first, SHALL wait for the first to finish, SHALL complete without error whether the first succeeded or failed, and SHALL NOT stop any component a second time. A pipeline that was never started SHALL stop at once without error.

#### Scenario: Stop called twice
- **WHEN** the ingest workers have been stopped successfully and stop is called again
- **THEN** the second call completes without error and no subsystem's stop runs twice

#### Scenario: Concurrent stops that succeed
- **WHEN** a second stop is called while a first stop, which will succeed, is still stopping the subsystems
- **THEN** both calls complete after the subsystems have stopped, neither throws, and no subsystem's stop runs twice

#### Scenario: Stop again after a failed stop
- **WHEN** a subsystem raises an error while the first stop runs, and stop is called again after the first call has failed
- **THEN** the first call raises that error after the other subsystems were stopped, the second call completes without error, and no subsystem's stop runs twice

#### Scenario: Concurrent stop while the first fails
- **WHEN** a second stop is called while a first stop is running in which a subsystem raises an error
- **THEN** the first call raises that error, the second call completes without error after the first has finished, and no subsystem's stop runs twice

#### Scenario: Pipeline stopped before start
- **WHEN** a pipeline subsystem that was never started is stopped
- **THEN** the stop completes at once without error

### Requirement: Event Streams consumers run in background roles

Event Streams consumers SHALL run only in the `worker` and `all` roles, start after the pipeline and stop
before it. The pipeline and its database pool SHALL remain available throughout consumer shutdown so
the pipeline can still claim admitted rows.

#### Scenario: api role
- **WHEN** a server in role `api` starts with a stream source configured
- **THEN** it holds no lease and opens no connection to Icinga 2

#### Scenario: Shutdown order
- **WHEN** a `worker` with a connected consumer receives SIGTERM while the database is reachable and the lease row is free
- **THEN** the consumer stops and releases its lease before the pipeline stops, and the process exits as the graceful shutdown requirement states

#### Scenario: Shutdown with the lease row locked
- **WHEN** a `worker` with a connected consumer receives SIGTERM while another backend still holds the lease row lock
- **THEN** the consumer stops before the pipeline stops, its final write times out, its lease is left to expire, and the process exits as the graceful shutdown requirement states

#### Scenario: Shutdown with the database unreachable
- **WHEN** a `worker` with a connected consumer receives SIGTERM while the database is unreachable
- **THEN** the consumer stops before the pipeline stops, its lease is left to expire, and the process exits as the graceful shutdown requirement states

### Requirement: Opt-in shutdown when stdin closes

In every run mode, a server started with `CORRELIA_EXIT_ON_STDIN_CLOSE=1` SHALL use its ordered shutdown when stdin reaches EOF. During startup it SHALL finish the in-flight start step, start no later subsystem and never report ready after recording EOF. Without the opt-in, stdin EOF SHALL NOT stop the server.

#### Scenario: Parent closes stdin after readiness
- **WHEN** a parent closes stdin of a ready server with the opt-in enabled
- **THEN** the server stops accepting requests, stops its started subsystems once in reverse order, and releases its listeners and database connections before the process exits

#### Scenario: Parent closes stdin during startup
- **WHEN** the server records EOF while Serverpod or a subsystem is still starting
- **THEN** it starts no later subsystem after that step, does not report ready, and stops whatever it started once in reverse order before it exits

#### Scenario: Serverpod startup fails after EOF
- **WHEN** the server records EOF with the opt-in enabled and an in-flight Serverpod startup step fails
- **THEN** Correlia reports the failure and awaits ordered teardown before exiting non-zero without reporting ready

#### Scenario: Ordinary process starts without stdin
- **WHEN** a server starts with stdin already closed and the opt-in unset
- **THEN** the server starts and stays ready until stopped by another means

### Requirement: Local production listeners
In `production` every role SHALL bind Serverpod listeners to `127.0.0.1` unless `CORRELIA_LISTEN_ADDRESS` selects `0.0.0.0` for a private container network. Only these two literal values are valid. A direct local launch SHALL leave the override unset. The shipped Compose service SHALL set `0.0.0.0` only inside its network. The choice SHALL NOT change outgoing connections or other run modes.

#### Scenario: LP1 Compiled local start
- **WHEN** the compiled `all` server starts with the shipped production settings and private inputs without the listen override
- **THEN** its only TCP listeners are IPv4 `127.0.0.1:18080` for the API and `127.0.0.1:18082` for web, including hooks, with no wildcard, IPv6 or Insights socket
- **AND** readiness and the built console answer there, neither port accepts a connection on `127.0.0.2`, and the server can connect to PostgreSQL and send mail

#### Scenario: LP2 Explicit selection
- **WHEN** production starts with either permitted address
- **THEN** both listeners use that IPv4 address and keep their ports

#### Scenario: LP3 Invalid selection
- **WHEN** the production setting is empty or anything else, including a host name, whitespace or an IPv6 literal
- **THEN** startup exits with usage status 2 naming the setting before opening a listener or database connection

#### Scenario: LP4 Effective settings
- **WHEN** Serverpod loads the shipped production settings without overrides
- **THEN** both public addresses use HTTP with the LP1 hosts and ports, the database is `correlia` on local PostgreSQL 16 at `127.0.0.1:5432` as `postgres` without a data path, the RPC limit is 2,621,440 bytes, and neither persistent nor console session logging is enabled
- **AND** the only browser origin is `http://127.0.0.1:18082`

#### Scenario: PC2 Compiled Compose start
- **WHEN** the same compiled `all` image runs under the shipped Compose settings with `CORRELIA_LISTEN_ADDRESS=0.0.0.0`
- **THEN** the server process owns exactly two listening TCP sockets, IPv4 `0.0.0.0:18080` and `0.0.0.0:18082`, with no IPv6 or Insights listener
- **AND** both services answer from another container on the project bridge and on the two published host loopback ports, with the same public URLs as LP4 and, by default, its browser origin

#### Scenario: H20 HTTPS changes no listener
- **WHEN** the compiled production server starts with the production HTTPS origin and Secure cookies
- **THEN** it keeps the same API and web sockets, local public host settings and lack of an Insights socket as the corresponding local or Compose start
- **AND** the HTTPS origin replaces the default browser origin rather than adding a second one
