# Parent-owned server lifetime

## ADDED Requirements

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
