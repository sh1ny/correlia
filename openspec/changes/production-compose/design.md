# Design

## Triage

| Trigger | Applies? | Evidence at 8c46be51 |
|---|---|---|
| T1 Components | Yes | The server waits for PostgreSQL, NATS and stream setup (`tool/evaluation/bundle/compose.yaml:88-101`). |
| T2 State | Yes | The stream has a persistent store and a create-or-check step (`tool/evaluation/helper/broker.go:28-54`). |
| T3 Concurrency | Yes | Shutdown overlaps delivery (`tool/evaluation/test/lifecycle_test.dart:396-409`). |
| T4 Boundaries | Yes | The image, host and browser use different addresses (`correlia_server/config/production.yaml:7-24,32-39`). |
| T5 Volume | Yes | The broker limits its store. Service logs rotate (`tool/evaluation/bundle/nats.conf:1-6`, `tool/evaluation/bundle/compose.yaml:7-15`). |
| T6 Risk | Yes | The console uses an HTTP session cookie on the trusted machine (`docs/adr/0049-local-production-listeners.md:44-51`). |

TIER: FULL

## Context

Scope and approval status: [proposal](proposal.md). See the [test map](test-map.md) for proof details. The coordinator owns the design review. No review has run. The owner changed the installation boundary and confirmed the SMTP file on 2026-12-25.

### Where main differs from the earlier plan

Paths below use `E` for `tool/evaluation`, `P` for `tool/packaging`, `S` for `correlia_server` and `W` for `.github/workflows`.

| Earlier assumption or instruction | Main at 8c46be51 and consequence |
|---|---|
| Build a production image for Compose. | #149 already stages both CPUs, the helper, CLI and one installed tree (`P/stage.sh:43-68`). `E/build.sh:4-8,26-58` still builds its own x86-64 development image. Use the former, remove the latter build path. |
| The image starts in production. | #161 stages only production YAML (`P/stage.sh:29-32`). `P/Dockerfile:12-15` selects migrations and `all`, not the mode. Select production explicitly in Compose. |
| Remove the packaged URL define. | Both builds set it (`E/build.sh:41-45`, `P/stage.sh:29-31`). Keep only the candidate build and change its output. `correlia_flutter/lib/client.dart:12-29` already resolves the URL. `correlia_flutter/assets/config.json:1-3` serves development on 8080. |
| Prove the compiled bind. | #161 proves the unset loopback case (`P/test/native_image.py:205-218`). The wildcard test intercepts and rejects binds before any socket opens (`S/test/unit/production_bind_test.dart:15-48,51-69`). Keep both checks and add PC2. |
| Keep local access checks. | `E/test/network_test.dart:72-101` expects Host and Origin to reject a signed-in bearer. ADR 0049:31-44 gives production no peer, Host or forwarding-header authorization. Test the actual session, role, POST and browser-origin rules. Keep nonproduction policy tests intact. |
| Bring the demos behind sign-in. | The Chrome caller already signs in with a code and cookie (`E/test/browser.mjs:26-77`). The forms exercise first admin, invitation, role change and reconnect (`E/test/console_sign_in.mjs:334-395`). The separate M4 demo signs in its operator and prompts a viewer (`S/tool/demo/enrichment_demo.dart:465-477,563-571`). Retarget the package harness, not those policies. |
| Publish only two ports. | The optional sender uses host networking and a third host socket, and the receiving test calls it at 19093 (`E/bundle/compose.alertmanager.yaml:4-14`, `E/test/receive_test.dart:47-51`). Move the sender and its acknowledgement check inside the project. The demo inbox currently joins PostgreSQL (`E/bundle/compose.mail.yaml:3-12`). |
| Remove the offline controls. | Main has two relays, a socket volume and a shared namespace (`E/bundle/compose.yaml:33-37,68-73,95-99,117-144`), not a routing or filtering product. Delete the relays. Replace the test that requires no DNS (`E/test/network_probe.py:32-52`), not the external reachability check. |
| Use a dedicated database and require Engine 28.3.3. | `E/bundle/README.md:11` already explains the database requirement. Preserve it. `E/install-ci-docker.sh:4-11` checks exactly two newer pairs on hosted CI. The install path `E/bundle/setup:1-16` needs the daemon floor separately. |
| Retire the separate native fixture. | `P/test/compose.yaml:1-8,24-59` publishes nothing, shares loopback and uses different stock image digests from `E/bundle/compose.yaml:33-35,68-70`. Keep #149's native-tested multi-platform pins. LI9 and the all-private test must change with the fixture. |
| Add native CI. | `W/ci.yml:187-219,243-252,269-273` already gates a build, two Engine pairs and two native jobs. `W/evaluation-build.yml:4-7,33-44,64-93` builds two different products. Share the checked inputs, not a second workflow or a second image recipe. |
| Production rejects calls and always listens everywhere. | #161 already supports signed-in production and only the two literal addresses. `S/config/production.yaml:7-39` is no longer a template. `docs/adr/0049-local-production-listeners.md:15-44` supersedes the earlier mode restriction. Keep that policy and test the compiled image. |
| Mail is loopback-only and refuses STARTTLS. | #150 already selects remote submission on the **presence** of any remote-only key, even empty. Local mail accepts offered TLS. Remote port 465 starts with TLS, all others require STARTTLS. `S/lib/src/people/sign_in_mail.dart:44-78,85-139`. The 15-second deadline ends the wait, not the send (`:157-163`). No new transport, retry or cancellation. |
| Keep the evaluation project and move its data once. | Owner override S4 replaces that instruction, including the old milestone upgrade check. Main fixes the project to `correlia-eval` (`E/bundle/compose.yaml:1-2`) and checks old pins and schema versions in `E/bundle/upgrade-check.sql:1-63`. Neither belongs to a fresh production installation. |
| Reuse or repair old credentials and convert a flat sample. | `E/helper/credentials.go:31-59,212-240,288-319` generates development credentials and can append missing peppers. `E/helper/main.go:38-61` substitutes a digest. Start with complete production inputs instead. No conversion. |
| The whole upgrade fixture can go away. | `E/test/upgrade_test.dart:684-795` also exercises today's signed-in maintenance recipe. Keep that case and its shared helpers. The artificial schema 999 refusal in `E/test/lifecycle_test.dart:283-311` comes from the retiring SQL, not `S/lib/src/schema/schema_steps.dart:174-202`. Exercise an actual migration failure instead. |
| Move the HTTPS milestone and update the native folder wording. | `openspec/roadmap.md:157-175` already describes the folder, seven parts and #148. Release 0.1.0 waits for systemd under the owner's sequencing decision. No roadmap reordering or publication here. |

