# workspace-tooling Specification

## Purpose

Defines the pinned Linux toolchain and the tasks that developers and CI run on the Correlia workspace:
checking, code generation, analysis and tiered tests, with each test run confined to its own embedded
PostgreSQL.

## Requirements

### Requirement: Pinned Linux toolchain
Every tool a task runs (Dart, Flutter, the Serverpod CLI, Go, buf, OpenSpec) SHALL come from the versions
pinned in the repository and resolve to a Linux executable, never to one reached through the Windows PATH.
A task SHALL fail, naming the tool, when a pinned tool is missing or has another version.

#### Scenario: Tools resolve on Linux
- **WHEN** a developer in WSL asks the toolchain where each pinned tool lives
- **THEN** every path is a Linux path, not one under `/mnt/`, and each tool reports its pinned version

#### Scenario: Wrong Serverpod CLI version
- **WHEN** a task needs the Serverpod CLI and the installed one is not the pinned version
- **THEN** the task fails before doing any work, naming the Serverpod CLI, the pinned version and the found
  version

### Requirement: Tasks run on plain Linux
The tasks SHALL NOT depend on WSL: no Windows paths, no Windows interop and no WSL-only commands, so a Linux
CI runner can run them unchanged.

#### Scenario: Task definitions
- **WHEN** the task definitions and the scripts they call are searched for `/mnt/`, `wslpath`, `.exe` and
  `cmd.exe`
- **THEN** no match is found

#### Scenario: Windows tool on PATH
- **WHEN** the PATH also contains a Windows copy of a pinned tool
- **THEN** the tasks still run the pinned Linux copy

### Requirement: Check gate
`mise run check` SHALL be the gate run before every push and by CI on every pull request, and SHALL fail when
any of its steps fails. Its steps SHALL cover OpenSpec validation, static analysis of every package with no
issues, formatting, and the fast tests.

#### Scenario: Clean workspace
- **WHEN** `mise run check` runs on a workspace with no analysis issues, formatted code and passing fast tests
- **THEN** it exits 0

#### Scenario: Analysis issue
- **WHEN** a package has an analysis warning
- **THEN** `mise run check` exits non-zero and its output names the file and the issue

### Requirement: Test tier selection
Tests SHALL be grouped in tiers by tag: untagged fast tests, `db`, `e2e`, `plugin` and `load`.
`mise run test` with no arguments SHALL run only the fast tests. Arguments given to it SHALL be passed to the
test runner, so a tag selection runs exactly the tests with that tag; arguments that select no tag SHALL still
run only the fast tests. `load` tests SHALL run only when asked for by name.

#### Scenario: Default run
- **WHEN** `mise run test` runs with no arguments
- **THEN** the fast tests run and no `db`, `e2e`, `plugin` or `load` test runs

#### Scenario: Select the db tier
- **WHEN** `mise run test -- --tags db` runs
- **THEN** every `db` test runs, at least one test runs, and no untagged test runs

#### Scenario: Reporting arguments only
- **WHEN** `mise run test -- --reporter expanded` runs
- **THEN** the fast tests run with that reporter and no `db`, `e2e`, `plugin` or `load` test runs

#### Scenario: Load asked for by name
- **WHEN** `mise run test -- --tags load` runs
- **THEN** the `load` tests run and no other test runs

#### Scenario: All tiers except load
- **WHEN** the task for every tier except `load` runs
- **THEN** fast, `db`, `e2e` and `plugin` tests run and no `load` test runs

#### Scenario: Unknown tag
- **WHEN** `mise run test -- --tags dbb` runs
- **THEN** the run exits non-zero rather than passing with zero tests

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

### Requirement: Recovery after a killed test run
A test run whose process was killed with SIGKILL SHALL NOT stop the next run: the next run SHALL recover the
leftover cluster, identified by its data directory and never by process name, and its tests SHALL pass.

#### Scenario: Test server killed
- **WHEN** a process that started the tests' embedded PostgreSQL is killed with SIGKILL, and the `db` tests
  are run again
- **THEN** the second run passes, and afterwards no PostgreSQL process of that data directory remains

### Requirement: Local passwords on a fresh clone
The development and test database passwords SHALL be created per clone and never committed. A task that
needs them SHALL create them when the passwords file is missing, SHALL never overwrite an existing file, and
SHALL fail with a message naming the file and the missing section when the file lacks a needed section.

#### Scenario: Fresh clone
- **WHEN** `mise run test -- --tags db` runs in a fresh clone with no passwords file
- **THEN** a passwords file with development and test sections is created, the db tests pass, and
  `git status` does not list the passwords file

#### Scenario: Existing file without a test section
- **WHEN** the passwords file exists with no `test` section and a db test run starts
- **THEN** the task exits non-zero with a message naming the passwords file and the `test` section, and the
  file is unchanged

