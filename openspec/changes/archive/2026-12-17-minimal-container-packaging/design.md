# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Compose coordinates Correlia, PostgreSQL, JetStream and two relays. |
| T2 State | Yes | PostgreSQL, JetStream and the external key survive restarts. Relay sockets do not. |
| T3 Concurrency | Yes | Startup waits on both dependencies; shutdown must finish Correlia before stopping them. |
| T4 Boundaries | Yes | Host TCP, private Unix sockets, existing bootstrap files and a forward-only schema. |
| T5 Volume | Yes | Broker deliveries, database contents, logs and concurrent relay connections. |
| T6 Risk | Yes | The console has no sign-in. A wider bind or an unsafe upgrade can expose or lose data. |

TIER: FULL

## Context

- The console guard requires development or test mode, API or all role, a real loopback TCP peer and allowed Host and Origin values. It does not use a forwarded address (`correlia_server/lib/src/console/console_access_policy.dart:9-38,41-72`). The package supplies its own development YAML without `dataPath` or Insights. The native development YAML keeps its embedded database and Insights settings (`correlia_server/config/development.yaml:17-21,31-38`).
- Serverpod starts before Correlia initializes the SQL-owned schema (`correlia_server/lib/src/runtime/serverpod_adapter.dart:49-65`). `/startupz` also waits for the role's subsystems and the shutdown callback (`correlia_server/lib/src/runtime/startup_state.dart:3-25`); ingress returns 503 while not ready (`correlia_server/lib/src/runtime/registry.dart:64-70`, `correlia_server/lib/src/ingest/ingress.dart:179-183`). Merely hitting a bound port does not prove readiness.
- The console loads from `web/app` and already supports a build-time API URL (`correlia_server/lib/src/runtime/console_subsystem.dart:30-38,50-55`, `correlia_flutter/lib/client.dart:8-15`). The NATS connection uses OpenSSL 3 at runtime (`correlia_server/lib/src/plugin/openssl_engine.dart:14-17`); the bootstrap checks the plugin directory's permissions and owner (`correlia_server/lib/src/ingest/bootstrap.dart:675-698`).
- Configured ingest needs a private encryption key, and startup publishes through the existing config repository (`correlia_server/lib/src/ingest/ingest_startup.dart:70-103`, `correlia_server/lib/src/secrets/key_file.dart:6-31`). The existing SQL ledger commits each step with its version (`correlia_server/lib/src/schema/schema_steps.dart:185-225`). Step 0026 rejects old processing and operator writer markers (`correlia_server/schema/0026_incident_console_history.sql:39-60`); that does not make an older binary refuse to start. ADR 0043 requires every old Correlia process to be stopped first.
- Pending input and output retain their configuration pins (`correlia_server/schema/0018_pipeline_partitions.sql:372-406`). The supervisor launches the pinned output definition (`correlia_server/lib/src/plugin/plugin_supervisor.dart:297-335`) and launch rejects a different binary (`correlia_server/lib/src/plugin/plugin_executable.dart:42-44`). Changing the active plugin definition cannot make existing work use the new binary.
- Storage pressure changes `/readyz`, not the startup indicator (`correlia_server/lib/src/runtime/startup_state.dart:16-28,32-56`). Ingress under shared pressure returns its existing `503` with `Retry-After` (`openspec/specs/source-ingress/spec.md:450-452`).
- Orca had already created the branch. The pinned Specwright 0.39.1 gate reported a clean checkout and stopped at its main-branch check because `feat/minimal-container-packaging` was already checked out. The manual gate verified the resolved planning root is this checkout, local `main`, `origin/main` and the untouched branch were all at `350ec13ba42b89f1118a54565dc7ed6a4a6db6f3`, and neither main archive contained this change. The installed binary reported interface 3; no tooling was replaced.

## Decisions

### D1: Host loopback with an isolated server network

- **Choice:** Always open the two local endpoints when the stack is ready. Bind the host-side relay only to TCP IPv4 `127.0.0.1:18080` and `127.0.0.1:18082`. It forwards bytes through two private Unix sockets. The inside relay dials only the corresponding loopback ports in Correlia's private namespace. PostgreSQL owns that namespace with `network_mode: none`; Correlia, NATS and the inside relay join it. No Docker `ports` entries, no published container addresses, no console policy switch, no Insights listener. Console and API HTTP, plus authenticated webhook intake on the web port, are reachable by processes on the Docker host. In WSL this includes same-computer Windows processes when its loopback forwarding is ready. Only stack members can use the private namespace directly. Docker administrators and users who can change the deployment or join its namespace are trusted. A same-host browser does not need a bearer for console reads; webhooks still do.
- **Rejected:** Host-network Correlia would expose its wildcard listeners. An ordinary bridge with loopback publication changes the console peer to the gateway and lets a same-bridge peer dial container addresses, including unpublished listeners. An internal isolated bridge without a host relay gives the host no console path; an explicit local tunnel adds an operator step every time. A gateway exception would broaden the application access policy and still not isolate the listeners.
- **Reversal cost:** medium.
- **Important:** yes, this defines who can connect and the URLs they use.
- **Chosen by:** user, through Ormy on 2026-12-17. Use literal `http://127.0.0.1:18082` in setup output and instructions, not `localhost`.

### D2: No outbound route

- **Choice:** Keep the private namespace without an external interface, address, default route, or reachable DNS resolver. Allow only the PostgreSQL and NATS clients inside it. The host relay has fixed inbound mappings; it cannot dial a destination on behalf of Correlia. Same-host push webhooks and replay work; live Icinga2 pulls, external enrichment queries and outside NATS destinations do not. Do not mount a Docker socket or join any other network to bypass this.
- **Rejected:** Adding an outbound bridge or a forwarding proxy for external destinations creates a second network path to defend and a feature outside the local evaluation.
- **Reversal cost:** medium.
- **Important:** yes, this limits usable integrations.
- **Chosen by:** user, through Ormy on 2026-12-17.

