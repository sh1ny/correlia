# workspace-tooling

## MODIFIED Requirements

### Requirement: Local passwords on a fresh clone
The development and test database passwords and service secrets SHALL be created per clone and never committed. A task that
needs them SHALL create them when the passwords file is missing, SHALL never overwrite an existing file, and
SHALL fail with a message naming the file and the missing section or key when the file lacks a needed section, or
a section lacks its `database` or `serviceSecret` key. The message SHALL never print a value. A new file SHALL be
readable and writable by its owner only from the moment it exists: it SHALL be written in full to a private
temporary file in the same directory and published only if no passwords file exists, never replacing one, so an
interrupted setup leaves no file or a whole one, and of two setups running at once exactly one file is published.

#### Scenario: Fresh clone
- **WHEN** `mise run test -- --tags db` runs in a fresh clone with no passwords file
- **THEN** a passwords file with development and test sections, each holding `database` and `serviceSecret`, is
  created, the db tests pass, and `git status` does not list the passwords file

#### Scenario: WT4 an interrupted or competing setup
- **WHEN** setup is stopped after it has written part of a new file, and in a second run two setups start at once on a clone with no passwords file
- **THEN** the first run leaves no passwords file and no readable partial copy, and the next setup creates a whole one; in the second run exactly one complete file is published, the other setup keeps it unchanged and exits 0, and at no point is either the published file or a temporary file readable by group or others

#### Scenario: Existing file without a test section
- **WHEN** the passwords file exists with no `test` section and a db test run starts
- **THEN** the task exits non-zero with a message naming the passwords file and the `test` section, and the
  file is unchanged

#### Scenario: Existing file without a test service secret
- **WHEN** the passwords file has a `test` section with only `database`, as setup wrote it before this change, and a db test run starts
- **THEN** the task exits non-zero with a message naming the passwords file, the `test` section and the
  `serviceSecret` key, prints no value, and the file is unchanged

### Requirement: Child server startup survives a lost port
When a child exits during startup because a port the harness picked for it is already in use, the harness
SHALL start it again, at most a fixed small number of attempts, within the one readiness
deadline: on freshly picked ports before the installation's console origin is recorded, and afterwards on fresh API and Insights ports with the same web port, failing with the bind evidence if the web port itself is lost. A second api child of one installation SHALL run with its web server off. The harness SHALL recognise that case only by the server's fixed bind line,
`listener bind failed: <api|web|insights> port <n> address_in_use`. Any other startup failure, including a bind line
with another reason, SHALL fail at once with the child's output. A retry SHALL keep the same database, cluster root
and environment.

#### Scenario: Port taken between pick and bind
- **WHEN** another process binds a child's pre-picked API or web port before the child does
- **THEN** the child logs the bind line with `address_in_use`, is started again on fresh ports, and the test proceeds against the new ports

#### Scenario: Ports lost after the origin is recorded
- **WHEN** a child of an installation whose key-check row already records `http://localhost:<w>` loses its API port to another process, and in a second run loses web port `<w>`, and in a third run a second api child joins the installation with its web server off while the first serves `<w>`
- **THEN** in the first run the retry keeps web port `<w>`, changes only the API and Insights ports, and becomes ready with the recorded origin unchanged; in the second the test fails with the bind evidence, no other web port is tried and no reset runs; in the third both children become ready, the second binds no web listener and skips the web-port check, and a session made through the first is served by the second

#### Scenario: Port lost on every attempt
- **WHEN** every attempt fails because a port is already in use
- **THEN** the test fails after the last attempt with an error naming the attempts and the last child's output

#### Scenario: Startup fails for another reason
- **WHEN** a child exits during startup for any reason other than a port already in use, such as a migration or
  configuration error, or a bind line with `permission_denied`
- **THEN** the test fails on the first attempt with the child's output, and no second child is started

### Requirement: Interactive console check

The demo SHALL print the console URL, how to sign in through its mail sink at `http://127.0.0.1:<port>` and `http://[::1]:<port>`, and a retained-message inspection command. It SHALL hold firing alerts until Enter, send the recoveries, and keep the console available until Ctrl-C. The runbook SHALL document both manual checks. In development only, `CORRELIA_DEMO_CONSOLE_DIR` SHALL select a console directory instead of the default bundle; the demo SHALL leave the checkout's bundle unchanged. The web-serving process SHALL answer `/assets/assets/config.json` itself with the console origin's host and its bound API port; the demo SHALL verify that response and SHALL NOT write its own copy.

#### Scenario: Firing rows clear without a reload
- **WHEN** the owner opens the printed console URL, signs in with a code read from the sink at a printed address, verifies the expected firing rows and presses Enter in the demo
- **THEN** the owner confirms the expected firing rows disappear from the same console page without a reload
- **AND** the separate headless CI test does not substitute for either manual check

#### Scenario: Windows forwards the WSL demo through IPv6 loopback
- **WHEN** a Windows browser opens the demo console hosted in WSL and the WSL relay serves `localhost` through IPv6 loopback, and the person reads the sign-in code from the sink at the printed `http://[::1]:<port>` address
- **THEN** the printed console URL and the API URL in the served `/assets/assets/config.json` use `localhost` and the current web and API ports, respectively
- **AND** the person signs in with that code, and the app can load its snapshot and receive live updates after the recoveries on the same page
- **AND** the browser sends the console cookie to neither sink address
- **AND** the demo's own HTTP and RPC requests still verify the accepted socket for the exact run attempt

