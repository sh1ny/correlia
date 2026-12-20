# process-roles

## MODIFIED Requirements

### Requirement: Subsystems per role
Each subsystem SHALL declare the roles it runs in, and the server SHALL start exactly the subsystems of its
role. The console and HTTP ingress subsystems run in `api` and `all`; background subsystems run in `worker`
and `all`. One `api` or `all` process of an installation SHALL serve the web port, with the console's assets
and the webhook routes; a further `api` process SHALL run with its web server off, SHALL keep the same `allowedOrigins` and SHALL
serve only RPCs,
streams and the health endpoints on its API port, starting the access subsystem but binding no web listener
and serving no console asset or webhook route.

#### Scenario: api role
- **WHEN** the server starts in role `api` with its web server on
- **THEN** the console and the webhook routes are served and no background subsystem is started

#### Scenario: an api process without the web server
- **WHEN** an installation's web-serving api process runs, a second api process with its web server off joins it on the same database, a person signs in through the first, and a webhook sender posts alerts to the first while the person calls RPCs and opens a stream on the second
- **THEN** the second binds no web listener, skips the web-port check and becomes ready; it serves the person's authenticated RPCs and stream with the session made through the first, and a request for the console or a webhook route on its API port gets 404; the webhooks posted to the first are ingested as before, and no background subsystem starts in either process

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
them on shutdown. On an api or all process, `/startupz` and `/readyz` SHALL also report 503 while the process
has no valid verdict that its service key and console origin match the key check, and until the setup predicate of its state holds: after a start, or after a setup whose commit outcome is unknown, a setup commit it saw, made while it held the bootstrap lock and the first-admin guard, whether or not an admin exists; after a completed setup, when a key read shows a new rotation, nothing more if an admin exists, and otherwise a setup commit it saw for that rotation or a live token of it; `/startupz` SHALL name the check it waits for (`access_key` or `first_admin_setup`). An api or all process that serves the console's web port SHALL also report 503 on both while its bound web port differs from its `allowedOrigins` port, naming `console_origin_port`; that check comes first, before the key check and setup, and while it fails the process writes no key-check or first-admin row and runs no setup. Webhook admission and
background work SHALL NOT depend on either, and `/livez` SHALL NOT change.

#### Scenario: Healthy server
- **WHEN** a server in any role has finished starting, its database is reachable and below its storage watermark, and, on an api or all process, its service key and console origin match the key check and the setup predicate of its state holds
- **THEN** `/livez`, `/readyz` and `/startupz` each answer 200; the same server with its storage at the watermark answers 200 on `/livez` and `/startupz` and reports pressure on `/readyz`, as before this change

#### Scenario: Subsystem still starting
- **WHEN** a subsystem of the role has not finished starting; and in a second run, on an api process with no admin, every subsystem has started while a test holds the bootstrap lock, so the first-admin setup still waits
- **THEN** `/startupz` answers 503 while the subsystem starts, and on a worker it answers 200 once that subsystem has started; on an api or all process it answers 200 only once every subsystem has started and the key, origin and setup checks also hold; in the second run `/startupz` and `/readyz` answer 503 naming `first_admin_setup` after the subsystems have started, and 200 once the lock is released and setup commits

#### Scenario: A moved web listener keeps the process unready
- **WHEN** an api process that serves the console's web port, with a matching key, a recorded origin of `http://localhost:8082` and a completed setup in an earlier run, restarts while another process holds port 8082, so its web listener binds another port; and in a second run the same happens on an empty migrated database
- **THEN** `/startupz` and `/readyz` answer 503 naming `console_origin_port`, `/livez` answers 200, every RPC and stream method is refused, authenticated webhook ingestion and background work go on as before, and in the second run an independent connection finds no key-check row and no first-admin row

#### Scenario: Database unreachable
- **WHEN** the server's database stops accepting connections after startup
- **THEN** `/readyz` answers 503 while `/livez` still answers 200

#### Scenario: PR1 a key mismatch on a running process
- **WHEN** an admin exists, and an api process with a reachable database, beside a worker process on the same database, finds that its service key no longer matches the key check, and an authenticated webhook and an incident machine call then reach the api process, and the key check is later set back to the process's key without a restart
- **THEN** while the key differs, `/startupz` and `/readyz` answer 503, `/startupz` names `access_key`, `/livez` answers 200, the api process accepts the webhook and the worker processes it into its incident, and the machine call answers `operator_access_denied`; after the key matches again, the health endpoints answer 200 within 12 seconds of the change by the process clock and the machine call succeeds, with no restart; that 12-second bound is the key verdict's, and while no admin exists readiness also waits for setup (PR3)

#### Scenario: PR3c the setup lock allowance covers both waits
- **WHEN** an api process's setup finds the bootstrap lock held on an independent connection for 1.5 seconds and then the first-admin row held on another for 1.25 seconds; in a control run the two holds are 1.0 and 0.75 seconds
- **THEN** in the first run the guard wait is limited to the 0.5 seconds left of the 2-second allowance, setup rolls back, `/startupz` names `first_admin_setup`, and the next attempt runs after the next matching read; in the control run setup gets both locks within the allowance and commits

#### Scenario: PR3 setup waits for the first-admin guard
- **WHEN** an api process's key first matches while a test holds the first-admin row locked on an independent connection, and the test releases the lock 25 seconds later
- **THEN** while the lock is held, `/startupz` answers 503 naming `first_admin_setup`, people's calls answer HTTP 503, and each setup attempt gives up after 2 seconds of waiting and runs again after the next matching read; after the release the process becomes ready by the end of its first setup attempt that starts after the release, with no restart

#### Scenario: PR3b a running process after a reset while the guard is held
- **WHEN** no admin exists and an api process is ready; a flagged reset with the process's own key commits; then, before the process's next key read, a test takes the first-admin row lock on an independent connection, and only then advances the process's injected clock to that read; the lock is released 25 seconds later; and in a second run the reset is plain
- **THEN** in the first run the process reports not ready naming `first_admin_setup` after that read, each setup attempt gives up after 2 seconds while the lock is held, and after the release it becomes ready by the end of its first setup attempt that starts after the release, printing a new token; in the second run it stays ready throughout, takes no guard, and writes and prints no token

#### Scenario: PR2 stopping a process that waits on its key
- **WHEN** an api process waiting on a mismatched key receives SIGTERM
- **THEN** it shuts down as a ready process would, and its log holds no value of the secret

#### Scenario: PR4 two setups compete
- **WHEN** two never-ready api processes on one database read a matching key while no admin exists, a test hook makes the first's setup statement, after it takes the bootstrap lock and the guard, run a server-side sleep inside its statement limit, so the holder stays active rather than idle; the test observes in `pg_locks` the second's backend waiting on the bootstrap advisory lock by its fixed key, and lets the first finish only after an independent connection shows the second's transaction has ended; the injected process clock drives only the 10-second tick
- **THEN** the second's wait for the bootstrap lock ends by its setup lock allowance of 2 seconds, which the error class shows, and an independent connection shows the second's transaction ended (its backend idle outside a transaction or gone) and holding no lock before the first commits; it gives up and reports not ready naming `first_admin_setup`; the first commits and reports ready; the second runs setup again under the guard after its next matching read, without the live-token shortcut, commits a newer token, and reports ready; an independent connection reads the stored digest, generation and writer id and finds the digest equal to the unkeyed SHA-256 of the 32 bytes the test decodes from the canonical token the second wrote to its injected output sink, a generation above the first's and the second's writer id; only the second's token works