### Requirement: Code generation is current
The generated server and client code committed in the repository SHALL match what the pinned Serverpod
generator produces from the models and endpoints.

#### Scenario: Stale generated code
- **WHEN** an endpoint or model is changed without regenerating
- **THEN** `mise run check` fails, naming the generated files that differ

#### Scenario: Current generated code on a clean clone
- **WHEN** `mise run check` runs on a clean clone whose generated code is current
- **THEN** the generation check passes, and `git status` of the clone is unchanged afterwards

### Requirement: Reproducible event contract generation
`mise run proto` SHALL generate Dart event types, a payload JSON Schema and Dart bound constants from protobuf with standard annotations and pinned Linux tools, without global plugins. Identical inputs SHALL produce identical bytes. Generation failure SHALL name the stage and exit non-zero. The check/proto task chains SHALL prepare pinned validator dependencies automatically, with network needed only to fill missing first-run caches.

#### Scenario: Generate in a fresh clone
- **WHEN** pinned mise tools and Dart dependencies are installed in a clean clone with no Node validator modules and `mise run proto` runs twice
- **THEN** its task chain installs the pinned validator dependencies without a manual step and both runs produce byte-identical Dart, payload schema and bound constants

#### Scenario: Generator cannot run
- **WHEN** a required pinned plugin cannot run or protobuf input is invalid
- **THEN** generation exits non-zero naming the tool or input error instead of reporting current outputs

### Requirement: Event compatibility gate
`mise run check` SHALL lint protobuf and run Buf FILE breaking checks against the committed v1.0 descriptor baseline. Existing v1.0 field rules and enum domains SHALL remain unchanged, including scalar, collection and numeric bounds. Optional additions SHALL pass without editing the baseline; deleting or renaming fields, reusing numbers or adding required fields SHALL fail. The gate SHALL fail if its baseline is missing.

#### Scenario: Add optional bounded field
- **WHEN** a candidate minor contract adds an optional bounded field without altering existing fields
- **THEN** compatibility checks pass against the initial baseline without changing its bytes

#### Scenario: Existing value domains cannot widen in a minor
- **WHEN** a v1.1 candidate increases summary maxLength from 256 to 512 or widens an existing collection limit or numeric range
- **THEN** compatibility fails naming the changed constraint; a new optional field or major is required because older readers retain the original limits

#### Scenario: Break existing consumers
- **WHEN** a candidate removes a v1.0 field, changes its JSON name, reuses its number, changes its validation rules or adds a required field
- **THEN** compatibility checks exit non-zero naming the incompatible change

#### Scenario: Missing compatibility baseline
- **WHEN** the committed v1.0 descriptor baseline is missing
- **THEN** the compatibility gate fails rather than skipping or silently rebuilding it

### Requirement: Generated event outputs are current
`mise run check` SHALL regenerate event outputs in disposable scratch space and compare every generated file in both directions. Missing, extra or changed outputs SHALL fail with paths and the regeneration command. The check SHALL NOT modify the checkout and SHALL remove its scratch files on success or failure. Existing Serverpod generation verification SHALL remain enabled.

#### Scenario: Current contract outputs
- **WHEN** the committed Dart event code, payload JSON Schema and bound constants match regeneration
- **THEN** the check exits successfully without changing checkout files

#### Scenario: Deleted or obsolete output
- **WHEN** a generated schema is missing or an obsolete generated Dart file remains
- **THEN** the check fails naming each differing path and `mise run proto`, leaves checkout bytes unchanged and removes scratch files

### Requirement: Payload schemas have executable fixture validation
Generated payload schemas SHALL be checked with a pinned validator supporting their schema draft. Validation SHALL cover the canonical JSON representation, required presence, scalar limits, map entry/key/value limits and timestamp formats. This is a build-time check; runtime readers SHALL additionally enforce identity consistency, decoded byte limits and aggregate wire bounds.

#### Scenario: Canonical payload is schema valid
- **WHEN** a positive payload fixture contains snake_case fields, numeric bounded raw size, a nanosecond timestamp and base64 byte data
- **THEN** the generated payload schema accepts it with the pinned draft-2020-12 validator

#### Scenario: Payload constraints reject invalid values
- **WHEN** payload fixtures omit a required field, use an undeclared alias, exceed a string or map-entry bound, or contain an invalid timestamp
- **THEN** the generated schema validator rejects each fixture at its offending field

### Requirement: Shared patterns match complete field values
Contract string patterns SHALL be anchored whole-value patterns using syntax shared by RE2, ECMA-262 and Dart. Generated-schema and runtime validation SHALL reject strings containing only a valid substring rather than a valid complete value.

#### Scenario: Valid source-kind token
- **WHEN** schema and runtime validators receive source kind `alertmanager`
- **THEN** both accept it as a complete valid token

#### Scenario: Valid substring does not validate the whole token
- **WHEN** schema and runtime validators receive source kind `Bad-Kind!alertmanager`
- **THEN** both reject it despite its valid `alertmanager` substring

