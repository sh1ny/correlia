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

Scope and approval status: [proposal](proposal.md). See the [test map](test-map.md) for proof details. The coordinator's Opus 5.6 review of 1675b9a03e on 2026-12-25 returned REVISE. Round 2 checks the fixes only. The owner chose an empty install and a separate SMTP file and closed Q1–Q3 on 2026-12-25.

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
- **Reversal cost:** medium
- **Important:** no, the approved packaging plan sets the Engine floor and S1 fixes the boundary. The mapping and checks implement those constraints.
- **Chosen by:** agent

Check `docker version --format '{{.Server.Version}}'` at the start of `./setup`. Compare the numeric release tuple with 28.3.3, not strings or the CLI version. Stop with the minimum and detected version on failure or an unreadable version. State the prerequisite for every start, including after daemon changes. The supported x86-64 pairs remain the two in PK1's requirement. Do not edit the daemon or firewall. See Docker's [28.3.3 firewalld fix](https://docs.docker.com/engine/release-notes/28/#2833), [port publishing and direct routing](https://docs.docker.com/engine/network/port-publishing/) and [project networking](https://docs.docker.com/compose/how-tos/networking/).

Remove `inside-relay`, `host-relay`, `relay-sockets`, their mounts, cleanup and socket checks, Go HTTP transport, command dispatch, `E/helper/relay.go` and its three tests. The pinned Debian base lacks `curl`. Install it in `P/Dockerfile:4` instead of `postgresql-client` once `start-correlia` goes. Remove `psql --version` from `P/test/native_image.py:173`. The Compose health check uses `curl` on local `/startupz` and `/incidents` and checks HTTP 200 without following redirects. Never use `/readyz` for this check.

### D2: Reach services by name

- **Choice:** Set `SERVERPOD_DATABASE_HOST=postgres` and use `nats:4222` for stream setup and the bundled output. Keep normal DNS, HTTPS requirements and trust settings for external destinations.
- **Rejected:** Host aliases could select a different database. A forwarder would duplicate client DNS, TLS and reconnect behavior.
- **Reversal cost:** medium
- **Important:** no, the stock services meet S1 without custom access or health scripts.
- **Chosen by:** agent

**Correlia needs its own PostgreSQL server.** Another application's long write transaction can delay live lists. Keep that sentence and reason in the guide. Stock PostgreSQL 16 already listens on the bridge and requires SCRAM for host connections. Remove `pg-hba.conf`, `pg-ready`, the command override, init arguments, their mounts and health tmpfs. Use `pg_isready -h 127.0.0.1 -U postgres -d correlia` inside PostgreSQL. Temporary socket-only initialization cannot pass. This checks TCP readiness, not login. Correlia must authenticate. Run operator and test `psql` only inside PostgreSQL. See [pg_isready](https://www.postgresql.org/docs/16/app-pg-isready.html).

Set NATS `listen` to `0.0.0.0:4222`, no monitoring listener. Keep `/data`, the store caps and local PING/PONG health. Run `stream-init` on the bridge. `E/helper/broker.go:13-54` creates `CORRELIA_EVENTS` only when absent. Set `MaxBytes: 900 * 1024 * 1024` and `Discard: jetstream.DiscardOld` on creation. Require both values on an existing stream, alongside exactly `correlia.v1.ev.>` and `correlia.v1.incident.>`, file storage, limits retention, acknowledgements, at least ten minutes of deduplication, no sealing, mirror or sources. Refuse mismatches without edits. See [NATS server settings](https://docs.nats.io/running-a-nats-service/configuration) and [stream limits](https://docs.nats.io/nats-concepts/jetstream/streams).

Use Compose health and completion conditions in order: database, NATS, stream check, `correlia` with migrations and role `all` in `production`. Keep direct app dependencies on both stores for shutdown. No external destination gates startup. Preserve `init: true`, read-only root, no capabilities, no privilege gain, non-executable scratch, the fixed image user, log rotation and stop grace periods. Keep the image entrypoint with `command: [--mode, production]`. Keep `restart: 'no'` on every service, with no switch to override it. Run only stream setup in the job. The server checks plugin bytes at launch. Keep CLI verification in native tests, not in startup.

### D3: Keep the package and development console separate

- **Choice:** Drop `--dart-define=SERVER_URL=...` in `P/stage.sh`. After Flutter builds, write `{"apiUrl":"http://127.0.0.1:18080/"}` into `common/web/app/assets/assets/config.json`. Serve it at `/assets/assets/config.json`. Keep the source asset, development builds, `client.dart` and the M4 demo unchanged. Use signed-in callers and only the optional demo catcher in `network_mode: service:correlia`.
- **Rejected:** Editing the source asset would redirect development. An anonymous shortcut would defeat the authorization tests. Sharing the database namespace would separate the demo inbox from Correlia's loopback.
- **Reversal cost:** medium
- **Important:** no, this uses the existing runtime URL and session contract under S2.
- **Chosen by:** agent

Start the catcher after Correlia. Bind it only on `127.0.0.1:1025` and `127.0.0.1:8025` there. Read its inbox with `docker compose exec -T mail wget` as in `E/test/console_sign_in.mjs:65-66`. If the app restarts or changes namespace, run `up -d --force-recreate --no-deps mail` with the same demo file list. Do not publish 1025, 8025 or 19093.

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

- **Choice:** Set `name: correlia-production` and let Compose scope `postgres-data` and `nats-data`. Omit the project anchor, name validators and override tests. No global volumes or aliases.
- **Rejected:** An override guard cannot prevent Compose replacing containers before the guard runs. Reusing the evaluation name risks adopting old data.
- **Reversal cost:** medium
- **Important:** no, these names implement S4. The owner chose retention, not the file layout or backup commands.
- **Chosen by:** agent

**Install:** "There is no upgrade path from the evaluation bundle. Install production in a new, empty folder." Leave its files, containers and volumes alone. No `-p`, `COMPOSE_PROJECT_NAME`, `.env` copied from another install or overrides. These can defeat the separation. An occupied port stops startup. Never remove another listener or use `down -v` on an install. Load the local image, run `./setup` as folder owner, select one mail file for first admin and run `up -d --wait`. Keep the same file list for each operation. Open `http://127.0.0.1:18082/first-admin`. Preserve the source and rule edit procedure (`E/bundle/README.md:56-63`) with the permissions in D6.

**Production updates from 0.1.0:** Pause senders. Only if the release changes `output-nats`, finish pending work and repair and replay dead letters using the old release. Read the active revision and snapshot ID. Check both counts inside PostgreSQL before stopping and again with Correlia stopped to catch late work:

```sql
SELECT (SELECT count(*) FROM raw_inbox WHERE status = 'pending') AS pending,
       (SELECT count(*) FROM outbox WHERE output_kind = 'plugin'
          AND status IN ('queued', 'delivering', 'dead')) AS unfinished;
```

If either count is nonzero, finish on the old stack. Do not discard work. The image ships one version, and retained work pins the old executable. This is a guide step only. No script, gate or converter.

Stop the stack cleanly. Save one private `tar` outside the install with both stopped volumes (`correlia-production_postgres-data`, `correlia-production_nats-data`) and the folder including image archive, settings and hidden files. Preserve numeric owners and modes. List and check all three parts before replacing only shipped files. For a changed plugin, edit the retained `ingest.yaml`: set the new output version, next `revision` and recorded `expected_active_snapshot`. Load the image, `up -d --wait`, verify sign-in, incident and delivery, resume senders. Restore offline in reverse into empty destinations with the matching image, never older binaries on newer data. See [PostgreSQL physical backups](https://www.postgresql.org/docs/16/backup-file.html).

**Delete evaluation machinery:** Remove `upgrade-check.sql`, `start-correlia`, the flat digest receipt and substitution, previous builds, `E/test/build-previous.sh`, `CORRELIA_EVAL_PREVIOUS_BUNDLES`, previous artifacts, downloads and loads (`W/evaluation-build.yml:48-62`, `W/evaluation-verify.yml:47-57,66-72`). Remove seven historical cases and their private helpers. Retain signed-in maintenance, `dead-letters` and its failure semantics. It prompts privately, signs in and signs out, which `curl` alone does not do. Leave the general server's format 1/2 parsing, unversioned snapshots and historical schema steps (`S/lib/src/ingest/bootstrap.dart:259-282,416-435,608`, `S/lib/src/schema/schema_steps.dart:174-224`). Other clients use them, including the independent demo (`S/tool/demo/enrichment_demo.dart:231-234,526-537`).

### D6: Give the server its files once

- **Choice:** Replace Go setup and the startup copy with a short Bash `setup`, one ownership change and read-only binds. Keep only `stream-init` in the Go helper. Remove credential generation, validation, repair, dispatch and unused dependencies and tests.
- **Rejected:** Rechecking or copying every file at each start adds a root service and a volume. Compose file-backed secrets cannot remap bind ownership.
- **Reversal cost:** medium
- **Important:** no, this implements the requested one-time setup. The owner did not select the script or mounts.
- **Chosen by:** agent

Use the installer's Bash and Linux coreutils with `set -euo pipefail` and `umask 077`. For a new install check the exact production volume names against a successful `docker volume ls` before writing. Use the default project or the test harness's `COMPOSE_PROJECT_NAME` for those names. Either existing volume blocks fresh credentials. Report the volume and direct the operator to restore matching files. Repeated setup with `.private/server`, both companion files and `ingest.yaml` leaves them alone. Never claim to inspect the contents of the 0700 directory as the installer. Refuse a partial layout. Create `.private` exclusively and install `ingest.yaml` last so interrupted setup cannot silently regenerate keys.

Generate independent 32-byte values from `/dev/urandom` in unpadded base64url. Use shell builtins for secret output, no secrets in external arguments or exported variables. In `.private/server/` write `passwords.yaml` with only `production:` and its database password, service secret and two peppers, `secrets.json` with the sample's bearer reference, and `storage.key`. Write the matching `.private/postgres.password` and `.private/alertmanager.bearer` separately. Use the loaded image once, `docker run --rm --pull never --network none --user 0:0 --entrypoint chown`, binding only the new server directory for `-R 10001:10001`. Keep directory mode 0700 and file modes 0600. Install the nonsecret format 3 sample as installer-owned, readable `ingest.yaml` (0644). No privileged container.

Bind `.private/server` at `/run/correlia:ro` and `ingest.yaml` at `/etc/correlia/ingest.yaml:ro`. Keep the image password symlink, set both private ingestion paths under `/run/correlia` and the public config path separately. Bind only the matching companion file read-only for PostgreSQL (`POSTGRES_PASSWORD_FILE`) and Alertmanager. Disable automatic host path creation. No install-folder mount, preflight or runtime volume. Later edits to server secrets require `sudo` and the same owner and modes. Recreate affected services after replacing file binds, without `down`.

The server checks private import and key ownership and mode (`S/lib/src/ingest/private_bootstrap_file.dart:50-125`). PostgreSQL may initialize before a bad app credential fails. PK9 and B3 now require failure before serving, not before database initialization. PK21 keeps nonreplacement after interruption, not diagnosis of individual files. No password comparison, sample detector or repeated pepper validation in setup.

### D7: Keep mail selection out of the base file

- **Choice:** Use `compose.smtp.yaml` for real submission, `compose.mail.yaml` for the demo, neither for a server without codes. Bind the real password only in the SMTP service configuration.
- **Rejected:** Empty interpolation can select remote submission. A password environment variable exposes it to inspection.
- **Reversal cost:** medium
- **Important:** no, S5 fixes the choice of a separate file. The substitutions and mount implement the existing mail rules.
- **Chosen by:** agent

Pass no SMTP keys from the base. The demo sets just `CORRELIA_SMTP_PORT=1025` and `CORRELIA_SMTP_SENDER=correlia@localhost`. In the real file use [required Compose interpolation](https://docs.docker.com/reference/compose-file/interpolation/) `${VAR:?message}` for `CORRELIA_SMTP_HOST`, `CORRELIA_SMTP_PORT`, `CORRELIA_SMTP_SENDER` and `CORRELIA_SMTP_USERNAME`. Missing or empty values stop Compose. The existing server rejects whitespace-only settings. Never combine both overlays. The guide tells the operator to keep these four settings in `.env` in the installation folder, each value in single quotes, never the password. Compose reads the file on every command, so the restart command in Q1 also works in a new shell after a reboot.

Create `.private/smtp.password` as a regular file, mode 0600, `sudo chown 10001:10001 .private/smtp.password`. Bind it read-only at `/run/smtp.password` with `create_host_path: false` and set `CORRELIA_SMTP_PASSWORD_FILE` to that path. The base and demo never see it. No interpolation of the password itself. Missing bind source stops Compose. Invalid mounted credentials disable mail only. The server names the setting, never its value, checks one ASCII line and never falls back (`S/lib/src/people/sign_in_mail.dart:86-156`). Use `sudo` for later edits and recreate Correlia after replacing the file. Keep instructions in `E/bundle/README.md`, with links from `README.md:30-32`, `docs/sign-in.md:31,233-251` and `P/README.md:3,44-55,67`.

### Q1: Start by hand after a reboot or crash

- **Choice:** "No, I start it by hand" (owner, 2026-12-25). Keep PK19 and case 12 unchanged.
- **Rejected:** The reviewer recommended `unless-stopped` for PostgreSQL, NATS and Correlia to restore service automatically. The owner chose manual recovery and accepts the interruption.
- **Reversal cost:** low
- **Important:** yes, alert intake stops until someone restarts the stack.
- **Chosen by:** user

Put this warning and the commands in the install guide: After a host reboot, a Docker restart or a Correlia crash, Correlia takes no alerts until you start it. From the installation folder, repeat the command for the same Compose files and settings you used at install:

| Installation | Command |
|---|---|
| Authenticated mail | `docker compose -f compose.yaml -f compose.smtp.yaml up -d --wait` |
| Demo mailbox | `docker compose -f compose.yaml -f compose.mail.yaml up -d --wait` |
| No mail | `docker compose -f compose.yaml up -d --wait` |

### Q2: Keep the newest 900 MiB in JetStream

- **Choice:** "Yes, keep the newest 900 MiB" (owner, 2026-12-25). The guide must say that the bundled stream drops the oldest messages first to keep the newest 900 MiB. This does not affect incidents in PostgreSQL.
- **Rejected:** Without a stream limit, the 1 GiB store eventually refuses new messages until manual cleanup.
- **Reversal cost:** high
- **Important:** yes, consumers cannot recover evicted messages from the stream.
- **Chosen by:** user

### Q3: Keep one pull request

- **Choice:** "Yes, keep it whole" (owner, 2026-12-25). Allow this change to exceed 4,000 hand-written lines because about 3,500 lines are deletions.
- **Rejected:** Dividing the work would delay removal of obsolete packaging or leave an intermediate installation to support.
- **Reversal cost:** low
- **Important:** yes, the exception applies only to this estimate. Stop if the build grows by half.
- **Chosen by:** user

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Package | One bridge stack | Parallel pilot | high | yes | user |
| S2 | Access | Signed-in, local | Remote or bypass | high | yes | user |
| S3 | Proof | Native shipped image | Unit-only | medium | yes | user |
| S4 | Installation | Empty production, preserve later | Evaluation move | high | yes | user |
| S5 | Mail | Separate SMTP file | Shared defaults | medium | yes | user |
| D1 | Bind | Wildcard inside, loopback outside | Relays | medium | no | agent |
| D2 | Dependencies | Service names and stock checks | Host aliases and proxies | medium | no | agent |
| D3 | Browser | Packaged runtime asset and real sessions | Shared dev asset or exemption | medium | no | agent |
| D4 | CI | One staged input, shared assembly | Duplicate fixture | low | no | agent |
| D5 | Durability | Separate stable project | Reuse evaluation | medium | no | agent |
| D6 | Server files | One ownership change, read-only binds | Startup copies | medium | no | agent |
| D7 | Submission | Required values and separate file bind | Empty interpolation | medium | no | agent |
| Q1 | Restart | Manual on every service | `unless-stopped` | low | yes | user |
| Q2 | Stream | Newest 900 MiB | Fill the store | high | yes | user |
| Q3 | Size | One PR, deletion exception | Separate changes | low | yes | user |

## Assumptions

- **A1:** Round 1 confirmed the pinned Alertmanager's `wget` can POST JSON and read the alert back. Case 22 exercises that path on both supported pairs. Depends on it: D3.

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
  Serving --> Stopped: stop, crash or reboot
  Pressure --> Stopped: stop, crash or reboot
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
| Stream and retained records | JetStream | Across starts | Create only when absent, evict oldest above 900 MiB | Broker store |
| Demo messages | Demo catcher | Demo container | Discard on removal | Private inbox |
| Production inputs | Installer and initial setup | Across releases | Explicit edits or matching restore | `.private` and `ingest.yaml` |
| Server secrets | UID 10001 after setup | Across releases | Privileged edit or matching restore | `.private/server` and optional `.private/smtp.password` |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Engine, missing image or occupied port | Setup or Compose exits nonzero, no alternate bind | Correct prerequisite or free port | Manual | Operator sees version, image or port |
| Database or stream | App stays down | Repair intended dependency | Recheck, never reset | Health output or stream-init exit |
| Migration or app | No successful readiness | Correct failure and start by hand | Existing migration rules | Compose status and sanitized logs |
| Output unavailable | Local stack can start, delivery remains observable | Existing delivery policy | Existing identity and deduplication | Signed-in operator |
| Demo inbox unavailable | No usable code | Start demo inbox, request a new code | No auth bypass | Operator and user |
| SMTP configuration or transport | Empty substitution blocks Compose. Runtime error disables sending or fails the attempt. | Correct settings, recreate, request fresh code | Never resend automatically | Compose or sanitized server log |
| Private inputs | No generation over existing data, missing bind or unusable core input blocks service | Restore matching files and recreate | Yes | File, stage or field name only |

## Resource Bounds (FULL)

| Queue / buffer / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Service logs | 2 files of 5 MB per service | Rotate | None | Shorter history, same cap |
| JetStream | 64 MiB memory, 1 GiB file store, 900 MiB stream | Drop oldest stream messages, leave PostgreSQL incidents intact | Existing client policy | Shorter history at the same byte limit |
| Stream setup | One connection, one stream | Exit nonzero | 4 s connect, 10 s operation | No fan-out |
| Stop | App and NATS 120 s, PG 60 s | Docker can kill overdue process | Per service | Test a held delivery, not a throughput threshold |
| Browser and CI | One project per fixed port pair per host | Refuse collision | Generous hang guards only | Separate runners, not extra listeners |
| Startup inputs | 512 KiB imports, 64 KiB ingest, 4096 B SMTP password | Reject oversized ingest inputs, disable invalid mail | Startup read | Server bounds reads |
| SMTP submission | One attempt per request | Existing demand limits only | 15 s wait, no cancellation | Existing stall risk, leave remote access off until #148 |

## Flow & State Gaps (FULL)

Compose may reserve ports before migration succeeds. Never treat a mapping or a TCP handshake as readiness. Hold database and stream setup separately and assert that the app cannot serve. Fail closed on wrong DB credentials, an incompatible stream or migration refusal. At pressure, `/startupz` and web must still answer, `/readyz` and webhook admission report pressure, and a signed-in reader can read stored incidents. Stop writers before dependencies. Preserve the existing queue retry path. Q1 covers crash and daemon recovery separately from ordered `up`.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Bridge, DNS, publishing, ordering, health, log rotation | Stock Compose and stock images | Docker supplies them | A supported pair violates a tested requirement |
| `setup` version comparison | Extend existing script only | Compose has no minimum server release field | Docker adds a daemon version constraint |
| Shell setup | One script with coreutils and `chown` | Compose cannot generate matching random files once or refuse replacements when a volume survives | Stock one-time generation with the same data guard |
| Backup and submission | Standard offline volume archive, existing mail client | No conversion service, backup daemon or SMTP wrapper required | Future release compatibility requirements |
| `dead-letters` | Keep | A code, role and confirmed sign-out require several calls | A shipped client covers PK32 and PK35–39 |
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

## Open Questions

None. Q1–Q3 are recorded above.
