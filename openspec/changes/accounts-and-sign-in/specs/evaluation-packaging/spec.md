# evaluation-packaging

## MODIFIED Requirements

### Requirement: Keep network access local

The setup SHALL serve API at `http://127.0.0.1:18080`, web at `http://127.0.0.1:18082` and the mail catcher's inbox at `http://localhost:18025` through a relay listener on `127.0.0.1:18025`, from successful startup until shutdown. The console SHALL need a sign-in. No separate network peer SHALL reach a Correlia or mail catcher listener via any host or container address. Insights SHALL NOT start. PostgreSQL, NATS and the catcher's SMTP port SHALL NOT have host listeners. Correlia SHALL NOT have a network path to external sources, enrichment services, brokers or mail servers.

#### Scenario: PK3 Console reads and streams work from the host
- **WHEN** a browser on the Docker host opens `http://127.0.0.1:18082/incidents`, creates the first admin with the token from the first-admin token command and the code from the mail catcher
- **THEN** it completes a snapshot and opens the wake-up stream without a console access exception, and before sign-in it read no list

#### Scenario: PK4 A separate peer cannot dial the stack
- **WHEN** a separate network peer can reach a control listener on the Docker host and tries the host's non-loopback addresses and all assigned Correlia and mail catcher container addresses
- **THEN** it cannot complete a TCP connection to API, web, Insights, PostgreSQL, NATS or the mail catcher on the relevant ports; an HTTP error after connect is a failure of isolation
- **AND** if Correlia has no non-loopback address, the check proves that no such address, network attachment or Docker port publication exists instead of silently omitting the direct-address case

#### Scenario: PK5 Native and container console policy stays strict
- **WHEN** a read or a stream has a refused origin or no session, or a client dials a native run through a non-loopback address of its host
- **THEN** the console refuses the read or stream and returns no alert or incident data, the dial is refused at the TCP level, and a forwarded loopback address does not change the result

#### Scenario: PK18 Internal output works without an outbound path
- **WHEN** the stack is running and a reachable control service outside its private network is available by IP and by DNS
- **THEN** Correlia can reach the bundled PostgreSQL, NATS and mail catcher over its private network, but cannot resolve or dial the external service, and an external pull, enrichment query, NATS destination or mail server cannot contact its server

#### Scenario: PK20 An occupied port prevents the local relay from starting
- **WHEN** a different local process holds any of the three loopback ports before startup
- **THEN** startup identifies that port, does not move to a new address or port, and no Correlia or catcher host listener remains open
- **AND** the process that owns the occupied port is left alone

### Requirement: Accept only private runtime credentials

One setup command SHALL create private passwords, a webhook credential, a storage key and the mail catcher's inbox password, and supply an editable sample source and rule. It SHALL print `http://127.0.0.1:18082` but no secret. No generated value SHALL reach the build context, image, history, Compose arguments or logs. Startup SHALL refuse missing, invalid or sample credentials, including the inbox password and a service secret shorter than 32 characters, before initializing PostgreSQL. Restart SHALL preserve the files and key.

#### Scenario: PK8 First use and restart keep private credentials
- **WHEN** a fresh install prepares its runtime files and then stops and starts again with its data
- **THEN** the setup command reports the IPv4 console URL, creates private non-sample values without printing them, and a repeated setup or restart leaves the files unchanged and can still authenticate as the configured source and open the same stored secrets

#### Scenario: PK9 Missing or invalid credentials fail closed
- **WHEN** the passwords file, the inbox password or a required secret is missing, malformed, still contains a sample value or disagrees with the corresponding database password file
- **THEN** startup fails with a remedy that identifies the file or field, reveals no value, does not bring up Correlia and does not initialize PostgreSQL with the rejected credential; a missing inbox password file stops the start at Compose's mount check, which names the file, before any container starts

#### Scenario: PK10 Known runtime values do not leave private files
- **WHEN** the test supplies unique credential values, builds and saves the image, and exercises successful and failed starts
- **THEN** the values are absent from the transferred build context, image config and layer bytes, image build history, container arguments and the resulting logs

#### Scenario: PK21 Interrupted setup leaves no usable partial credentials
- **WHEN** setup is interrupted before it installs the complete private file set
- **THEN** startup does not accept a partial set, and rerunning setup either completes a fresh install or diagnoses the files the operator must restore without overwriting existing credentials

### Requirement: Keep the install identity stable

