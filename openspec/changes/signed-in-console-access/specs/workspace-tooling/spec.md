# Spec Delta

## MODIFIED Requirements

### Requirement: Simulator command line

A command-line tool SHALL sign in with an emailed code as an operator or admin, call the rule simulator for a pasted event file or a stored event key (ID, `observed_at`, optional disposition), optionally with a draft matcher file, and print the trace in a readable form or as JSON.

#### Scenario: Trace a stored event
- **WHEN** the signed-in operator runs the tool with the ID and `observed_at` of a stored alert
- **THEN** it prints each rule, each condition leaf with its reason, each action's effect and the final labels

#### Scenario: Malformed timestamp
- **WHEN** the owner passes an `observed_at` with no offset or an invalid calendar date
- **THEN** the tool prints the simulator's `invalid_input` error for `observedAt` and exits non-zero

#### Scenario: Simulator error
- **WHEN** the tool gets an `event_not_found`, `raw_unavailable`, `ambiguous_member`, `invalid_input` or validation error from the simulator
- **THEN** it prints the error code and field and exits with a non-zero status

#### Scenario: AC11 Command refuses access
- **WHEN** sign-in fails or a viewer runs a valid simulation command
- **THEN** the command exits nonzero without a trace or disclosing the code or session in its output or arguments
- **AND** help and local usage errors require no sign-in

### Requirement: Interactive console check

The demo SHALL sign in for protected checks in both modes and print the console URL and a retained-message inspection command. It SHALL hold firing alerts until Enter, send the recoveries, and keep the console available until Ctrl-C. The runbook SHALL document both manual checks. In development only, `CORRELIA_DEMO_CONSOLE_DIR` SHALL select a console directory instead of the default bundle; the demo SHALL patch only its own copy.

#### Scenario: Firing rows clear without a reload
- **WHEN** the owner opens the printed console URL, signs in as a demo viewer, opens Alerts, verifies the expected firing rows and presses Enter in the demo
- **THEN** the owner confirms the expected firing rows disappear from the same console page without a reload
- **AND** the separate headless CI test does not substitute for either manual check

#### Scenario: Windows forwards the WSL demo through IPv6 loopback
- **WHEN** a Windows browser opens the demo console hosted in WSL and the WSL relay serves `localhost` through IPv6 loopback
- **THEN** the printed console URL and the API URL in the run-owned asset use `localhost` and the current web and API ports, respectively
- **AND** the app can load its snapshot and receive live updates after the recoveries on the same page
- **AND** the demo's own HTTP and RPC requests still verify the accepted socket for the exact run attempt

#### Scenario: A check-mode port is stolen
- **WHEN** a foreign listener claims an API port selected for `--check` before the child can bind it
- **THEN** the demo proceeds against the successful retry and verifies that the served `/assets/assets/config.json` points to that child's API, not the foreign listener
- **AND** a separate headless browser CI test proves that the actual built app calls the successful child's API; the demo command and `--check` do not require a browser
- **AND** readiness sends no HTTP bytes to the foreign listener, even if it can answer `/startupz`
- **AND** a retry on the same root starts only after the failed attempt has a clean stop receipt or separately verified bind-rollback proof

#### Scenario: Served asset does not identify the owned API
- **WHEN** the console serves a missing, invalid or mismatched configuration asset
- **THEN** the demo stops and exits non-zero without offering a console URL

#### Scenario: An interactive fixed port is occupied
- **WHEN** another process holds a fixed port required by the interactive demo
- **THEN** the demo reports the collision without retrying on a different port, leaves the foreign listener alone, and exits non-zero

#### Scenario: Serve a run-owned console in development only
- **WHEN** a server starts with `CORRELIA_DEMO_CONSOLE_DIR` set
- **THEN** development serves that directory and other run modes ignore it
- **AND** the demo leaves the checkout's bundle unchanged

#### Scenario: AC12 No demo exception
- **WHEN** an anonymous visitor opens the running demo and the runner checks the simulator and live data
- **THEN** the visitor sees sign-in, the runner uses its own operator session, and no code or session appears in the printed instructions or logs