### D3: Two exact supported Docker pairs

- **Choice:** Support rootful Linux Engine 29.6.0 with Compose 5.1.4 and Engine 29.10.2 with Compose 5.8.1 on x86-64. The first is the owner's installed pair; the second is the current upstream pair checked during planning. Run all evaluation checks once per pair in CI and fail on a version mismatch. Do not claim Docker Desktop, rootless Docker, cross-pair or other version support. Windows as a browser on the same physical WSL host is a local access check, not a Windows runtime target.
- **Rejected:** Testing only the owner's pair leaves the newer pair unqualified. A broad minimum-version promise would include untested combinations. Engine 28 changed bridge direct routing and fixed the local-network leak for loopback-published ports; the chosen layout does not depend on either fix.
- **Reversal cost:** low.
- **Important:** yes, this defines which installations are supported.
- **Chosen by:** user, through Ormy on 2026-12-17.

### D4: One setup command and file-only credentials

- **Choice:** `./setup` in the bundle makes the private runtime files, prepares an editable Alertmanager source and one threshold-one `labels.alertname` grouping rule, and prints the IPv4 console URL and how to start. Generate the database password, Serverpod service secret, webhook credential and encryption key independently. The operator owns the files. A second setup verifies them without overwriting or rotating them. Templates contain no working defaults; startup refuses missing files, placeholders and incompatible inputs before PostgreSQL initializes.
- **Rejected:** Manual password and template assembly is easier to get wrong. Baking credentials into a container or passing them as environment or command-line values exposes them to build or runtime inspection.
- **Reversal cost:** medium.
- **Important:** yes, this defines first setup and who controls its credentials.
- **Chosen by:** user, through Ormy on 2026-12-17.

### D5: Manual restart and stopped-process upgrade

- **Choice:** Use no automatic restart policy. `docker compose up --wait` starts a fresh project; `docker compose stop` and `docker compose ps -a` stop and show the result. For manual recovery, use `docker compose down` without `-v` before starting again so every shared-namespace container joins the current database container. Upgrades stop all Correlia processes, back up data and preserve the key and both state volumes. The new image applies Serverpod migrations and then Correlia SQL steps before exposing the local ports. Relay startup follows `/startupz`; storage pressure still returns `/readyz` 503 and does not hide stored incidents.
- **Rejected:** An automatic restart can hide a startup failure and repeat pending migration attempts. An in-place rolling upgrade violates ADR 0043. Restarting only the namespace owner can leave dependents in the old namespace.
- **Reversal cost:** medium.
- **Important:** yes, this defines operator recovery and protects existing data.
- **Chosen by:** user, through Ormy on 2026-12-17; offline schema constraints come from ADR 0043.

### D6: Build from an isolated input directory

- **Choice:** Build the pinned Dart AOT executable, Go plugin and Flutter release bundle with mise, then assemble the runtime image from an explicit list of staged build products, runtime config, schema and migrations. Build and save the image once per CI run; qualify that same artifact in both Compose jobs. Build one local bundle with the same task.
- **Rejected:** Building with the entire working tree as Docker context risks including files ignored by Git and ties the build to local cache contents. Duplicating the pinned workstation toolchain inside the runtime image adds no runtime capability.
- **Reversal cost:** low.
- **Important:** no; this implements the approved local and CI build without changing its contract.
- **Chosen by:** agent.

### D7: Drain pinned work before replacing `output-nats`

- **Choice:** With senders and other incident writers paused, let the old version finish pending input and output. Refuse a different plugin binary if pending work or a retained dead delivery still needs the old one. Provide a local read-only check, repeat that check after the old processes stop and before migrations, and require that the candidate checksum matches the staged higher-revision config. Use the existing protected replay and retention behavior; the upgrade never discards work.
- **Rejected:** Running both binary versions would need an executable resolution and retention model keyed by digest, instead of the current single name. Silently redirecting or discarding pinned work breaks delivery identity.
- **Reversal cost:** medium.
- **Important:** yes, this defines when an operator can upgrade.
- **Chosen by:** user, through Ormy on 2026-12-17.

### D8: One stable Compose project

- **Choice:** The packaged Compose file sets `name: correlia-eval`. Upgrade the existing installation in place, keeping `.private/` and `ingest.yaml`. An initial `./setup` refuses to generate credentials if either project data volume exists without the matching files. CI overrides the project name with its run-owned prefix.
- **Rejected:** A project name derived from a new folder or an optional name the operator must remember can silently select empty volumes.
- **Reversal cost:** medium.
- **Important:** yes, this defines where data lives and how operators keep it.
- **Chosen by:** user, through Ormy on 2026-12-17.

### D9: Use the existing failed-delivery recovery paths