### Requirement: Reproducible plugin protocol generation
`mise run proto` SHALL generate the Dart and Go code of `correlia.plugin.v1` from its protobuf with pinned tools, producing identical bytes for identical inputs. `mise run check` SHALL lint the protocol and fail, naming the paths, when the committed generated code differs from the regenerated code. A protocol change SHALL leave the frozen event-v1.0 baseline untouched.

#### Scenario: Current protocol outputs
- **WHEN** the committed Dart and Go protocol code matches regeneration
- **THEN** the check passes without changing checkout files

#### Scenario: Stale protocol output
- **WHEN** the protocol protobuf changes without regeneration
- **THEN** `mise run check` fails naming each differing generated path and `mise run proto`

### Requirement: Pinned plugin and NATS tool builds
The first-party Go plugins and the NATS dev/test tool SHALL build through mise from modules pinned with checksums, using the pinned Go toolchain. A tier that needs them SHALL build them first. A failed build SHALL name the module and stop the tier before any test runs.

#### Scenario: Plugin tier on a clean clone
- **WHEN** `mise run test -- --tags plugin` runs on a clean clone with an empty build output folder
- **THEN** the NATS plugin and NATS tool are built from their pinned modules, and the NATS tests run against a JetStream server owned by the test

#### Scenario: Module checksum mismatch
- **WHEN** a dependency's downloaded content does not match its recorded checksum
- **THEN** the build fails naming the module, and no test of that tier runs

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

### Requirement: Child server tests budget their own deadlines
Every test that starts server child processes SHALL have its own test timeout, at least the sum of the
readiness and shutdown deadlines the harness allows each child the test starts in sequence, so a harness
deadline always fails before the runner's timeout. No such test SHALL run on the runner's default timeout. A
check in `mise run check` SHALL fail, naming the file and line, when a test that starts a child server has no
timeout of its own.

#### Scenario: Slow but healthy child under full-suite load
- **WHEN** the full suite runs at the default concurrency and a child server takes longer than the runner's
  default timeout to become ready, but less than the harness's readiness deadline
- **THEN** the test does not time out, and its own assertions decide whether it passes

#### Scenario: Child never becomes ready
- **WHEN** a child server is not ready within the harness's readiness deadline, in a test that starts one or
  several children in sequence
- **THEN** the test fails with the harness's readiness error and the child's output, not with a test-runner
  timeout

#### Scenario: Readiness deadline while a real child is held in startup
- **WHEN** a real child is held in startup and the test advances the harness's readiness clock to its deadline
- **THEN** the harness reports its readiness error with the child's startup output
- **AND** the child acknowledges stdin EOF before the test releases startup, then exits without reporting ready
- **AND** no real-time deadline determines any of these expected outcomes

#### Scenario: New child server test without a timeout
- **WHEN** a test file that starts a child server declares a test with no timeout of its own
- **THEN** `mise run check` fails and names that file and line

### Requirement: Child server startup survives a lost port
When a child exits during startup because a port the harness picked for it is already in use, the harness
SHALL start it again on freshly picked ports, at most a fixed small number of attempts, within the one readiness
deadline. Any other startup failure SHALL fail at once with the child's output. A retry SHALL keep the same
database, cluster root and environment.

#### Scenario: Port taken between pick and bind
- **WHEN** another process binds a child's pre-picked API or web port before the child does
- **THEN** the child is started again on fresh ports and the test proceeds against the new ports

#### Scenario: Port lost on every attempt
- **WHEN** every attempt fails because a port is already in use
- **THEN** the test fails after the last attempt with an error naming the attempts and the last child's output

#### Scenario: Startup fails for another reason
- **WHEN** a child exits during startup for any reason other than a port already in use, such as a migration or
  configuration error
- **THEN** the test fails on the first attempt with the child's output, and no second child is started

### Requirement: A child's exit and readiness describe the child the test owns
A child's reported exit SHALL be the exit of its final attempt: an attempt that failed on a lost port and is
being retried SHALL NOT complete it. The harness SHALL declare a child ready only when its readiness endpoint
answers and the listener on the child's API port belongs to the child's own current process. Stopping or
killing a child SHALL stop further retries and act on its current attempt.

#### Scenario: Caller waits on exit and readiness together
- **WHEN** a test waits for whichever comes first of the child's exit and its readiness, and the first attempt
  fails on a lost port
- **THEN** the test sees neither that attempt's exit nor a failure; it sees the outcome of the retried attempt

#### Scenario: Another server answers on the stolen API port
- **WHEN** the process that took a child's API port answers the readiness endpoint with success
- **THEN** the harness does not declare the child ready on that port, retries the child on fresh ports, and the
  child's reported API port is not the stolen one