The provided Compose project SHALL have a fixed name and reuse its volumes across bundle upgrades in the same folder. Setup SHALL NOT create new credentials if either data volume already exists and the original files are missing, except the inbox password, which no volume depends on. It SHALL identify the missing inputs without altering the volumes.

#### Scenario: PK28 Replacing bundle artifacts preserves an existing installation
- **WHEN** an operator replaces only the bundle's shipped files in its existing folder
- **THEN** Compose uses the same project identity, PostgreSQL and NATS volumes, ingest config and private files, and setup adds only a missing inbox password

#### Scenario: PK29 Existing data cannot silently acquire new credentials
- **WHEN** the fixed project already has a PostgreSQL or JetStream data volume and setup is run without its matching private files
- **THEN** setup fails, leaves both volumes and files unchanged, and directs the operator to recover the existing configuration and key; a missing inbox password alone does not make it fail

## ADDED Requirements

### Requirement: Sign-in codes reach a local mail catcher

The bundle SHALL run a pinned Mailpit mail catcher that shares Correlia's private network namespace, so Correlia sends to it on loopback. Its inbox SHALL be readable only from the Docker host's loopback and only with a password kept in the bundle's private files. Its stored mail SHALL be lost when the stack stops, and no mail SHALL leave the machine. The docs SHALL say the evaluation host is for one person, because any local program that receives the cookie can replay it.

#### Scenario: PK32 the first admin's code arrives in the catcher
- **WHEN** an operator starts the bundle, gets a first-admin token with the first-admin token command and asks for a code
- **THEN** the code appears in the catcher's inbox at `http://localhost:18025` after signing in with the password from the private files, and the catcher has no route to deliver it anywhere else
- **AND** after the operator signs in to the console at `127.0.0.1` and opens the inbox again at `http://localhost:18025` in the same browser by typing the address into the address bar, by the request headers the browser sends, judged separately for that top-level navigation and for the inbox page's own same-site requests, neither carries a cookie of this bundle
- **AND** a browser that also holds a native install's `localhost` session sends that cookie to the inbox, which still shows nothing without its password, and opening the inbox as `http://127.0.0.1:18025` sends this bundle's cookie, an address the docs never give

#### Scenario: PK33 the inbox needs its password
- **WHEN** a request reaches the inbox at `http://localhost:18025` without the password or with a wrong one, including one from a separate local client with no cookie
- **THEN** it gets no mail and no message list

#### Scenario: PK34b the inbox is healthy without its password
- **WHEN** the bundle starts cold with the inbox password set, in a second run the catcher fails to start, and in a third the catcher is stopped after the rest is healthy and then restarted
- **THEN** in the first run every service becomes healthy, the catcher's health check reads no mail, and the relays' health checks cover only the API and web routes and hold no inbox password; in the second, Correlia and both relays become healthy and the start fails naming the catcher; in the third, the relays stay healthy while the catcher is down, and the inbox answers again on the next request without restarting another service

#### Scenario: PK34 the catcher is not running
- **WHEN** the catcher container is stopped and a person asks for a code
- **THEN** the sign-in page gives the usual answer, Correlia logs a send failure without the code or address, and once the catcher is back the person can ask again within the sign-in limits

### Requirement: The bundle keeps sign-in secrets out of its logs

The bundle SHALL turn off printing the first-admin token at start, and its docs SHALL get the token through the first-admin token command run in the Correlia container, whose output does not enter the container log. The inbox password SHALL be generated with the other private files and SHALL never be printed by setup or start.

#### Scenario: PK35 no sign-in secret in the container logs
- **WHEN** the test starts the bundle with no admin, runs the first-admin token command, creates the first admin and reads every container's log
- **THEN** no log holds the token, the inbox password, a code or a session secret

#### Scenario: PK35b a failed start keeps private inputs out of the logs
- **WHEN** the bundle starts with an inbox password file that is unreadable, and in a second run with the catcher's password file missing
- **THEN** the first start fails in its preflight, naming the file and setup as the remedy; the second stops at Compose's mount check, naming the missing file, before any container starts; in neither run does a PostgreSQL, Correlia, relay or catcher container start, and no container log holds a private value

#### Scenario: PK35c a service secret that does not match the key check
- **WHEN** the bundle starts cold with a service secret that differs from the database's recorded key check, and in a second run a running, healthy stack's key check is replaced by the flagged reset run with another secret in a one-off container
- **THEN** in the first run Correlia never becomes healthy, neither relay starts, the host's published ports accept no connection, `docker compose up --wait` fails naming Correlia, and Correlia's log names the key check; in the second the relays keep running and a person's call from the host answers HTTP 503 within 12 seconds of the reset; in both no container log holds a private value