### Scope of review

Defend against connections from other machines, unauthorized clients and web pages, accidental secret disclosure, and a server or plugin acquiring root or writing outside its scratch space. Trust anyone with access to this machine, database, config or secrets. The one-time first-admin token remains in the server log by owner decision (`E/test/install.dart:241-252`), never in CI output. Protect release artifacts against substitution in part 6. The local browser must still have a session and the required role. No new application access policy.

The coordinator asks a different model family (Opus 5.6) what an experienced operator would set up and what can be deleted. Prefer a setting, a standard tool or a maintained library, in that order, over our own code. A blocker needs concrete steps that violate the brief or a spec, enable harm in that threat model today, or regress main. Record other notes once. Review fixes and their effects only after round one. Stop at two design or three code rounds and take unresolved blockers to the owner. Ask before adding machinery to address a finding. Review does not authorize implementation.

## Decisions

### D1: Publish on the host, listen on the bridge

- **Choice:** Use the project default bridge, normal NAT, direct routing off, no trusted external interfaces or routed gateway mode. Set `CORRELIA_LISTEN_ADDRESS=0.0.0.0` only on `correlia`, with quoted TCP mappings `127.0.0.1:18080:18080` and `127.0.0.1:18082:18082`. Keep the public URLs and sole allowed browser origin from production YAML. No host networking, IPv6 publication, Insights or management ports.
- **Rejected:** A private loopback namespace needs a forwarding pair and cannot make normal outbound connections. Wildcard host publication would expose sign-in.
- **Reversal cost:** high
- **Important:** yes, the owner chose the network boundary and the Engine floor.
- **Chosen by:** user