#### Scenario: An unrelated descriptor closes during ownership inspection
- **WHEN** the child's readiness endpoint answers with success and one of the child's unrelated descriptors closes after enumeration but before inspection
- **THEN** the harness still recognizes the listener if a remaining descriptor matches the listening socket on the child's API port
- **AND** a missing descriptor alone does not establish listener ownership

#### Scenario: Teardown while a retry is pending
- **WHEN** a test stops or kills a child while a lost-port retry is being started
- **THEN** no further attempt starts, the attempt that was being started is stopped, and the child's exit
  completes once

### Requirement: Linux CI verification
Every pull request to `main` and every push to `main` SHALL run independent, parallel Linux jobs for `mise run check`, all tests selected by `mise run test:all`, and the headless Chrome enrichment demo. Tests SHALL run on fresh Linux runners and exclude the `load` tier. The required check named `Linux verification` SHALL succeed only if every required command succeeded and each test job recorded at least one passing, non-skipped test case.

#### Scenario: Passing pull request
- **WHEN** a pull request to `main` runs `mise run check`, the non-load server tests, the full Icinga2 sender suite, and the real Chrome enrichment demo, and all pass
- **THEN** the `Linux verification` check of that head concludes `success`

#### Scenario: Failing gate
- **WHEN** a pull request's head fails `mise run check`, for example on an unformatted file
- **THEN** the `Linux verification` check concludes `failure` and the check job log names the failing step
- **AND** other required jobs do not depend on `mise run check` succeeding

#### Scenario: Failing test tier
- **WHEN** any required test job fails, including the Icinga2 sender or the real Chrome demo
- **THEN** the `Linux verification` check concludes `failure` and the failing job log identifies the failure

#### Scenario: Cancelled or skipped prerequisite
- **WHEN** a required job is cancelled or skipped while the workflow remains active, its required command does not succeed, or a test job records no passing, non-skipped case
- **THEN** the `Linux verification` check concludes `failure` and names the prerequisite that did not pass

#### Scenario: Pinned tools only
- **WHEN** any verification job installs its toolchain
- **THEN** the doctor check (`mise run doctor`, or the doctor step of `mise run check` in the check job) passes on that job's runner before its tests run, for the versions pinned in `mise.toml`

#### Scenario: Superseded run
- **WHEN** a new commit is pushed to a pull request while its previous `Linux verification` run is still running
- **THEN** the previous run is cancelled and cannot satisfy the required check for the new head

#### Scenario: Successive pushes to main
- **WHEN** three commits are pushed to `main` one after another while the first push's `Linux verification` run is still running
- **THEN** none of the three runs is cancelled or replaced by concurrency grouping, and each runs all required checks for its own commit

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

### Requirement: Simulated enrichment run

`mise run demo:enrichment` SHALL build the pinned demo tools and console, then use an isolated development server and JetStream to check simulated Alertmanager, Thanos Ruler, Icinga2 webhook and generic webhook input. It SHALL print one expected row per alert and compare deliveries without assuming order. `--check` SHALL run the same checks, including recoveries, without terminal input.

#### Scenario: Four webhook variants reach JetStream
- **WHEN** the demo sends firing and recovery observations through its four webhook variants
- **THEN** the delivered subjects and canonical fields match the expected rows, including source, kind, status, matcher changes and noise class where expected
- **AND** recoveries have the corresponding firing fingerprints and distinct observation IDs
- **AND** `--check` completes without Enter or Ctrl-C

#### Scenario: Delivered evidence differs
- **WHEN** a delivery is missing, unexpected, duplicated, invalid or differs from its expected row
- **THEN** the command reports the case and mismatch, stops its children, and exits non-zero without a pass result

### Requirement: Enrichment and simulator evidence

The demo SHALL verify enrichment from local matcher actions and a simulated instant query on the delivered events. It SHALL use the simulator CLI against a stored observation and compare the reported effects with expected results. A failed matcher patch SHALL be distinguishable from a failed ingest or delivery.

#### Scenario: Matcher and instant-query results agree with the demo table
- **WHEN** the demo submits a matching event and runs the simulator CLI on its stored key
- **THEN** the delivered event has the expected local enrichment and query result, and the CLI shows the expected rule outcomes, final labels and query action effect

#### Scenario: An instant query sends the wrong observation time
- **WHEN** a query returns the expected value and its request agrees with the delivered event's time, but both differ from the independently identified raw receipt
- **THEN** the demo reports the mismatched query request and does not pass

#### Scenario: A capture exceeds the canonical label bound
- **WHEN** direct or staged matcher evaluation extracts a capture longer than the canonical label value limit
- **THEN** the matcher reports `too_long`, discards the failed rule's label and route, and keeps the later rule's patch
- **AND** for an over-limit capture in the simulator, the trace reports `too_long` on that action and marks none of the failed rule's actions as applied