### Requirement: Existing installs gain the inbox password

Only setup SHALL write the inbox password. No data volume depends on it, so setup SHALL add a missing one to any install, under its lock, through a temporary file and a rename, without changing another file or volume. Start SHALL NOT write it. An unreadable inbox password SHALL make start fail in its preflight, before Correlia starts, naming setup as the remedy; a missing one SHALL stop the start at Compose's mount check, naming the file, before any container starts, and the bundle docs SHALL name setup as the remedy for that message. The code key SHALL come from the existing service secret, so the passwords file keeps its format.

#### Scenario: PK36 upgrading an install made before this change
- **WHEN** an install made by the previous bundle, with its data volumes and private files, gets this bundle's files, runs setup and starts
- **THEN** setup adds the inbox password, leaves the passwords file, webhook credential, storage key and volumes unchanged, startup accepts the old passwords file, and the first admin can be created

#### Scenario: PK36b start before setup, interruption and races
- **WHEN** the upgraded install starts before setup runs, setup is killed before and after its rename, two setups run at once, and the inbox password file is later deleted
- **THEN** the early start stops before any container starts, naming the missing inbox password file, and changes nothing, every interrupted run leaves either no inbox password or a whole one, exactly one value is written by the two setups, and a later setup adds a new one while every other file and volume stays as it was

#### Scenario: PK36c another credential is missing too
- **WHEN** an existing install with data volumes lacks both its inbox password and its database password file, and setup runs
- **THEN** setup refuses as PK29 says, names the database password file, and writes no inbox password

### Requirement: A restored database starts without sessions

The restore instructions SHALL name three cases: a rollback to an older bundle follows the existing steps; a backup from before the people tables starts normally; a backup made with this bundle starts only PostgreSQL, runs `/install/reset-sessions` in a one-off container, and starts the rest only if it exits 0. They SHALL say that people and roles come back as at the backup, and name the follow-up restore change.

#### Scenario: PK37 a restore does not revive ended sessions
- **WHEN** a backup taken after the first admin holds a session that was later signed out and a pending sign-in code, and the operator restores it with the restore instructions
- **THEN** the reset container stages the private inputs into its own tmpfs, runs no upgrade check, no migration and no server, and needs neither NATS nor stream setup; no other Correlia process runs before it exits 0; that session's cookie and every other restored session are refused as signed out once the stack is back, the code is refused, and the restored people can sign in with new codes

#### Scenario: PK37d a backup from before the first admin
- **WHEN** a backup taken before the first admin holds a pending first-admin claim, and the operator restores it
- **THEN** the claim's code is refused once the stack is back, and a token from the first-admin token command creates the first admin

#### Scenario: PK37e a backup from before the people tables
- **WHEN** a backup taken before this change is restored onto this bundle with the restore instructions
- **THEN** the stack starts normally, its migrations add the people tables, no reset runs, and a first-admin token creates the first admin

#### Scenario: PK37f a rollback to the older bundle
- **WHEN** the operator rolls back to the previous bundle with its pre-upgrade backup, image and private files
- **THEN** the instructions run no `access` command, and the older stack starts as it did before the upgrade

#### Scenario: PK37b a failed reset keeps the stack down
- **WHEN** the reset in the restore instructions fails because the database is unreachable, and in a second run because the private files' service secret differs from the backup's key check
- **THEN** the instructions stop, no Correlia server or catcher starts, the second run names the key check and ends no session, each says nothing changed, and running them again after the cause is fixed completes the restore

#### Scenario: PK37h a reset whose outcome is unknown
- **WHEN** the reset's connection drops after `COMMIT` is sent, once with the commit applied and once without
- **THEN** in both runs the script exits 1 saying the outcome is unknown and cannot be read back, no Correlia server or catcher starts, and the instructions say that no Correlia process has run since the volumes were restored and that the next step is the operator's decision: restore the volumes again, or end every session now with the reset script; neither the script nor the instructions call that a retry or name readiness

#### Scenario: PK37c the instructions say what comes back
- **WHEN** a backup predates an admin's removal and an operator's demotion, and the operator restores it with the restore instructions
- **THEN** the removed admin and the operator's old role are back as at the backup, every restored session and code is refused, and the instructions say before the restore that people and roles come back as at the backup, that ending sessions does not stop a removed or lowered person from asking for a code, and name the follow-up restore change
