# Build and operate the production bundle

## MODIFIED Requirements

### Requirement: Standalone evaluation bundle

The bundle SHALL build its Linux production image locally with one Compose command. It SHALL run the compiled `all` server, console, installed `output-nats`, runtime dependencies and migrations with dedicated PostgreSQL 16 and NATS JetStream. Require rootful Docker Engine 28.3.3 or later. Test x86-64 Engine/Compose pairs 29.6.0/5.1.4 and 29.10.2/5.8.1. Both x86-64 and arm64 SHALL run natively. Never publish or pull a Correlia image.

#### Scenario: PK1 Start the shipped bundle in an empty folder
- **WHEN** an operator extracts a verified source release on either CPU, runs `docker compose build correlia`, runs setup, selects mail and starts the stack with `docker compose up -d --wait`
- **THEN** the server, PostgreSQL 16 and NATS JetStream run without a Git checkout or host mise, Dart, Flutter or Go, and the web server serves the built console at `/incidents`
- **AND** the console's packaged `assets/assets/config.json` contains `{"apiUrl":"http://127.0.0.1:18080/"}` and the browser uses that API

#### Scenario: PK2 Start without loading the local image
- **WHEN** the expected local image is absent and the operator runs setup or tries to start the stream initializer alone without a build
- **THEN** setup fails before creating private files and names the build command, and the initializer cannot fetch a Correlia image

#### Scenario: PC1 Old Docker daemon
- **WHEN** setup finds a server version below 28.3.3 or cannot establish that the minimum is met
- **THEN** it stops before starting services, names the Engine requirement and publishes no port

#### Scenario: SR11 Enforce the tested inputs
- **WHEN** a pinned SDK digest, plugin checksum or locked dependency no longer matches
- **THEN** the build fails without installing the new image or modifying the running stack, saved choices or previous version

### Requirement: Keep the install identity stable

Production SHALL start empty in a separate folder with project `correlia-production` and its own named volumes. It SHALL NOT adopt or change an evaluation installation. From 0.1.0 onward production upgrades SHALL reuse the same production project, credentials and both data volumes. Setup SHALL NOT generate replacements if either volume already exists. Building another version SHALL preserve the previous image and operator files.

#### Scenario: PK28 Replacing bundle artifacts preserves an existing installation
- **WHEN** an operator builds a different version, stops and backs up production, transfers the private files and choices to the new bundle and recreates the stack without removing volumes
- **THEN** the same credentials, storage key, configuration, sign-in identity, incident, member and retained output remain usable without resubmitting the alert
- **AND** both image tags remain local, and `.env`, mail, nginx and TLS settings survive the switch

#### Scenario: PK29 Existing data cannot silently acquire new credentials
- **WHEN** either production data volume exists and setup would otherwise generate new credentials
- **THEN** setup fails, leaves volumes and files unchanged and directs the operator to recover the existing configuration and key

#### Scenario: PC4 Evaluation stays separate
- **WHEN** the operator uses the shipped project defaults in a new folder
- **THEN** the project is `correlia-production` and its only durable service volumes are `correlia-production_postgres-data` and `correlia-production_nats-data`, distinct from evaluation

#### Scenario: SR12 Go back after a failed update
- **WHEN** the operator stops the failed version, restores the matching stopped volumes and private files into empty destinations and uses the retained image or rebuilds the verified old source
- **THEN** the old version can sign in and read the earlier incident and retained delivery without using the upgraded database or replacing the newer image