#### Scenario: A local patch exceeds the canonical link-count bound
- **WHEN** a demo matcher rule stages a label and more links than the matched event can hold
- **THEN** the event reaches JetStream with `invalid_count`, none of the failed rule's label or links, and the other rule's expected changes
- **AND** the simulator CLI reports `invalid_count` on the same rule, marks the link that crossed the bound as failed, and reports no action in the rule as applied

#### Scenario: The simulator disagrees or fails
- **WHEN** the simulator CLI returns a non-zero exit, invalid trace, or an unexpected rule or action outcome
- **THEN** the demo reports the failed simulator case, stops its children, and exits non-zero without a pass result

### Requirement: Queue recovery evidence

The demo SHALL use protected queue RPCs to list and replay a real raw failure and a real delivery dead letter. It SHALL demonstrate and report inbox and storage backpressure and recovery without editing queue state. Retention expiry, partition cutover and Icinga2 Event Streams are not simulated by the command.

#### Scenario: Replays reach their intended destinations
- **WHEN** the demo replays a listed raw failure after a configuration correction and replays a listed delivery after its destination recovers
- **THEN** JetStream receives the corrected event from the original raw input
- **AND** the destination receives the replayed delivery with the original identity and exact payload bytes
- **AND** the demo reports both dead letters and replay outcomes without printing credentials or raw bodies
- **AND** the delivery lane has released its reservation and has no dead letter for the recovered delivery

#### Scenario: New work meets queue pressure
- **WHEN** the demo exceeds its private database's storage budget and then, in a separate phase, fills its inbox
- **THEN** new webhook work receives `503` with a positive `Retry-After` in both phases, and the protected status identifies `storage` and `inbox` pressure respectively
- **AND** after pressure clears, retrying the refused work succeeds and the accepted observations reach their expected destinations

#### Scenario: Replay is refused or does not match the listed failure
- **WHEN** the replay response refuses work, identifies a different occurrence, or the recovered event has the wrong pin or receipt
- **THEN** the demo reports the failed replay case and exits non-zero without reporting recovery

#### Scenario: Destination accepts before delivery recovery commits
- **WHEN** the replay destination responds with success but the relay has not committed delivery
- **THEN** the demo does not report recovery until the reservation is released and the scoped dead-letter listing is clear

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
- **THEN** the visitor sees sign-in, the runner uses its own admin session for the checks and queue operations, the interactive account remains a viewer, and no code or session appears in the printed instructions or logs

### Requirement: Private demo Serverpod settings

Only the demo entry point SHALL select the run's private Serverpod configuration, working directory, passwords and embedded PostgreSQL. It SHALL use no outside runtime service. Ordinary startup SHALL use normal Serverpod settings. The runner SHALL verify the exact current Serverpod attempt accepted each socket before sending HTTP bytes for readiness, assets, fixtures or RPCs, including reconnections. A replacement listener may see TCP but SHALL NOT receive HTTP.

#### Scenario: Conflicting checkout settings
- **WHEN** the checkout's development YAML or environment configures a different database, Redis or passwords
- **THEN** the demo starts with its private settings and none of those inherited destinations receives a connection

#### Scenario: Foreign web listener before bind
- **WHEN** a process claims the selected web port before the demo child binds it
- **THEN** the demo sends no credentials or fixture bodies to the foreign listener

#### Scenario: Listener changes after the ownership check
- **WHEN** another process takes the port after the listener check and before a new or replacement HTTP connection, or offers a redirect
- **THEN** the demo sends it no HTTP bytes and rejects the unowned destination

### Requirement: Ordered JetStream inspection

`natsdev consume` SHALL read retained Correlia messages using an ordered JetStream consumer. It SHALL stop at the requested count or deadline. Without a count it SHALL read one retained snapshot of the stream generation that existed at invocation. An incomplete read in either mode SHALL fail rather than claim completion.

#### Scenario: Start consuming after publication
- **WHEN** an event is stored before `natsdev consume` starts and the requested count is available
- **THEN** the command prints each retained subject and event body in stream order up to the count and exits successfully

#### Scenario: Requested count is not available
- **WHEN** the deadline expires before the requested count arrives
- **THEN** the command reports the shortfall and exits non-zero

#### Scenario: Consume without a count
- **WHEN** the command starts without a count
- **THEN** it prints the messages retained at the start without waiting for later publication, and exits successfully

#### Scenario: The captured snapshot has earlier deletions
- **WHEN** earlier deletions left interior and tail gaps before the command captured the snapshot
- **THEN** the command prints all remaining messages in order and succeeds without waiting for a missing sequence

#### Scenario: A captured message is lost or later publication arrives
- **WHEN** the retained snapshot changes while the ordered consumer reads it
- **THEN** later publications do not replace missing snapshot messages
- **AND** a missing snapshot message causes a non-zero exit instead of partial success

#### Scenario: The captured stream is recreated
- **WHEN** a nonempty count-free read captures a stream and that stream is recreated under the same name before or during ordered consumption
- **THEN** the command exits non-zero without counting replacement rows, even if they have the same sequence numbers

