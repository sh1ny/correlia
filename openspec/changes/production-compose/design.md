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

Scope and approval status: [proposal](proposal.md). This draft covers S1-S3 only. See the [test map](test-map.md) for proof details. The coordinator owns the design review. No review has run and this is not an apply gate.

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

### Scope of review

Defend against connections from other machines and unauthorized access by ordinary clients and web pages. Trust people and processes with access to this machine, database, config or secrets. Do not defend against someone who controls Docker or adds peers to the project. The local browser must still have a session and the required role. No new application access policy.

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

Use Compose completion and health conditions in order: preflight, database, NATS, stream check, `correlia` with migrations and role `all` in `production`. Keep direct dependency edges from the app to both stores for orderly shutdown. Never make an external destination a prerequisite. Preserve `init: true`, read-only root, no capabilities, no privilege gain, non-executable scratch, the fixed image user, `restart: 'no'`, log rotation and stop grace periods. Use the image entrypoint with `command: [--mode, production]` where possible. Any necessary shell check must `exec` the same server with the same arguments so SIGTERM reaches it.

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

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Package | One bridge stack | Parallel pilot | high | yes | user |
| S2 | Access | Signed-in, local | Remote or bypass | high | yes | user |
| S3 | Proof | Native shipped image | Unit-only | medium | yes | user |
| D1 | Bind | Wildcard inside, loopback outside | Relays | high | yes | user |
| D2 | Dependencies | Service names and direct connections | Host aliases and proxies | medium | yes | user |
| D3 | Browser | Packaged runtime asset and real sessions | Shared dev asset or exemption | medium | yes | user |
| D4 | CI | One staged input, shared assembly | Duplicate fixture | low | no | agent |

## Assumptions

- **A1:** The pinned Alertmanager `wget` supports POST with a JSON header. `E/bundle/compose.alertmanager.yaml:26-28` exercises GET only. Check this in the real sender test before removing the old path. If unavailable, use stock `curl` from the app container to a bridge-only sender listener, never a new host binding. Depends on it: D3.
- **A2:** The two disposable Engine runners expose Docker's bridge drop counters to the existing namespace test. No live daemon inspection during planning. Verify on both jobs. A missing observation fails the proof, not an excuse to accept a timeout. Depends on it: D1 verification.

## Carried constraints

- **C1:** The container may bind both ports on all IPv4 interfaces only behind local publication. Kind: invariant. Destination: spec: specs/process-roles/spec.md → Requirement: Local production listeners
- **C2:** Host publication does not restrict outbound connections. Kind: invariant. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: Publish locally and connect out through the production bridge
- **C3:** Cookies can reach a hostile local listener on another port until HTTPS. Kind: deliberate gap. Destination: ADR 0049
- **C4:** Test packages use only their own broker. Kind: invariant. Destination: spec: specs/workspace-tooling/spec.md → Requirement: Tests use only their own NATS server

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

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Engine, missing image or occupied port | Setup or Compose exits nonzero, no alternate bind | Correct prerequisite or free port | Manual | Operator sees version, image or port |
| Database or stream | App stays down | Repair intended dependency | Recheck, never reset | Health output or stream-init exit |
| Migration or app | No successful readiness | Correct failure and start manually | Existing migration rules | Compose status and sanitized logs |
| Output unavailable | Local stack can start, delivery remains observable | Existing delivery policy | Existing identity and deduplication | Signed-in operator |
| Demo inbox unavailable | No usable code | Start demo inbox, request a new code | No auth bypass | Operator and user |

## Resource Bounds (FULL)

| Queue / buffer / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Service logs | 2 files of 5 MB per service | Rotate | None | Shorter history, same cap |
| JetStream | 64 MiB memory, 1 GiB file | Publish can fail, retain delivery work | Existing client policy | More retries, no new buffer |
| Stream setup | One connection, one stream | Exit nonzero | 4 s connect, 10 s operation | No fan-out |
| Stop | App and NATS 120 s, PG 60 s | Docker can kill overdue process | Per service | Test a held delivery, not a throughput threshold |
| Browser and CI | One project per fixed port pair per host | Refuse collision | Generous hang guards only | Separate runners, not extra listeners |

## Flow & State Gaps (FULL)

Compose may reserve ports before migration succeeds. Never treat a mapping or a TCP handshake as readiness. Hold database and stream setup separately and assert that the app cannot serve. Fail closed on wrong DB credentials, an incompatible stream or migration refusal. At pressure, `/startupz` and web must still answer, `/readyz` and webhook admission report pressure, and a signed-in reader can read stored incidents. Stop writers before dependencies. Preserve the existing queue retry path. A restart is a manual Compose operation, not a restart policy or supervisor.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Bridge, DNS, publishing, ordering, health, log rotation | Stock Compose and stock images | Docker supplies them | A supported pair violates a tested requirement |
| `setup` version comparison | Extend existing script only | Compose has no minimum server release field | Docker adds a daemon version constraint |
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