- **Choice:** Repair the original destination and replay on the old installation, or keep the upgrade blocked until normal dead-letter expiry. The default expiry is 14 days. Expiry records the loss of the undelivered output, not a successful delivery, and does not remove its incident. Do not add a per-delivery abandon action or change retention.
- **Rejected:** Force-releasing the gate would lose an output without the existing expiry record. A new audited abandon action is outside this evaluation.
- **Reversal cost:** low.
- **Important:** yes, this defines what an operator can do when the upgrade is blocked.
- **Chosen by:** user, through Ormy on 2026-12-17.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Package scope | D12/D32 evaluation only | Dev checkout only or production packaging | medium | yes | user |
| S2 | Distribution | Local artifacts; no registry | Publish Correlia image | low | yes | user |
| S3 | Recorded replay | Real fixture here; owner checks recordings at M3 close | Couple the clean install check to private recordings | low | yes | user |
| D1 | Access | Two automatic host-loopback relays; unchanged policy | Wildcard host, ordinary bridge, or manual tunnel | medium | yes | user |
| D2 | Outbound access | No outbound network | Add a bridge or outbound proxy | medium | yes | user |
| D3 | Docker | Qualify both exact pairs | One pair or untested range | low | yes | user |
| D4 | Setup | One command; file-only random secrets | Hand assembly or image/environment secrets | medium | yes | user |
| D5 | Restart and upgrade | Manual restart, stopped-process upgrade | Automatic restart or rolling cutover | medium | yes | user |
| D6 | Build input | Pinned build to an allowlisted context | Whole checkout as image context | low | no | agent |
| D7 | NATS plugin upgrade | Drain pinned work before replacing the binary | Keep both binaries or redirect work silently | medium | yes | user |
| D8 | Install identity | One fixed Compose project; upgrade in place | Folder-derived or operator-carried name | medium | yes | user |
| D9 | Failed delivery | Repair and replay, or wait for normal expiry | Force-skip or add an abandon action | low | yes | user |

## Assumptions

- **A1:** With the packaged development YAML omitting Insights and no environment override, pinned Serverpod 4.1.0 does not start Insights. The complete pinned runtime config has not been started from the evaluation image. Depends on it: D1 and the listener inventory. Verify by starting the packaged server and inspecting its private namespace before accepting network isolation.
- **A2:** Engine 29.10.2 with Compose 5.8.1 handles the `none` namespace, shared-service attachments and readiness order like the owner's observed pair. The second exact pair has not been run here. Depends on it: D1 and D3. Qualify the minimal socket and Compose fixture on an isolated fresh runner with that pair before relying on it; repeat with the shipped bundle in the required CI row.

## Carried constraints

- **C1:** The packaged unauthenticated console relies on network unreachability, not a gateway exception. The stack has no egress, and normal native development stays unchanged. Kind: invariant. Destination: ADR 0044.
- **C2:** The clean-folder install requires neither checkout nor registry publication. Kind: deliberate gap. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: Standalone evaluation bundle.
- **C3:** Private generated files and the encryption key survive every ordinary restart and must never cross the image or logging boundary. Kind: invariant. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: Accept only private runtime credentials.
- **C4:** No automatic restart or mixed-version upgrade. Preserve the fixed project's volumes, stop old writers before a forward migration and drain work that pins the previous binary before a plugin replacement. Kind: invariant. Destination: ADR 0044.
- **C5:** Support expands only when the required check qualifies the new Docker pair. Kind: invariant. Destination: spec: specs/workspace-tooling/spec.md → Requirement: Gate the evaluation image on Linux.
- **C6:** Back up and restore the evaluation database as a stopped PostgreSQL volume, not a logical dump, because the schema stores table OIDs and transaction IDs. Kind: invariant. Destination: ADR 0044.

## Diagrams (FULL)

### Components (T1)

```mermaid
flowchart LR
  Browser[Browser]
  Sender[Local Alertmanager or replay]
  subgraph Host[Docker host]
    Outside[Host relay: IPv4 loopback only]
    Sockets[Two private Unix sockets]
    subgraph Private[Shared loopback: no external interface]
      Inside[Inside relay]
      App[Correlia API and web]
      DB[(PostgreSQL 16)]
      NATS[(NATS JetStream)]
    end
  end
  Browser --> Outside
  Sender --> Outside
  Outside --> Sockets --> Inside --> App
  App --> DB
  App --> NATS
```

### Lifecycle (T2)

```mermaid
stateDiagram-v2
  [*] --> Stopped
  Stopped --> Starting: Operator starts
  Starting --> Ready: Health and setup succeed
  Starting --> Failed: Config or dependency fails
  Ready --> Stopping: Operator stops
  Ready --> Failed: Process fails
  Stopping --> Stopped: Correlia exits before dependencies
  Stopping --> Failed: Unclean exit
  Failed --> Stopped: Operator cleans up without deleting volumes
```

### Startup sequence (T3)

```mermaid
sequenceDiagram
  participant C as Compose
  participant V as Private-file validator
  participant D as PostgreSQL
  participant J as JetStream setup
  participant S as Correlia
  participant R as Relays
  C->>V: Verify mounted input
  V-->>C: Success
  C->>D: Start and await authenticated SQL
  C->>J: Start broker and verify stream
  J-->>C: Success
  C->>S: Start and migrate
  S-->>C: startupz and endpoints respond
  C->>R: Start inside relay, then host relay
```

### Build and file boundary (T4)

```mermaid
flowchart LR
  Source[Pinned compiler inputs] --> Stage[Allowlisted staging directory]
  Stage --> Image[Local image archive]
  Image --> Install[Clean-folder Compose install]
  Runtime[Host-generated private files] --> Install
  Install --> Volumes[PostgreSQL and JetStream volumes]
```

## State & Ownership (FULL)