Check `docker version --format '{{.Server.Version}}'` at the start of `./setup`. Compare the numeric release tuple with 28.3.3, not strings or the CLI version. Stop with the minimum and detected version on failure or an unreadable version. State the prerequisite for every start, including after daemon changes. The supported x86-64 pairs remain the two in PK1's requirement. Do not edit the daemon or firewall. See Docker's [28.3.3 firewalld fix](https://docs.docker.com/engine/release-notes/28/#2833), [port publishing and direct routing](https://docs.docker.com/engine/network/port-publishing/) and [project networking](https://docs.docker.com/compose/how-tos/networking/).

Remove `inside-relay`, `host-relay`, the `relay-sockets` declaration, both mounts, cleanup, socket health branches and command dispatch (`E/helper/main.go:66-73`). Delete `E/helper/relay.go` and its three relay tests. Keep only the app's two HTTP probes. Use stock `curl` in the Debian image for `/startupz` and `/incidents`, checking 200 without redirects. Do not use `/readyz` for Compose health. Remove the Go HTTP transport along with the relay. Keep the offline preflight isolated because it needs only files.

### D2: Reach services by name

- **Choice:** Use stock PostgreSQL 16 and NATS with their shipped settings files on the bridge. Set `SERVERPOD_DATABASE_HOST=postgres`. Use `postgres:5432` for TCP `psql` and `nats:4222` for both stream setup and the bundled output. Use direct DNS for Icinga2, enrichment and external NATS. Keep existing HTTPS requirements and client trust settings.
- **Rejected:** Host ports plus host aliases could select a different database. A forwarder would duplicate client DNS, TLS and reconnect behavior.
- **Reversal cost:** medium
- **Important:** yes, service addresses and external reachability are owner requirements.
- **Chosen by:** user

Use `listen_addresses=*` and `host correlia postgres 0.0.0.0/0 scram-sha-256` on the default IPv4 bridge, with no other TCP grant. Keep `local all postgres peer` for operator commands inside the database container. Keep the image's SCRAM initialization. Change both the temporary passfile host and `psql -h` in `E/bundle/pg-ready:4-13` to `postgres`. Check the expected database and major by an authenticated TCP query. The initialization socket alone must not pass. **Correlia needs its own PostgreSQL server.** Another application's long write transaction can delay live lists. Keep that sentence and reason in the install guide. See [PostgreSQL 16 host authentication](https://www.postgresql.org/docs/16/auth-pg-hba-conf.html) and [password authentication](https://www.postgresql.org/docs/16/auth-password.html).

Set NATS `listen` to `0.0.0.0:4222`, no monitoring listener. Keep `/data` and the existing JetStream limits. Keep local PING/PONG health. Run `stream-init` on the bridge. `E/helper/broker.go:13-54` must create `CORRELIA_EVENTS` only when absent. Check exactly `correlia.v1.ev.>` and `correlia.v1.incident.>`, file storage, limits retention, acknowledgements, at least ten minutes of deduplication, no sealing, mirror or sources. Refuse mismatches without edits. See [NATS server settings](https://docs.nats.io/running-a-nats-service/configuration).

Use Compose completion and health conditions in order: preflight, database, NATS, stream check, `correlia` with migrations and role `all` in `production`. Keep direct dependency edges from the app to both stores for orderly shutdown. Never make an external destination a prerequisite. Preserve `init: true`, read-only root, no capabilities, no privilege gain, non-executable scratch, the fixed image user, `restart: 'no'`, log rotation and stop grace periods. Keep the image entrypoint with `command: [--mode, production]`. Run `bin/correlia-plugins verify` as the image user at the start of the existing `stream-init` job, then `exec` the stream command only on success. A failure prevents migration.

### D3: Keep the package and development console separate

- **Choice:** Drop `--dart-define=SERVER_URL=...` in `P/stage.sh`. After Flutter builds, write `{"apiUrl":"http://127.0.0.1:18080/"}` into `common/web/app/assets/assets/config.json`. Serve it at `/assets/assets/config.json`. Keep the source asset, development builds, `client.dart` and the M4 demo unchanged. Use signed-in callers and only the optional demo catcher in `network_mode: service:correlia`.
- **Rejected:** Editing the source asset would redirect development. An anonymous shortcut would defeat the authorization tests. Sharing the database namespace would separate the demo inbox from Correlia's loopback.
- **Reversal cost:** medium
- **Important:** yes, the owner specified the API address, demo and browser behavior.
- **Chosen by:** user

Start the catcher after Correlia, not the reverse. Bind it only on `127.0.0.1:1025` and `127.0.0.1:8025` there. Read its inbox with `docker compose exec -T mail wget` as in `E/test/console_sign_in.mjs:65-66`. Recreate it with the app if the app container changes. Use the same Compose file set throughout the demonstration. Do not publish 1025, 8025 or 19093.

Keep Alertmanager on the default bridge. Use `correlia:18082` for the existing hook path and retain its file bearer (`E/bundle/alertmanager.yaml:7-13`). Listen on its own loopback at 19093. Replace `E/bundle/send-example:4-7` with a targeted `up --no-deps --wait alertmanager` after the healthy app, then submit the sample to `/api/v2/alerts` via `exec -T alertmanager wget` in that container. Check acceptance by GET there too. Keep cluster peering off. A same-host sender still uses web on 127.0.0.1. A source bearer authorizes hooks, never console calls.

For a fresh demo, claim first admin with the setup token and code, then sign in as an admitted person. Never log the token, code, session or inbox. Only the bootstrap, code and documented public surfaces precede sign-in. Confirm `me/get` and the current role before list, member, queue or stream calls. Use the exact console origin, POST for both code methods and cookie mode plus credentials in the browser. Native harness clients use their own signed-in bearer. Recheck after reconnect. Verify sign-out, no protected data on a replayed old cookie, and no credentials in browser storage. Do not use `localhost` as an alias. Retain the separate M4 development demo's dynamic URL and viewer form (`S/tool/demo/test/browser_enrichment_demo_test.dart:17-52,219-284,531-541`).

### D4: Reuse the checked image and the existing jobs

- **Choice:** Stage once with `P/stage.sh`. Use `P/image.sh` and `P/check.py` for each native image. Let `E/build.sh` assemble the shipped files, image reference and local image archive from that build. Pass the checked inputs to the two native jobs and the saved x86-64 bundle to both Engine jobs. Exercise LP1 using only a test override of the same bundle.
- **Rejected:** A second Compose fixture would prove a different package. Rebuilding Dart per job would make the comparison between CPUs and Engine pairs ambiguous.
- **Reversal cost:** low
- **Important:** no, these are internal test and assembly choices under S3. They keep the same required job names and installation interface.
- **Chosen by:** agent

Use the tracked bundle inputs and `image-reference` substitution in `E/build.sh:50-58`, not a second Dockerfile or development YAML. Keep `pull_policy: never` and local `docker load`. Use the shipped format 3 sample pointing to `nats://nats:4222` and selecting the installed version, not a CPU checksum. Verify the served assets, both platform hashes, CLI verification as 10001, restricted plugin process and actual delivery. Keep archive inspections for CPU, modes and canaries (`P/test/image_inputs.py:222-275,315-332`). Retire `P/test/compose.yaml` and `P/test/ingest.yaml` only when these checks pass against the package. Update `P/test/probe.py:59-62` and `E/test/install.dart:297-311`: use the test project bridge and `nats`, or attach a one-off probe to that broker's network namespace for the existing loopback reader. Never attach to PostgreSQL to reach a broker.

Keep `W/evaluation-build.yml`'s checked candidate as the build input for the bundle job. Use the containerd store for the single-manifest OCI load (`P/image.sh:20-28`, `W/linux-image.yml:20-28`). Use `docker image save` for the x86-64 artifact. Keep the workflow's combined result and the caller's five separate results and `verified` outputs. On native jobs use the same bundle assembly with the local CPU image and no registry. Keep `contents: read`, pinned actions, no persisted credentials, no secrets and cleanup before success. Run the tests serially within each Engine job because they bind fixed ports. CI and local checks must never replace a listener to free a port.

### D5: Keep production data separate from day one

- **Choice:** Give the bundle its own fixed project and keep its data in project-scoped PostgreSQL and JetStream volumes. A clean production install creates all credentials once. Every subsequent setup validates them without changing them. Preserve them on production upgrades.
- **Rejected:** Reusing the evaluation project could attach or replace old containers and volumes before any migration code ran. Silently resetting production at an update would lose incidents and accounts.
- **Reversal cost:** high
- **Important:** yes, the owner requires a clean start, distinct identity and retention from 0.1.0.
- **Chosen by:** user

Use `name: correlia-production` with the existing project anchor and `postgres-data` and `nats-data` keys, no global volume names, aliases or external volumes. That yields `correlia-production_postgres-data` and `correlia-production_nats-data`. Keep the resolved-name checks (`E/helper/main.go:89-116`, `E/bundle/setup:15-29`) before writing files. Read only the two production volume names. Reject project overrides at setup and preflight. Use a fresh folder, not the old folder with its Compose overrides or `.env`. Never run commands against `correlia-eval`, including orphan cleanup. A running evaluation owns its ports. Production reports the conflict and leaves it running. An explicit `-p` can make Compose replace containers before preflight, so never use it in installation instructions. Tests substitute their own random project anchor in a private copy before any `up`.
**Install instructions:** State “There is no upgrade path from the evaluation bundle. Install production in a new, empty folder.” Leave old files, containers, networks and volumes alone. Load the local image, run `./setup` as folder owner, select exactly one mail file for first-admin setup, then `up --wait` using the base and selected file. Use that same file list for stop, down and up. No `down -v`. Serve `http://127.0.0.1:18082/first-admin`. Preserve the existing guarded edit flow for sources and rules (`E/bundle/README.md:56-63`).
**Production updates from 0.1.0:** Pause senders. Confirm Docker context, project, both volumes and installed version. Stop writers and dependencies cleanly. Save the matching image, shipped files, settings, `ingest.yaml`, `.private` and both complete stopped volumes together in a protected location. Use read-only volume mounts, standard `tar` preserving numeric owners and modes, and check both archives are readable and complete before proceeding. Follow [PostgreSQL's stopped-cluster backup rules](https://www.postgresql.org/docs/16/backup-file.html). Replace only shipped files with a compatible release. Keep the same project and volumes. Recheck setup, migrations, sign-in, a known incident and retained delivery before resuming senders. On failure stop, preserve the current set, verify both backups before restoring either and restore the whole matching set offline. Never run older binaries against newer state. No speculative release converter, schema gate, historical rehearsal or full recovery guide in this part.
**Delete only evaluation machinery:** Remove `upgrade-check.sql`, `start-correlia`, the `plugin-digest` and `upgrade-inputs` commands, the flat digest receipt, placeholder substitution, old pin parsing, `errBeforeSignIn`, `addSignInKeys` and corresponding tests. Remove `E/test/build-previous.sh`, the earlier-image builds, download and loads, `CORRELIA_EVAL_PREVIOUS_BUNDLES` and their CI artifact (`W/evaluation-build.yml:48-62`, `W/evaluation-verify.yml:47-57,66-72`). Remove the seven historical upgrade tests and their private helpers. Run the signed-in maintenance test without the old fixture in the Engine jobs. Retain `dead-letters` and its failure semantics. The recipe signs in, prompts privately and signs out, which `curl` alone does not do (`E/bundle/dead-letters:1-37`). Do not delete the general server's format 1/2 parsing, unversioned snapshots or historical schema steps (`S/lib/src/ingest/bootstrap.dart:259-282,416-435,608`, `S/lib/src/schema/schema_steps.dart:174-224`). Those contracts also serve non-Compose clients, including the independent demo's plugin digest (`S/tool/demo/enrichment_demo.dart:231-234,526-537`).
### D6: Stage only the server's runtime inputs

- **Choice:** Keep setup under the installing user. Use the existing offline preflight as the sole elevated copy step for fresh production inputs. Put owner-only copies in one project-scoped runtime volume mounted read-only by the image user. No source file changes.
- **Rejected:** A host bind keeps the installer's UID. Compose file-backed secrets cannot remap bind ownership. Running the server as root or opening the permissions would violate the image and private-file requirements.
- **Reversal cost:** medium
- **Important:** yes, the owner approved the restricted image user and private runtime ownership. This copies only production inputs, never an old installation.
- **Chosen by:** user

Use the shipped `ingest.example.yaml` directly in setup, with `format_version: 3`, the current installed version and both event and incident output enabled. Keep the checks in `E/helper/credentials.go:90-210,276-335`: folder owner, locked non-overwriting setup, bounded regular files, real distinct values, password agreement, source bearer and import consistency, and original key. Require only `production:` with database, service secret and both peppers. Refuse a `development:` file, even one containing both peppers. Reject a partial set even if no volume exists. No recovery by regeneration.
Run preflight as `0:0` with no network or privileged mode, a read-only install bind and write access only to the derived `runtime` volume. Use ordinary `install -d` and `install -m 0600 -o 10001 -g 10001` after validation, not a second file-copy implementation. Set the runtime directory to `10001:10001` and 0700. Copy `passwords.yaml`, `storage.key`, `secrets.json` and the validated regular `ingest.yaml` only, plus the selected SMTP input under D7. Mount at `/run/correlia` in the app. Use the image's existing password symlink and set the three ingestion paths there. Do not mount the install folder in the app. Give PostgreSQL and Alertmanager only their respective read-only source files, with no auto-created bind directories. PostgreSQL uses `POSTGRES_PASSWORD_FILE` at initialization. Regenerate the derived volume contents on each full start, not on a bare container restart. Require stop, down and up after edits. An interrupted or failed preflight blocks the stack. Repeat from the originals. Never treat the runtime copy as a backup.
### D7: Keep mail selection out of the base file

- **Choice:** Use `compose.smtp.yaml` for real submission, `compose.mail.yaml` for the local demo, neither for a server without codes. Require the four nonsecret inputs in the SMTP overlay. Supply the fifth, the path to the password, inside the container. Store the password only in the installer's private file and its runtime copy.
- **Rejected:** A shared environment list or default-empty interpolation selects remote submission unintentionally. A password environment variable would expose the password in inspection and configuration output.
- **Reversal cost:** medium
- **Important:** yes, the owner chose the visible file interface and required nonblank settings.
- **Chosen by:** user

Delete `E/bundle/compose.yaml:108-109`'s demo defaults. Pass **no** SMTP keys from the base. The demo sets just `CORRELIA_SMTP_PORT=1025` and `CORRELIA_SMTP_SENDER=correlia@localhost`. In the real file use [required Compose interpolation](https://docs.docker.com/reference/compose-file/interpolation/) `${VAR:?message}` for `CORRELIA_SMTP_HOST`, `CORRELIA_SMTP_PORT`, `CORRELIA_SMTP_SENDER` and `CORRELIA_SMTP_USERNAME`. Share this map with preflight to refuse whitespace-only inputs before starting the app. Fix `CORRELIA_SMTP_PASSWORD_FILE` to `/run/correlia/smtp.password`, not a host environment value. Never pass a password through interpolation. The supported file sets are base alone, base plus demo, or base plus SMTP. Never combine both overlays.
Use `.private/smtp.password` in SMTP mode only. Remove any derived password **before** staging, even when changing to demo or no mail. Reuse the private-file check for owner, regular non-link file, 0600 and 4096-byte bound. Omit a missing or unsafe copy so the server reports `CORRELIA_SMTP_PASSWORD_FILE` and disables mail, not Correlia. Treat storage or permission failures writing or clearing runtime files as preflight failures. The server validates the one ASCII line, preserves spaces, checks the sender and port, and never falls back (`S/lib/src/people/sign_in_mail.dart:86-156`). Distinguish invalid Compose input from runtime errors. A working mail server is necessary to sign in, not to boot. No login, code or password in diagnostics. After a password change recreate the stack to refresh the copy. Keep the production instructions in `E/bundle/README.md`, with links from `README.md:30-32`, `docs/sign-in.md:31,233-251` and `P/README.md:3,44-55,67`.
### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Package | One bridge stack | Parallel pilot | high | yes | user |
| S2 | Access | Signed-in, local | Remote or bypass | high | yes | user |
| S3 | Proof | Native shipped image | Unit-only | medium | yes | user |
| S4 | Installation | Empty production, preserve later | Evaluation move | high | yes | user |
| S5 | Mail | Separate SMTP file | Shared defaults | medium | yes | user |
| D1 | Bind | Wildcard inside, loopback outside | Relays | high | yes | user |
| D2 | Dependencies | Service names and direct connections | Host aliases and proxies | medium | yes | user |
| D3 | Browser | Packaged runtime asset and real sessions | Shared dev asset or exemption | medium | yes | user |
| D4 | CI | One staged input, shared assembly | Duplicate fixture | low | no | agent |
| D5 | Durability | Separate stable project | Reuse evaluation | high | yes | user |
| D6 | Server files | Restricted preflight copies | Relax file modes | medium | yes | user |
| D7 | Submission | Explicit settings and password file | Empty interpolation | medium | yes | user |

## Assumptions

- **A1:** The pinned Alertmanager `wget` supports POST with a JSON header. `E/bundle/compose.alertmanager.yaml:26-28` exercises GET only. Check this in the real sender test before removing the old path. If unavailable, use stock `curl` from the app container to a bridge-only sender listener, never a new host binding. Depends on it: D3.
- **A2:** The two disposable Engine runners expose Docker's bridge drop counters to the existing namespace test. No live daemon inspection during planning. Verify on both jobs. A missing observation fails the proof, not an excuse to accept a timeout. Depends on it: D1 verification.

## Carried constraints

- **C1:** The container may bind both ports on all IPv4 interfaces only behind local publication. Kind: invariant. Destination: spec: specs/process-roles/spec.md → Requirement: Local production listeners
- **C2:** Host publication does not restrict outbound connections. Kind: invariant. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: Publish locally and connect out through the production bridge
- **C3:** Cookies can reach a hostile local listener on another port until HTTPS. Kind: deliberate gap. Destination: ADR 0049
- **C4:** Test packages use only their own broker. Kind: invariant. Destination: spec: specs/workspace-tooling/spec.md → Requirement: Tests use only their own NATS server
- **C5:** Preserve only the production installation across updates. Kind: invariant. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: Keep the install identity stable
- **C6:** Unselected mail keys must be absent, not empty. Kind: invariant. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: Select one mail destination

## Diagrams (FULL)

T1. Only Docker publishes host ports.

```mermaid
flowchart LR
  Browser -->|127.0.0.1 ports 18080 and 18082| App[Correlia]
  Alertmanager -->|hook on 18082| App
  App -->|postgres:5432| PG[PostgreSQL]
  App -->|nats:4222| JS[JetStream]
  App -->|loopback only| Demo[Optional inbox]
  App -->|DNS and direct TLS| Destination
```

T2. Service state, not a new controller.

```mermaid
stateDiagram-v2
  Stopped --> Starting: manual up
  Starting --> Failed: dependency or bind failure
  Starting --> Serving: startup and web answer
  Serving --> Pressure: storage watermark
  Pressure --> Serving: space available
  Serving --> Stopped: stop or exit
  Pressure --> Stopped: stop or exit
  Failed --> Starting: operator repairs and starts
```

T3. Shutdown during delivery.

```mermaid
sequenceDiagram
  Compose->>App: SIGTERM
  App->>Broker: Finish in-flight publish
  alt Acknowledged
    Broker-->>App: Ack
    App->>Database: Record delivery
  else No ack
    App->>Database: Leave work recoverable
  end
  App-->>Compose: Exit
  Compose->>Broker: Stop
  Compose->>Database: Stop
```

T4. Browser boundary.

```mermaid
sequenceDiagram
  Browser->>Web: GET /incidents and runtime config
  Browser->>API: POST code requests from web origin
  API-->>Browser: HttpOnly cookie on success
  Browser->>API: Confirm person with cookie mode
  API-->>Browser: Current role
  Browser->>API: Authorized snapshot and live subscription
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Host bindings | Docker | Running service | Release on stop, fail on conflict | Live port mappings |
| Packaged API URL | Stage build | Image | Rebuild image | Served config asset |
| Incidents, roles and sessions | Correlia via PostgreSQL | Across starts | Existing lifecycle and revocation | Dedicated database |
| Stream and retained records | JetStream | Across starts | Initialize absent stream only | Broker store |
| Demo messages | Demo catcher | Demo container | Discard on removal | Private inbox |
| Production inputs | Installer and initial setup | Across releases | Explicit edits or matching restore | `.private` and `ingest.yaml` |
| Restricted copies | Preflight | Derived on full startup | Rebuild before serving | Original production files |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Engine, missing image or occupied port | Setup or Compose exits nonzero, no alternate bind | Correct prerequisite or free port | Manual | Operator sees version, image or port |
| Database or stream | App stays down | Repair intended dependency | Recheck, never reset | Health output or stream-init exit |
| Migration or app | No successful readiness | Correct failure and start manually | Existing migration rules | Compose status and sanitized logs |
| Output unavailable | Local stack can start, delivery remains observable | Existing delivery policy | Existing identity and deduplication | Signed-in operator |
| Demo inbox unavailable | No usable code | Start demo inbox, request a new code | No auth bypass | Operator and user |
| SMTP configuration or transport | Empty substitution blocks Compose. Runtime error disables sending or fails the attempt. | Correct settings, recreate, request fresh code | Never resend automatically | Compose or sanitized server log |
| Private inputs | No generation over existing data, no startup on partial copy | Restore originals, repeat preflight | Yes | File or field name only |

## Resource Bounds (FULL)

| Queue / buffer / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Service logs | 2 files of 5 MB per service | Rotate | None | Shorter history, same cap |
| JetStream | 64 MiB memory, 1 GiB file | Publish can fail, retain delivery work | Existing client policy | More retries, no new buffer |
| Stream setup | One connection, one stream | Exit nonzero | 4 s connect, 10 s operation | No fan-out |
| Stop | App and NATS 120 s, PG 60 s | Docker can kill overdue process | Per service | Test a held delivery, not a throughput threshold |
| Browser and CI | One project per fixed port pair per host | Refuse collision | Generous hang guards only | Separate runners, not extra listeners |
| Private inputs | 512 KiB imports, 1 MiB ingest, 4096 B password files | Reject oversized core input, disable invalid mail | Startup read | Fixed allowlist, no directory walk |
| SMTP submission | One attempt per request | Existing demand limits only | 15 s wait, no cancellation | Existing stall risk, leave remote access off until #148 |

## Flow & State Gaps (FULL)

Compose may reserve ports before migration succeeds. Never treat a mapping or a TCP handshake as readiness. Hold database and stream setup separately and assert that the app cannot serve. Fail closed on wrong DB credentials, an incompatible stream or migration refusal. At pressure, `/startupz` and web must still answer, `/readyz` and webhook admission report pressure, and a signed-in reader can read stored incidents. Stop writers before dependencies. Preserve the existing queue retry path. A restart is a manual Compose operation, not a restart policy or supervisor.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Bridge, DNS, publishing, ordering, health, log rotation | Stock Compose and stock images | Docker supplies them | A supported pair violates a tested requirement |
| `setup` version comparison | Extend existing script only | Compose has no minimum server release field | Docker adds a daemon version constraint |
| Go setup and preflight | Reuse existing YAML and filesystem checks, stock `install` for the copy | Compose cannot generate and cross-check matching private inputs or change a file bind's UID | A stock implementation can meet the same ownership and validation rules |
| Backup and submission | Standard offline volume archive, existing mail client | No conversion service, backup daemon or SMTP wrapper required | Future release compatibility requirements |
| `pg-ready` | Retain | `pg_isready` does not prove credentials, database or major | Stock equivalent performs that query without disclosing secrets |
| `stream-init` | Retain existing `nats.go` command | A PONG does not verify subjects, retention or deduplication. Reconfiguration could change another stream contract. | A stock declarative check creates only when absent and otherwise refuses all mismatches |
| `send-example` | Keep one command | Compose starts Alertmanager but does not POST a sample | Existing sender supplies the same real alert on demand |
| Build, image inspection and test probes | Reuse existing scripts | Compose cannot check ELF targets, actual server socket ownership, browser sessions or matching retained records | Stock tools provide the same evidence |
| Relays, filters, routes, forwarders, custom hosts, BPF or RHEL proxy settings | No | The approved deployment uses normal NAT and DNS | A changed owner boundary |

## Risks / Trade-offs

- Direct routing, host networking or a different firewall policy can expose the bridge. State the supported daemon assumptions and test one routed peer. Never claim to secure a modified host.
- The Docker host and project members can reach bridge addresses. They are trusted. Publishing to loopback is not protection against another process on this server.
- `console-actor-emails` may also touch `E/test/browser.mjs`, `E/test/console_sign_in.mjs`, `docs/sign-in.md`, `openspec/architecture.md`, `openspec/specs/workspace-tooling/spec.md` or `W/ci.yml`. Reconcile on main before applying. Preserve its visible actor expectations. No Flutter or operator-console spec edit is needed here.

## ADRs

- **In force, constraining this change:** 0014, 0044, 0045, 0046, 0047, 0048 and 0049. ADR 0044's offline namespace conflicts with D1 by design.
- **To record during apply:** Supersede 0044 with the next free ADR number. Describe the stock bridge, local publication and supported Engine boundary. Update `openspec/architecture.md:93-109,355-362` and the ADR links. Add the following consequence to `docs/adr/0049-local-production-listeners.md` under the owner's 2026-12-24 instruction. Leave the decision unchanged.

> Cookies are not tied to a port. A hostile process on this server can get a signed-in person to open its own port on `127.0.0.1`. The browser then sends that process the session cookie. The owner accepts this risk until HTTPS because we do not defend against anyone with access to the server.