#### Scenario: Retained snapshot is empty
- **WHEN** the command starts without a count on an empty stream
- **THEN** it prints no rows and succeeds without waiting for later publication

#### Scenario: Output blocks past the consume deadline
- **WHEN** a caller stops draining `natsdev consume` output before all requested rows are written, including when both output pipes are full
- **THEN** the command exits non-zero at the deadline rather than waiting indefinitely or reporting success

### Requirement: Private demo broker

Setup, inspection and publishing SHALL authenticate every connection to the private broker with only that run's TLS trust root. Unexpected broker exit SHALL fail the demo. Check mode SHALL report a pass only after the broker proves that it received the intentional stop request and stopped, its guard reaps it and its log drain, and remaining owned resources stop.

#### Scenario: A replacement broker uses the same port
- **WHEN** the private broker leaves and another broker accepts connections on that address without its TLS identity
- **THEN** guarded setup and inspection fail without writing its stream or printing its messages
- **AND** an output plugin reconnect cannot publish to that broker or acknowledge delivery through it
- **AND** the demo fails and stops its owned children instead of switching brokers

#### Scenario: An alternate broker endpoint is advertised
- **WHEN** a broker advertises an address other than the configured URL
- **THEN** private-trust setup, automated and printed inspection, and publishing never dial the alternate address, even on reconnect

#### Scenario: The broker exits at a phase boundary
- **WHEN** the broker exits while the demo waits for Enter or after its final check-mode verification but before the exact broker receives the intentional stop request, even if its exit notification is delayed
- **THEN** the demo reports a failure, exits non-zero and stops its owned children without starting recoveries or reporting a check-mode pass, respectively

#### Scenario: Parent death closes the broker lease
- **WHEN** the parent dies before the broker receives the intentional stop request
- **THEN** a later run can sweep after bare EOF produces clean shutdown and reap proof, but this proof alone cannot authorize a check-mode pass

#### Scenario: The broker receipt survives without its guard's proof
- **WHEN** a later sweep finds the broker's own stop receipt but cannot verify that the exact launch guard reaped the broker and every writer
- **THEN** the sweep keeps the run and reports the missing shutdown proof

### Requirement: Managed NATS stream setup

With `--exit-on-stdin-close`, `natsdev stream` SHALL cancel setup and close its connection when its stdin reaches EOF. Without the flag it SHALL keep its one-shot behavior regardless of stdin.

#### Scenario: One-shot stream setup without a parent pipe
- **WHEN** a caller runs `natsdev stream` without the flag and with stdin closed
- **THEN** it creates the stream and exits successfully

#### Scenario: Parent closes stdin during stream setup
- **WHEN** the managed invocation receives stdin EOF before setup completes
- **THEN** it stops waiting, closes its connection and exits without reporting successful setup

#### Scenario: Managed setup completes with parent alive
- **WHEN** stream setup finishes with the parent pipe still open
- **THEN** the command reports the created stream and exits successfully

### Requirement: Demo run ownership and shutdown

Each demo SHALL own its folder, PostgreSQL and JetStream. The child launcher SHALL hold the shared run lock during folder checks and across child `exec`. Cleanup SHALL require the exclusive lock, verified identities and proof all children and PostgreSQL stopped. The lock persists.

Final bind rollback proof SHALL match the run and data directory identities, token and exact server, and prove every writer stopped. A candidate SHALL NOT allow retry, reuse or deletion.

#### Scenario: Completed run releases its resources
- **WHEN** a fresh `--check` run succeeds
- **THEN** its processes and listeners exit, its private run folder is removed, and its lock file remains
- **AND** each ready server's verified clean receipt acknowledges the intentional stop command over that attempt's stdin lease

#### Scenario: An unexpected clean server exit precedes the final stop
- **WHEN** the current server exits cleanly after verification but before receiving the intentional stop command, even if its exit notification is delayed
- **THEN** check mode fails without printing a pass, and cleanup can still sweep the proved stopped run

#### Scenario: Foreground Ctrl-C while starting or ready
- **WHEN** the terminal sends a foreground-group interrupt during startup or while the demo is ready
- **THEN** the demo stops starting work, shuts down only its owned children, waits for them and its embedded database to exit, and releases its run state

#### Scenario: An in-flight startup fails after cancellation
- **WHEN** a cancelled server attempt finishes its startup step with an error and exits nonzero after orderly shutdown
- **THEN** the demo reports the startup failure and exits nonzero rather than treating it as a normal stop

#### Scenario: Demo parent is killed
- **WHEN** the demo parent is killed while its server and JetStream are running
- **THEN** its children exit on stdin EOF without another run signalling them
- **AND** a later demo safely reclaims the stale folder without interrupting an active run or a foreign listener

#### Scenario: Demo parent dies during a build or one-shot command
- **WHEN** the demo parent dies while a build or CLI helper is running
- **THEN** the launcher stops and reaps only its own commands and descendants
- **AND** a later sweep preserves the run if any started writer's stop remains unproven