| State | Owner | Lifetime and how it changes | Authority |
|---|---|---|---|
| Image, pinned image ID and sample config | Packager | Immutable per bundle; rebuilt from one source revision | Loaded OCI image and matching bundle |
| Passwords, credential and key | Operator; `./setup` creates new files only | Install lifetime; protect separately from image and data backups | Install directory under `.private/` |
| Sample source and rule | Operator | `./setup` installs once. Edit using the existing configuration revision rules. | `ingest.yaml`, then the database's active publication |
| Secrets read by the process | Correlia bootstrap | Read-only mounts; copied into private container tmpfs where Correlia's ownership check requires it | Host files and encrypted secret records in PostgreSQL |
| Application state and schema versions | PostgreSQL and existing schema owners | `correlia-eval_postgres-data`; keep on stop and upgrade | PostgreSQL volume and its backup |
| Retained output | JetStream | `correlia-eval_nats-data`; keep on stop and upgrade | JetStream volume and its stopped copy |
| Relay paths and connections | Inside relay owns sockets; each process owns its connections | Only while running; no durable messages. Remove stale paths only in its dedicated `relay-sockets` volume. | Live private endpoints |

## Failure & Visibility (FULL)

| Component | Failure | Recovery and retry | Who finds out |
|---|---|---|---|
| Bundle or setup | Missing image, partial generation, unsupported installation input | `pull_policy: never` for the Correlia image; setup diagnoses the file, never overwrites it. Nothing listens. | Setup or Compose error |
| Credential preflight | Missing mount, wrong file, sample value, mismatched PostgreSQL password, invalid key | Fail before PostgreSQL entrypoint; fix the named file. Never regenerate credentials for a populated database. | Compose error or sanitized preflight log |
| Upgrade preflight | Candidate digest differs from its pin, unfinished work still needs the old executable, or data exists without its configuration | Refuse before migrations. Keep the old image, config and data usable. Follow the offline sequence below. | Setup or Compose error with nonsecret blocker category |
| PostgreSQL | Init has not finished, credential is wrong, storage is unavailable | The readiness SQL uses TCP and the expected credentials; never connects through the init-only Unix socket or an external server. No schema work before success. | Database health; sanitized error class and path |
| NATS or stream setup | JetStream unavailable, expected stream cannot be created or an existing stream is incompatible | Stop bring-up. Keep the stream and volume. Do not delete, overwrite or silently change its subject coverage. | One-shot service exit and safe diagnostic |
| Correlia | Migration or bootstrap fails | Do not start the relays. App exits nonzero; fix cause and start the same installation. | Compose status and sanitized stage; no readiness on failure |
| Storage pressure | `/readyz` reports 503 on an initialized installation | Keep the local ports and stored console data readable. New webhook admission reports pressure using its existing retry response. | Operator at `/readyz`; sender at the webhook response |
| Relay | Socket lost, reserved host port already in use, or a relay exits | Fail closed; do not bind elsewhere, leave partial listeners or try a different port. Recover the whole stack manually. | Relay health and Compose logs |
| Interrupted shutdown | SIGKILL or daemon death | No automatic restart. An open socket can fail while dependents are still stopping. Confirm process exit and inspect errors before restarting or upgrading. | Compose status and exit code; no clean-stop claim on SIGKILL |

## Resource Bounds (FULL)

| Work or state | Bound or owner | At the bound | Timeout and scaling |
|---|---|---|---|
| Build and image context | Single build; staged allowlist; one image per run | Fail if a required input is missing. Remove scratch files after build. | Build job hang guard only; no new work per alert. |
| Credential and config inputs | Fixed small password format and existing bootstrap size limits | Reject malformed or oversized input without logging bytes. | Validate once at setup and on each cold start. |
| Relay transfers | Two fixed mappings, 64 concurrent sessions in each relay and fixed streaming buffers; never queue whole requests | Close excess connections. End each direction on EOF, close both on fatal error or stop. | Local dial deadline; no idle deadline for a healthy WebSocket. At 10x or 100x, cap concurrent relay work; application limits still apply. |
| Ingest, SQL and delivery | Existing request, inbox and retained-storage limits; do not change them | Existing rejection, backpressure and retention | Keep existing migration lock and step budgets; the package does not claim production throughput. |
| Process shutdown | Compose gives Correlia and JetStream 120 seconds each, PostgreSQL 60 seconds, and each relay 30 seconds. | Report an unclean exit if Docker must force termination. Never report success based only on the stop command returning. | Correlia stops workers in order (`correlia_server/lib/src/ingest/ingest_workers.dart:144-168`); one relay batch can take 27 seconds (`correlia_server/lib/src/output/relay_deadline.dart:12-19`), a pipeline row 10 seconds (`correlia_server/lib/src/pipeline/pipeline.dart:44-49`), and the plugin's default grace plus reap is 10 seconds (`correlia_server/lib/src/plugin/supervision_policy.dart:19`, `correlia_server/lib/src/plugin/plugin_host.dart:524-540`). The remaining time allows other shutdown work. Verify order with an in-flight delivery, not elapsed time. |
| JetStream and container logs | Reuse the local broker ceilings of 64 MiB memory and 1 GiB file storage (`tool/natsdev/main.go:57,88-89`); rotate per-service container logs | Broker rejects work at its limit; outbox keeps applying existing delivery limits. Logs rotate. | No growth beyond the broker configuration and per-service log caps. |

## Flow & State Gaps (FULL)

### Image and clean-folder bundle

`mise run package:build` stages `correlia_server/bin/main.dart` compiled for Linux x64; the exact published package lock; the release console built with `--dart-define=SERVER_URL=http://127.0.0.1:18080/` and `--no-web-resources-cdn`; the Go output built with `-mod=readonly -trimpath`; and one small Go evaluation helper. The lock is used to compile, not included in the runtime image. The Docker context contains only the executable artifacts, packaged development YAML, static bundle, runtime scripts and tracked Serverpod migration registry/SQL files and Correlia `schema/` SQL. Use a digest-pinned slim glibc base with OpenSSL 3, CA certificates and the commands required by the existing ownership checks. Keep owner-only plugin directory and executable, set the fixed runtime working directory, and use no `COPY .`, builder credentials, build secret arguments or repo checkout inside the final image. Resolve dependencies before staging; the Docker build never reads `.private/`, untracked configuration or a previous bundle. The runtime config runs the existing binary in `development` and `all` with no embedded DB or Redis, and leaves Insights unconfigured. Validate that omission disables Insights in the built image. Existing startup applies Serverpod migrations with `--apply-migrations` and then loads the SQL steps. The compiled console receives no credential.