#### Scenario: A check-mode port is stolen
- **WHEN** a foreign listener claims an API port selected for `--check` before the child can bind it
- **THEN** the demo proceeds against the successful retry and verifies that the served `/assets/assets/config.json` points to that child's API, not the foreign listener
- **AND** a separate headless browser CI test proves that the actual built app calls the successful child's API; the demo command and `--check` do not require a browser
- **AND** readiness sends no HTTP bytes to the foreign listener, even if it can answer `/startupz`
- **AND** a retry on the same root starts only after the failed attempt has a clean stop receipt or separately verified bind-rollback proof

#### Scenario: Served asset does not identify the owned API
- **WHEN** the console serves a missing, invalid or mismatched `/assets/assets/config.json`
- **THEN** the demo stops and exits non-zero without offering a console URL

#### Scenario: An interactive fixed port is occupied
- **WHEN** another process holds a fixed port required by the interactive demo
- **THEN** the demo reports the collision without retrying on a different port, leaves the foreign listener alone, and exits non-zero

#### Scenario: Serve a run-owned console in development only
- **WHEN** a server starts with `CORRELIA_DEMO_CONSOLE_DIR` set
- **THEN** development serves that directory, other run modes ignore it, and the served `/assets/assets/config.json` is the server's own answer, not a file in that directory
- **AND** the demo leaves the checkout's bundle unchanged

## ADDED Requirements

### Requirement: The demo signs in like a person

The private demo SHALL wait for `/startupz` and read no list before it has a session. It SHALL claim its first admin through the token command and its own mail sink, and SHALL send that cookie, with the listed `Origin`, only on connections it verified. Dead-letter calls keep the machine credential, the simulator its local rule. `--check` SHALL need no browser; the headless test SHALL sign in on the sign-in page. A run SHALL keep one console origin and web port in every phase and retry.

#### Scenario: WT1 the demo's reads need its session
- **WHEN** the demo runs with `--check` through its storage-pressure, inbox, resume and replay phases, and in a second run an injected port picker makes the resume phase's first attempt lose its api port after the first admin was claimed
- **THEN** readiness passes on `/startupz` during the storage-pressure phase, the live check reads the alert list as the run's admin, the same read without the session gets HTTP 401, and the dead-letter steps succeed with the machine credential; every phase and the retry serve the console on the first phase's web port with the same configured origin, the key-check row's origin never changes, no origin reset runs, and the session claimed in the first phase reads the alert list in every later phase

#### Scenario: WT1b the headless browser test signs in
- **WHEN** the separate headless CI test opens the built console against the demo's server
- **THEN** it signs in on the sign-in page with a code from the run's mail sink, sees the alert list, and sees the console's wake-up stream opened with the signed-in session's handle as its argument; `--check` started no browser and opened no stream

#### Scenario: WT2 the interactive demo tells the owner how to sign in
- **WHEN** the interactive demo starts
- **THEN** it prints the console URL on `localhost`, the sink's page on `127.0.0.1` and on `[::1]`, both served by the one run-owned sink, and how to sign in, and no token, code or session secret appears in its output or its log files

#### Scenario: WT2b the demo sink and cookies of other hosts
- **WHEN** a browser signed in to the interactive demo navigates directly to the sink at its printed `127.0.0.1` address and then makes the sink page's own requests, does the same at its printed `[::1]` address, does the same as `localhost`, and in a second run also holds a bundle session cookie for `127.0.0.1`; and a separate local client with no cookie reads the sink's mail
- **THEN** by the request headers the browser sends, judged separately for the top-level navigation typed into the address bar and for the same-site requests the sink page then makes, neither the navigation nor the following requests to either printed address carry the demo cookie, those to `localhost` carry it, and in the second run those to `127.0.0.1` carry the bundle cookie while those to `[::1]` and to `localhost` do not; no page script can read either cookie's value, though a script on the console origin could still act as the signed-in person; the separate client reads the mail; and the docs give only the printed addresses and say the sink trusts every local caller

#### Scenario: WT1c the demo loses its web port after the first admin
- **WHEN** a `--check` run has claimed its first admin in the first phase, and before the resume phase starts a foreign process binds the run's web port
- **THEN** the resume phase fails with the bind evidence and the demo exits with a non-zero status without reporting success; it picks no other web port, writes no other origin into any config, runs no reset, sends the foreign listener no HTTP bytes, so no token, code or cookie reaches it, and the key-check row's origin is unchanged

#### Scenario: WT3 a foreign listener gets no cookie
- **WHEN** in separate `--check` runs, a foreign listener replaces the owned API listener after the ownership check and before each of the demo's authenticated steps: the first-admin code request, the code submission, and the first authenticated read; and in a further run the owned connection drops before the authenticated read so the demo reconnects while the foreign listener holds the port
- **THEN** the demo checks each new connection with the existing ownership machinery, sends the foreign listener no HTTP bytes, so no token, address, code or cookie reaches it, and exits with a non-zero status without reporting success; the run's own server and mail sink record no request from the step that was refused