#### Scenario: A descendant exits before escalation
- **WHEN** an owned helper descendant exits between discovery and escalation
- **THEN** the guard reaps its own child without risking a signal to a reused process ID
- **AND** the demo keeps the run if it cannot prove the writer stopped

#### Scenario: Sweeping races with a live postmaster or delayed child
- **WHEN** a sweep sees a live postmaster after the run lock is released, or an earlier launch reaches the lock after its folder was swept
- **THEN** the sweep preserves the live cluster and the delayed launch refuses to enter the removed or retired folder

#### Scenario: Launch started without shutdown proof
- **WHEN** a started server is killed before PostgreSQL publishes its PID, or exits without a clean shutdown receipt or verified bind rollback
- **THEN** cleanup preserves and reports the run and refuses to reuse its cluster

#### Scenario: Pre-ready bind rollback permits retry
- **WHEN** pinned Serverpod rethrows only the cached bind error for the selected port and the run verifies the attempt, writers, and witnessed postmaster and socket have stopped
- **THEN** check mode records final rollback proof before starting any replacement in that root
- **AND** the foreign listener receives no HTTP bytes

#### Scenario: A bind rollback cannot be proved
- **WHEN** a pre-ready bind failure has another error, incomplete observation, stale proof, an unwitnessed, reused or still-live database process, missing or remaining socket evidence, or an extra writer; the parent dies after the candidate; or the failure occurs after readiness
- **THEN** the demo keeps the root, never starts a replacement there, and reports the failure
- **AND** a later sweep preserves a root with only a candidate, even if its processes have since stopped

#### Scenario: An adopted writer is reaped after the failed server
- **WHEN** the guard adopts and reaps a descendant that outlives the exact pre-ready failed server
- **THEN** that reap does not make the bind rollback eligible for retry, reuse or sweeping

#### Scenario: Run path or lock is substituted
- **WHEN** the run folder, lock file or database directory no longer matches the checked identity during cleanup
- **THEN** cleanup leaves unverified data untouched and reports the unsafe path

#### Scenario: Sweep is interrupted after retirement
- **WHEN** a sweep is interrupted after retirement or during recursive removal
- **THEN** the folder still counts toward the retained limit
- **AND** a later sweep resumes only if the held lock and remaining folder identities match the recorded proof

### Requirement: Bounded demo resource use

The demo SHALL admit at most two active runs and retain at most eight run folders per checkout. It SHALL bound private JetStream storage and diagnostics, and SHALL report exhausted capacity without reclaiming an active or unproven run.

#### Scenario: A second check runs independently
- **WHEN** there is capacity and two `--check` runs overlap
- **THEN** each uses its own cluster, listeners, bundle and JetStream and neither stops or changes the other

#### Scenario: The active or retained limit is reached
- **WHEN** another invocation cannot free capacity without reclaiming an active or unproven run
- **THEN** it refuses before creating another run folder or starting a server and reports the exhausted limit

#### Scenario: An active lock entry is replaced
- **WHEN** a run's lock or writer state cannot be proved
- **THEN** the demo keeps the folder and counts it toward the active limit
- **AND** a verified retired folder awaiting deletion counts only toward the retained limit

### Requirement: Gate the evaluation image on Linux

`Linux verification` SHALL require the production bundle to build on Linux without registry publication. CI SHALL run the shipped bundle on both supported x86-64 Docker Engine and Compose pairs and verify standalone startup, webhook-to-console delivery, network isolation, credentials, restart and recreation. No Docker container, network or volume from another installation SHALL be used or removed by these checks.

#### Scenario: PK16 Every supported pair verifies the built bundle
- **WHEN** a pull request or a push to `main` runs Linux verification
- **THEN** each supported pair records its actual versions and passes the shipped-bundle checks, including a real Alertmanager, a real signed-in browser, a separate network peer and an isolated PostgreSQL 16 container

#### Scenario: PK17 A missing or failed evaluation check blocks Linux verification
- **WHEN** a required bundle build or check fails, is cancelled or skipped, or records no passing check on a supported version pair
- **THEN** `Linux verification` fails and names the failed or missing prerequisite

### Requirement: Demo plugin directory trust

The enrichment demo SHALL keep the plugins it builds inside its own run directory. Before it reserves
a run or sweeps earlier runs, it SHALL check that every existing directory from `/` through the
checkout and the demo catalog is owned by root or the developer's user and not writable by group or
others, and stop naming the first unsafe directory, changing nothing.

#### Scenario: Group-writable runtime directory beside a retained run
- **WHEN** `.serverpod` is group-writable and the catalog holds a retained earlier run
- **THEN** the demo stops naming `.serverpod` and saying to remove its group and other write bits, and the catalog, its locks and the retained run are unchanged