Export the one image with `docker save`, and ship the Compose files, setup executable, public template, public image reference, upgrade check and run instructions beside it. Pin PostgreSQL 16, NATS and the Alertmanager exercise image by digest. Compose loads the exact build-tagged Correlia image without trying a registry. No source tree or SDK is needed at runtime. Disable Serverpod session log persistence and console logging in the packaged YAML. Keep sanitized process and Compose health diagnostics. Do not send query bodies, headers, raw child errors or secret-bearing configuration to diagnostics.

### Listener inventory and planning evidence

| Listener | Inside stack | On Linux host | Who can connect |
|---|---|---|---|
| Correlia API and wake-up stream | TCP 18080 in the private namespace | `127.0.0.1:18080` only | Host processes using the fixed relay. Console still checks TCP peer, Host, Origin and role/mode. |
| Web server, console, ingress | TCP 18082 in the private namespace | `127.0.0.1:18082` only | Host processes; bearer credential required to admit a webhook. |
| Insights | Disabled | None | Nobody. |
| PostgreSQL and JetStream | `127.0.0.1:5432` and `127.0.0.1:4222` | None | Attached stack services only. No NATS monitoring, cluster or alternate listener. |
| Relay sockets | Two owner-only socket paths on one volume | No socket path mounted to the host filesystem by Compose | The relays only; a Docker administrator can access the volume. |

The host relay reads the same volume read-only and has no access to the private config or data volumes. The inside relay only opens the two fixed upstreams, as IPv4 loopback clients, and writes neither ingress payloads nor forwarded headers. Both relay processes supervise both endpoints. Bind both sockets before accepting either and close both if a bind fails. Handle connection half-close and SIGTERM; do not retry an occupied port or follow requests to other targets. The inside relay may replace only its two stale socket paths and only with exclusive ownership of that volume's relay lock. Gate Compose health and relay startup on `/startupz` and an HTTP response from the owned web endpoint, not on `/readyz`. Test both relay hops through the live forwarders once started. Report the application's `/readyz` separately in the instructions; it can stay 503 under storage pressure without taking away local reads.