#### Scenario: Demo plugins removed with their run
- **WHEN** a demo run completes, or a killed run is later swept
- **THEN** the plugins it built are removed with its run directory

### Requirement: Native Linux image proof
The packaging check SHALL build the same source archive outside Git on native Linux x86-64 and arm64. Each run SHALL use only its own isolated services, private files and volumes. `Linux verification` SHALL require both native results, the source build and both supported x86-64 Engine/Compose checks. No CI download, registry or shared build cache SHALL offer a compiled Correlia server.

#### Scenario: LI9 Prove sign-in and delivery on both CPUs
- **WHEN** both native jobs verify and unpack the same archive with their own PostgreSQL 16, JetStream and private demo inbox
- **THEN** each job serves the console, rejects a wrong code, accepts a mailed code backed by an Argon2id hash, reads the signed-in person and proves delivery of the matching alert through the installed output
- **AND** each job checks both compiled bind choices, publishes only the two loopback ports for the Compose launch and none for the local launch, and neither uses a host database or broker, uploads runtime secrets or leaves its test resources behind on normal completion

#### Scenario: LI10 An incomplete proof blocks the gate
- **WHEN** either required native job fails, skips, is cancelled while the gate is active or supplies no successful verification output
- **THEN** the gate names the missing or failed prerequisite and cannot report success even if both supported Docker pairs passed

#### Scenario: SR13 Share source only
- **WHEN** packaging jobs exchange files on a public pull request, push or manual run
- **THEN** the only packaging download contains source and its checksum, and neither a runner filesystem nor Docker build output is exported for reuse by another job

### Requirement: End-to-end tier in two CI jobs
CI SHALL run the end-to-end tier as two parallel jobs. Together they SHALL run every test of the tier exactly once. `Linux verification` SHALL succeed only if both jobs succeeded and each one recorded at least one passing, non-skipped test case. A failure in one job SHALL NOT cancel the other.

#### Scenario: Both halves pass
- **WHEN** both end-to-end jobs succeed and each records a passing test case, and every other required job passes
- **THEN** the `Linux verification` check concludes `success`

#### Scenario: One half has no proof
- **WHEN** one end-to-end job fails, is cancelled, is skipped or records no passing test case, whatever the other one reports
- **THEN** the `Linux verification` check concludes `failure` and its log names the end-to-end half or halves without proof

#### Scenario: Every test runs once
- **WHEN** the test names recorded by the two jobs of one run are compared with the names of an unsharded run over the same test sources
- **THEN** no name appears in both jobs, and the two lists together equal the unsharded list

#### Scenario: One half fails early
- **WHEN** one end-to-end job fails while the other is still running
- **THEN** the other job runs to its end and reports its own result

### Requirement: Hosted systemd proof
`Linux verification` SHALL require the native folder from the checked source to run under the host service manager on Ubuntu 24.04 x86-64 and arm64. Keep the existing image and Compose proofs. Each job MUST use only its own dependencies and private files. No job may export a compiled server to another job or run systemd in a container.

#### Scenario: SD13 Two host runs
- **WHEN** both hosted jobs build and install from the extracted archive
- **THEN** each reports a separate successful systemd result only after startup, local socket and restriction checks, mailed sign-in, delivery, stop and restart pass on its own CPU

#### Scenario: SD14 Missing host proof
- **WHEN** either host proof fails, skips, is cancelled or lacks a successful receipt
- **THEN** the gate names the missing or failed proof and fails even if the image and Compose proofs passed

### Requirement: Real Chrome demo waits

Both Real Chrome tests SHALL wait for observations. Only hang guards SHALL time their waits, server starts, HTTP calls, builds, broker, stream setup, sign-in and evidence stages. Failures SHALL name the pending observation and show demo output so far without credentials. Normal demo limits SHALL stay unchanged. Limits tracked in #154 are exempt: helpers, stops, reaping, private SQL, instant queries, simulator HTTP, JetStream reads, catalog locks and sweeps.

#### Scenario: Slow work completes
- **WHEN** readiness or the viewer prompt arrives after the old cutoff while the test and demo are still waiting
- **THEN** the test proceeds on that event and still checks the successful API and live clearing, or all four rows and their recovery, respectively

#### Scenario: Progress stops
- **WHEN** the test guard fires before the demo reports a command failure
- **THEN** the failure names the missing observation and shows progress and diagnostics already received, even if the command is unknown

#### Scenario: The demo fails first
- **WHEN** the demo reports an error or exits unexpectedly while the test waits for output or drives Chrome
- **THEN** the test fails on the error or exit status without waiting for the guard, even for an unexpected zero exit
- **AND** the requested final interrupt succeeds only with a clean exit and removal of the viewer code

#### Scenario: The demo exhausts its own budget
- **WHEN** the viewer driver starts the demo with no time left for the first build
- **THEN** the demo names `build-nats` and its expired deadline on stderr and exits with status 1