- Engine 29.6.0 / Compose 5.1.4: the normal loopback Docker publication changed the peer to the bridge gateway, and another container on the same bridge could dial both listeners directly. The private relay preserved peer `127.0.0.1` and refused a separate dual-stack Docker peer at both host ports. The service had no routable address or publication. [Planning probe observations](evidence/planning-network-probe.md) record the controls and the Compose restart observation. These were socket and dependency probes, not a Correlia image test.
- Windows / WSL NAT: Windows `curl.exe` reached a throwaway Docker host-network listener after Windows showed the WSL forwarding listener on `127.0.0.1`; the container logged peer `127.0.0.1`. An immediate IPv4 request failed before a forwarding listener was observed; explicit `::1` did not connect. Tell the operator to use the literal IPv4 URL and check Linux stack readiness first if a first Windows request fails. Do not recommend exposing a WSL IP or changing firewall or forwarding settings.
- Docker documents the pre-28 local-network exposure for loopback publications in [Port publishing](https://docs.docker.com/engine/network/port-publishing/), and the bridge filtering and direct routing changes in the [Engine 28 release notes](https://docs.docker.com/engine/release-notes/28/). Engine 29's [release notes](https://docs.docker.com/engine/release-notes/29/) and [Compose 5.8.1](https://github.com/docker/compose/releases/tag/v5.8.1) identify the other supported pair. Check rather than infer network behavior on both. The layout uses Docker's [none driver](https://docs.docker.com/engine/network/drivers/none/) and [Compose dependency ordering](https://docs.docker.com/compose/how-tos/startup-order/), not bridge filtering, a host firewall or the absence of public routes to a bridge subnet.

### Setup, send and replay

1. Load the local image archive in a clean Linux folder and run `./setup`. It uses the loaded image with no network, writes `.private/` under the invoking user's UID with mode 0700 and files 0600, and stages the complete set before installing it without replacement. It prepares `passwords.yaml`, the matching PostgreSQL password file, the webhook bearer for Alertmanager, the bootstrap import, and the canonical 32-byte random key in the existing unpadded base64url format. The public `ingest.yaml` has no values for secret references. It pins the shipped plugin's digest and points to internal NATS. An interrupted or existing incomplete setup fails and names what is missing; if data exists, use the matching protected files or backup rather than resetting credentials. Do not put secrets in `.env`, argv, diagnostics or build files.
2. `docker compose up --wait` runs the one-shot private-file preflight before starting PostgreSQL. Read-only bind mounts do not create missing paths. Pass only the password-file path as `POSTGRES_PASSWORD_FILE`; verify the correct DB identity and credentials with a local TCP SQL query, use a temporary private password file for that query, and enable password authentication for TCP. Neither `pg_isready` alone nor the temporary PostgreSQL initialization socket can pass the database gate. Stage files required by Correlia's owner checks in private container tmpfs with correct ownership and no changes to the host files. The preflight validates the known file format, ownership/mode, absence of sample values and agreement of duplicate representations, without echoing parser input. Use a readiness check and a one-shot helper for the local JetStream: create the evaluation stream only if absent, verify existing stream compatibility, and preserve its messages and configuration. It captures event and incident subjects with a ten-minute deduplication window as the existing tool does (`tool/natsdev/main.go:271-283`). The plugin does not own streams (`openspec/specs/integration-nats/spec.md:51-69`).
3. Open `http://127.0.0.1:18082/incidents`. Run the shipped real Alertmanager exercise, a Docker container with host networking, its own management listener bound to loopback and cluster disabled, and an Alertmanager config that points its receiver to `http://127.0.0.1:18082/hooks/alertmanager/<source-id>`. Pass the bearer with `credentials_file`, never in the URL or command. The exercise feeds a fixture alert to Alertmanager itself, and Alertmanager sends the webhook; posting a simulated webhook straight to Correlia does not qualify. Only the Alertmanager exercise container and the host relay, not Correlia, share the host network. A native same-host sender can use the same URL.
4. To edit sources or rules, read only the active revision and snapshot ID from the running local database:
   ```sh
   docker compose exec -T --user postgres postgres psql -X -v ON_ERROR_STOP=1 -At -U postgres -d correlia \
     -c 'SELECT c.revision, c."snapshotId" FROM ingest_active_config a JOIN ingest_config_snapshot c ON c."snapshotId"=a."snapshotId" WHERE a.singleton=1;'
   ```
   This is the existing active-snapshot join without the public config body (`correlia_server/lib/src/ingest/config_repository.dart:69-82`). Run it before stopping the stack to publish. Create any new source bearer as a fresh 32-byte value, encoded as unpadded base64url. Add the new reference to the private import file and senders' credential files. Edit `ingest.yaml`, set `revision` to the next integer and `expected_active_snapshot` to the value just read, and restart without deleting volumes. The first config uses `null` because there is no active snapshot. Identical input restarts unchanged. A stale guard or revision fails; read the actual active ID and reconcile the edits rather than forcing publication (`correlia_server/lib/src/ingest/config_repository.dart:205-254`).
   The shipped PostgreSQL access file requires SCRAM for local TCP connections. Maintenance uses peer authentication as the `postgres` OS account inside the database container.
5. Replay the recorded day from the Docker host with the matching local webhook sources, rules and credentials. Correlia stores observations more than seven days older than receipt as late without changing alert or incident state (`correlia_server/lib/src/pipeline/pipeline.dart:55-75`, `openspec/specs/durable-pipeline/spec.md:65-69`). If needed, replay a private copy with one constant offset applied to the real observation timestamps, including firing and recovery times. Place the latest timestamp at or before replay start, keep order and intervals, and leave absent or sentinel values unchanged. Keep the original recording. Pace submissions; on `429` or `503` retry that request using `Retry-After` before advancing to the next. If startup is incomplete, check readiness before sending. This procedure needs no new replayer or admission bypass. Remote senders, live Icinga2 pulls, external enrichment and outside NATS do not work in this evaluation. The owner judges grouping at M3 close.

### Stop, restart and upgrade

- Stop senders before a planned stop. Run `docker compose stop`, wait for exact process exit, then use `docker compose ps -a` to see stopped services and the Correlia exit code. Use init and exec-style launch so SIGTERM reaches the existing signal handling; do not set `CORRELIA_EXIT_ON_STDIN_CLOSE` or reuse the test/demo lifecycle. Stop host relay, inside relay, Correlia, broker, then PostgreSQL via the dependency graph. Verify exit zero for an intentional healthy stop and observe that the plugin child no longer exists, not just that a stop command returned. Keep the PostgreSQL, JetStream and private file state. Use `docker compose down` without `-v` before a new `up --wait` after a crash or reboot. Never clean volumes by name pattern or prune Docker. No data migration occurs on stop.

1. **Keep the installation.** Upgrade in the existing folder. Keep `ingest.yaml`, `.private/` and both named volumes under `correlia-eval`. Take a private copy of the active config and key and keep the previous image and public bundle files. Extract and load the candidate in a staging folder; do not run setup or start its Compose file there. For setup, query the exact two volume names from the resolved Compose project on the selected daemon. If either exists without the matching private files, refuse generation and identify what must be recovered. The package has no second project on those same two host ports. Only CI overrides the project name.
2. **Prepare the candidate pin and drain old work.** Read the candidate image tag from the staged bundle manifest and print the shipped digest with `docker run --rm --pull never --network none --entrypoint sha256sum "$candidate" /opt/correlia/plugins/output-nats`. Set `digest` to the printed checksum without its filename. The candidate preflight also hashes that exact executable and refuses a different digest in `ingest.yaml`. With senders and other incident writers paused, keep the old process and its broker running while it finishes work. Use the candidate bundle's shipped read-only gate SQL through the existing database container:
   ```sh
   docker compose exec -T --user postgres postgres psql -X -v ON_ERROR_STOP=1 -At \
     -v candidate_sha256="$digest" -U postgres -d correlia < "$staged/upgrade-check.sql"
   ```
   The command reports safe blocker categories and refuses replacement while any `pending` raw input or `queued`, `delivering` or `dead` NATS intent still needs the old executable. Use the rows' `config_snapshot_id` to read `ingest_config_snapshot.publicJson`, and use the exact `output_id` for delivery rows. The public definition includes the executable name and SHA-256 (`correlia_server/lib/src/ingest/bootstrap.dart:120-135,237-246`). Do not scan payloads. Treat a missing definition for pinned work as a blocker. An old-pin dead intent remains blocking until replay and delivery succeed or the existing maintenance transaction expires it. A byte-identical restart does not have to drain its own work.
3. **If a delivery blocks the upgrade, repair and replay on the old version.** For maintenance only, run `./setup queue-ops` to create a separate private bearer and its digest file without rotating the installation credentials. Stop and bring up the old stack with `docker compose -f compose.yaml -f compose.queue-ops.yaml up --wait` using the same two loopback endpoints and volumes. The override mounts the digest file and sets the existing `CORRELIA_DEAD_LETTER_CREDENTIALS_FILE`; it adds no API, scope or listener. Use `curl --header @.private/queue-authorization.header --header 'Content-Type: application/json'` with a request body to call `http://127.0.0.1:18080/deadLetter/list`. Send `{"filter":{"kind":"delivery"},"limit":10}` and follow continuation tokens. Read the sanitized failure and restore its original JetStream destination. Call `/deadLetter/replay` with `kind: delivery` and its numeric `occurrence`. Keep the old binary installed until NATS acknowledges; rerun the drain check. These operations preserve the bytes and destination (`correlia_server/lib/src/endpoints/dead_letter_endpoint.dart:8-57`, `openspec/specs/dead-letter-operations/spec.md:106-116`). Remove the override when restarting normally. Never put the bearer itself in the command line.

   If the destination cannot be repaired, keep the old installation and wait for its normal maintenance to expire the failed delivery. The default expiry is 14 days. Rerun the drain check after the expiry is recorded. Expiry discards the undelivered NATS copy, not the incident, and does not count as an acknowledgement (`docs/ingest-pipeline.md:363-370`, `correlia_server/schema/0025_incident_operator.sql:205-239`). There is no immediate abandon action. Do not delete queue rows, reduce retention or treat the delivery as sent to force the upgrade.
4. **Stop and recheck before applying anything.** After a clear drain check, stop **every** old Correlia process that uses the database, including native processes, workers and supervisors. Observe their exit; keep PostgreSQL available through `docker compose exec`. Run the same drain query again before any backup or migration. The candidate runs that check against the intended database after authenticated readiness and before launching the server. It fails on remaining or racing work, a mismatched pin or an unexpected prior schema. It also fails on a stale guard, but only when the configuration differs from the active snapshot. For a different plugin digest, the changed pin proves the configuration is different, so check the candidate revision and expected active ID before migrations. For ordinary config publication keep the existing canonical snapshot comparison. An identical restart passes even though `expected_active_snapshot` names the previous snapshot or is `null`. The drain check does not publish config, migrate or consume a queue entry. A fresh, empty database has no pins and passes. The check is not a mixed-version fence; the operator must still verify all writers are stopped.
5. **Back up and switch.** Set `old_image` to the image reference from the retained old bundle. Use a private backup directory, `umask 077` and new archive filenames. Run `docker compose stop nats postgres` and confirm both exited zero with `docker compose ps -a nats postgres`. Check the two exact named volumes exist, then archive them read-only with their file owners and modes intact:
   ```sh
   docker volume inspect correlia-eval_nats-data correlia-eval_postgres-data >/dev/null
   docker run --rm --pull never --network none --entrypoint tar \
     --mount type=volume,source=correlia-eval_nats-data,target=/state,readonly \
     "$old_image" --numeric-owner -cpf - -C /state . > correlia-pre-upgrade-nats.tar
   docker run --rm --pull never --network none --entrypoint tar \
     --mount type=volume,source=correlia-eval_postgres-data,target=/state,readonly \
     "$old_image" --numeric-owner -cpf - -C /state . > correlia-pre-upgrade-postgres.tar
   ```
   Verify both archives and record their checksums. The stopped database volume is the restore source. A logical dump is only an optional export for inspection. A logical restore assigns new table OIDs and starts a different transaction counter, invalidating `pipeline_storage_child` and `activity.txid` (`correlia_server/schema/0022_retained_storage.sql:14-19,225-233`, `correlia_server/schema/0002_activity.sql:3`). Run `docker compose down` without `-v`. Replace only the shipped files in the original installation with the staged bundle's files. In the retained `ingest.yaml`, update the `output-nats` output's `sha256` to the candidate digest, use the next `revision` and set `expected_active_snapshot` to the active ID from the old installation. Start the new image and verify the stored incident and output delivery. Retry the new image offline on failure. Do not start an old binary on migrated data. Step 0026's SQL guards reject old writes, not old process startup.

### Restore the pre-upgrade backup

Keep the same project name. This is manual evaluation recovery, not an in-place downgrade or a production recovery procedure.

1. Run `docker compose down` without `-v`. Verify both pre-upgrade backups before touching the current volumes. Check their stored checksums and read both complete volume archives with `tar -tf`. Save and verify separate archives of both stopped upgraded volumes by exact name, using the read-only tar commands above. If a backup or current-volume archive is missing or unreadable, stop before removing either volume.
2. Put back the matching old bundle files, `ingest.yaml`, `.private/` and image. Confirm the daemon, project and the two exact volume names. Only after explicit operator confirmation, remove `correlia-eval_postgres-data` and `correlia-eval_nats-data` by exact name. Do not use `down -v`.
3. Use `docker compose create --no-build --pull never postgres nats` to create the two empty volumes with the retained bundle's Compose metadata. This starts no service. Restore the database volume before any service starts. When PostgreSQL starts, it must use the old bundle's exact digest-pinned PostgreSQL 16 image.
   ```sh
   docker run --rm -i --pull never --network none --entrypoint tar \
     --mount type=volume,source=correlia-eval_postgres-data,target=/state \
     "$old_image" --numeric-owner --same-owner -xpf - -C /state < correlia-pre-upgrade-postgres.tar
   ```
4. Restore the broker archive into its newly created project volume before the broker starts. Extract using the retained image and preserve its owners and modes:
   ```sh
   docker run --rm -i --pull never --network none --entrypoint tar \
     --mount type=volume,source=correlia-eval_nats-data,target=/state \
     "$old_image" --numeric-owner --same-owner -xpf - -C /state < correlia-pre-upgrade-nats.tar
   ```
5. Run `docker compose up --wait`. Verify the restored incident and JetStream output. If a step fails, keep Correlia stopped and retain every archive. Never use `pg_restore` to recover an installation.

### CI and acceptance evidence

Build and export once in an independent Ubuntu 24.04 job using the existing pinned mise and doctor workflow. Load the artifact in each verification job. Install exact Docker Engine and Compose packages from Docker's signed Ubuntu repository on fresh, disposable runners, replacing the runner's default daemon only there. Use two explicit jobs with separate successful, non-skipped completion receipts. Require the build and both receipts in the existing `Linux verification` aggregate job (`.github/workflows/ci.yml:175-179,201-214`). Run with read-only CI permissions, no secrets and no registry login. Missing artifacts, a failed job or a skipped row fail the aggregate. Use run-owned containers, volumes and peer namespaces prefixed `correlia-m3c6-`.

The network check creates a peer Linux network namespace on a dedicated veth with non-loopback IPv4 and IPv6, outside the package. Prove it reaches a positive TCP control on both families, then require a TCP refusal at the host's relevant non-loopback addresses and ports. A denied HTTP response would still prove unwanted TCP access and fails. A hung probe is an infrastructure failure, not proof of isolation. Enumerate live listeners and addresses from the owned namespaces as well as Compose's actual port mappings. Check no direct address exists outside loopback, and fail if any new interface, route, bound host address or published port makes the negative check incomplete. Include a distinct ordinary Docker peer to catch accidentally joining a bridge. From within the private namespace check no external route or resolver exists and attempt an address that the positive control can reach. The normal host browser, including real WebSocket handshake with unchanged headers, and database/JetStream clients are the positive controls. In CI use a throwaway browser profile on Linux. Record the separate Windows forwarding result as manual evidence, not a Windows CI target.

Exercise a real Alertmanager container, observe an incident and its member in Chrome, then verify the matching NATS output and the same incident after restart. Test a genuine old-to-new plugin replacement: two build products that both speak the current plugin protocol but have different binary bytes. On the old bundle create real pinned pending and failed work, exercise the existing opt-in replay after restoring its broker, prove a premature candidate fails without changing data, then deliver new work on the candidate after drain. Check the pre-0026 schema upgrade with an owned database seeded by the previous merged `incident-operator-api` revision `4bd6800423232893443e8c060116cbc0504aaccd` or a test fixture produced from that revision's executable schema. Preserve the observed old state and test the SQL fences after upgrade. Use fixture or shipped inputs, not prose. Use phase barriers, message arrivals, exit status and injected clocks; real-time limits catch only hung tests. Before pre-ship, map every scenario to its test and mutate each decision's enforcement point in disposable inputs to show a test fails. Follow the written runbook separately in an empty folder. This is an agent acceptance exercise, not a test that parses a document.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Consequence without it | Evidence that would change the call |
|---|---|---|---|
| Private namespace and paired Unix relays | Yes | Wildcard listeners escape direct address containment or the console sees a gateway and refuses host reads. | Serverpod gains a qualified bind control or M4 changes the access boundary. |
| Encrypted-key file and early credential checks | Yes | An invalid init can make a permanent volume that the corrected password cannot open; a lost key makes stored secrets unreadable. | A supported secret provider replaces the shipped file contract. |
| Authenticated PostgreSQL readiness and create-or-verify stream setup | Yes | Correlia races the init server or output starts with no usable stream. Mutating an existing stream can alter retained data. | Deployment contract requires pre-provisioned healthy dependencies. |
| Pinned-work upgrade check | Yes | Changing the installed binary strands output pinned to the old executable. Health alone does not catch that failure. | Plugin resolution can safely retain and use each historic binary. |
| Containers auto-restart or recover namespaces in place | No | The operator restores the whole stack and sees the exit reason first. | A later release needs unattended availability. |
| Remote pulls, external publishing, LAN forwarding and console exceptions | No | The evaluation uses same-host push and retains local broker outputs by design. | Owner approves a new access and egress design. |
| Replicas, rolling migration, signing and hardening | No | The evaluation is one local service with explicit downtime for upgrade. | M10 takes up the production contract. |

## Risks / Trade-offs

- The two fixed host ports can collide with another process. Fail with the occupied port; never bind a wider address or choose a replacement port. Stop or move the other process independently.
- The same-computer boundary does not identify a person. Anyone who can run code on that host can use the unauthenticated read interface; never forward these ports to other machines.
- Dropping a secret or changing the project name can make an intact database look unavailable. Keep the original key, credentials and project name beside operational backups. Never use `down -v` to repair an ordinary start.
- This uses development mode intentionally. Tests prove that the shipped base configuration disables Insights and does not enable queue operator credentials. They exercise the separate maintenance override, unchanged native policy, the container address case and the no-egress case on both supported versions.

## ADRs

- **In force, constraining this change:** 0001 roles, 0002 PostgreSQL, 0003 Flutter console, 0009 ingress credentials, 0014 Linux platform and test isolation, 0018 and 0020 external NATS plugin, 0023 OpenSSL 3, 0028 external key, 0029 ingest admission, 0033/0035/0038/0040/0042 offline cutovers, 0043 schema step 0026.
- **To record during apply:** ADR 0044 describes the isolated evaluation network, the fixed installation and the stopped-process and plugin-drain requirements. It records an evaluation-only exception to the embedded database and broker test guidance; the `workspace-tooling` delta makes the matching spec exception. It does not change standard development or any existing test tier. Do not edit the accepted ADRs.
