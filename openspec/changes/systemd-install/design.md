# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Host unit, database, broker, optional nginx |
| T2 State | Yes | Installed versions, credentials and two stores |
| T3 Concurrency | Yes | Plugin children, drains and service stops |
| T4 Boundaries | Yes | Local export, ELF, TCP and host account |
| T5 Volume | Yes | Backups and retained versions grow until removed |
| T6 Risk | Yes | Migration, lost keys, public listeners |

TIER: FULL

## Context

See the proposal for scope. Paths below use `P = tool/packaging`, `B = tool/evaluation/bundle`, `E = tool/evaluation`, `W = .github/workflows`, `S = correlia_server`. The baseline is `14a50327`, including #149, #150, #161, #164, #169 and #175.

### Differences from the outline and old checks

| Earlier expectation | What applies now |
|---|---|
| Signed native archives, checksum entries, image publication, release input tests | ADR 0054:14-32 and `W/evaluation-build.yml:26-54` allow exactly two source assets. Export privately after verification. Only #178 changes the publisher, after its final write. |
| Compose could precede systemd in a stable release | `docs/releases.md:3-7` holds 0.1.0 for part 7. GitHub published `0.1.0-rc.1` during the rehearsal. It is spent, not stable. Never change that release. |
| Carry over evaluation data and check its upgrade | ADR 0051:30-39 starts production empty. Preserve only production installs from 0.1.0 onward. No move between install methods. |
| Build a native archive per CPU, install plugins separately | `P/Dockerfile:37-74` already assembles the host programs and both checked plugins. `P/stage.sh:1-21` merges both Dart bundles. The local exporter resets ownership. The image's password link and environment come later, at lines 83-88. |
| Bind overrides, sign-in protection, #148, HTTPS and roadmap changes still to come | ADRs 0049 and 0052 are in force. `S/config/production.yaml:5-39` has local ports and origin, no Insights. No development mode, wildcard, address filter, private hosts, forwarder, socket proxy boolean, Caddy or second nginx policy. Outbound connections are direct. |
| Reuse setup and helper as commands | `B/setup:15-46,67-71` needs Docker, volumes and UID 10001. `E/helper/broker.go:16-28` and `B/ingest.example.yaml:11-17` use Compose DNS. `B/nats.conf:1-6` binds all interfaces. Only the credential block and stream logic are portable. |
| Point every path through current | `S/lib/src/plugin/install/layout.dart:51-76` opens each ancestor without following links. Use the physical working directory for plugins. |
| Start enabled, infer restart from Compose | `B/compose.yaml:6-9` says no for containers only. Q1 and Q2 below remain with the owner. |
| Reuse the Compose upgrade and backup literally | `B/README.md:250-327` uses Docker volumes, image tags and `.env`. Keep the two SQL counts, physical copy and snapshot rules. Use host paths and service stops. `B/dead-letters:1-27` already runs locally as an admin. `B/send-example:1-10` needs Compose. |
| Check the old simulated host or cross-build | Use real hosted CPUs and booted test machines. Earlier development-mode and proxy results do not qualify production. Keep the 900 MiB limit, default 14-day failure window and same-host trust boundary. |
| One more archive job and 710 test lines | `W/ci.yml:196-234` already has both CPUs. Reuse those jobs. See the counted cases in tasks. `P/README.md`'s hosted x86-64 upper values of 154 s and 3.2 GiB need the latest 161 s and 3.6 GiB. |

#165 overlaps `B/setup` but not the random file contents. Leave the volume guards, `.env`, messages and Compose backup alone. #170 overlaps the nginx example, bundle guide and HTTPS tests. Consume them unchanged. Neither issue belongs here.

## Decisions

### D1: Export the installed tree

- **Choice:** Insert `FROM scratch AS native` and `COPY --from=plugins /opt/correlia/ /` before the final runtime stage. Keep the default target, allowlist and plugin pins. From a clean extraction run `docker build -f tool/packaging/Dockerfile --target native --output type=local,dest=../correlia-native .` on the target CPU. Use a new destination because [Docker local output](https://docs.docker.com/build/exporters/local-tar/) merges files. Discard partial exports. Copy the whole folder including dotfiles with modes preserved, plus the verified source for operator files, over a trusted channel to the same CPU. Docker with BuildKit and Buildx is a build dependency only.
- **Rejected:** Exporting `plugins` itself copies Debian and build inputs. A second build or image extraction script would repeat the Dockerfile.
- **Reversal cost:** low
- **Important:** no, implementation of the requested export, no new release format.
- **Chosen by:** agent

A throwaway x86-64 export from the packed baseline with those two instructions transferred 125.88 MB. `readelf -V` found GLIBC_2.18 for `bin/main` and `bin/correlia-plugins`, 2.34 for `libsqlite3.so`, 2.25 for `libsqlite3_connection_pool.so` and no GLIBC requirement for Argon2, `evaluation` or either Go plugin. Ship all libraries even on PostgreSQL. `ldd` resolved linked libraries and the CLI verified `output-nats` as UID 15555 with `CORRELIA_PLUGIN_DIR=plugins` on Debian 12 (2.36) and AlmaLinux 9 (2.34) user space. No init, server or enforcing policy ran in that trial.

Require glibc 2.34+, `libgcc_s.so.1`, OpenSSL 3 (`libssl.so.3`, `libcrypto.so.3` loaded dynamically, `S/lib/src/plugin/openssl_engine.dart:16-17`, `S/lib/src/secrets/aead.dart:212`), CA roots and GNU coreutils including `/usr/bin/mktemp` and `/usr/bin/stat` (`S/lib/src/plugin/plugin_host.dart:844,900-908`). Operators use Bash, curl, tar, psql for maintenance and Python 3 for `dead-letters`. Test both CPUs for symbol drift, then use real sign-in and delivery to exercise runtime loading.

### D2: Install files, not a second installer

- **Choice:** Root creates the fixed `correlia` system group and user with no home and a nologin shell. Use `/opt/correlia/releases/<VERSION>`, `/opt/correlia/current` and `/etc/correlia`. Factor only `B/setup:48-65` into an executable sibling `make-private` with strict Bash, umask 077 and exclusive `mkdir .private` in the caller's working directory. Call it from the original location in setup and from a fresh `/etc/correlia` as root. No platform flag or setup dispatcher.
- **Rejected:** Running Compose setup on the host needs Docker. Neither systemd credentials nor OpenSSL writes the matching production YAML, JSON, base64url storage key and sender files. Reusing the existing generator avoids another format implementation.
- **Reversal cost:** low
- **Important:** no, owner specified paths, account and setup reuse. The credential format stays unchanged.
- **Chosen by:** agent

Create a fresh release directory and copy contents as root with `cp -a --no-preserve=ownership`. On RHEL run `restorecon -RF /opt/correlia /etc/correlia` after copying the release and settings, before executing anything. A copy from home can retain `user_home_t`. Set the release root and ancestors to root:root 0755 and leave program files root-owned without group or other writes. The exported top directory was 0700. Set ownership recursively **only** on `plugins` to `correlia:correlia`, preserving directories and executables 0700, both locks 0600. No writable ancestors, link components below the physical root or nested plugin mounts. Add `config/passwords.yaml` as a link to `/etc/correlia/.private/server/passwords.yaml`. Do not copy the image's `/run` link.

Use root:correlia 0710 for `/etc/correlia` and `.private`, root-only 0600 for `postgres.password` and `alertmanager.bearer`. The service owns `.private/server` (0700) and its regular files (0600), including any SMTP password. Root owns `ingest.yaml` (0640, group correlia) and `correlia.env` (0600, read by systemd). Generate only for a new empty installation. If state exists but files are missing, restore the matching set. Do not regenerate. Keep private values out of the environment, command lines, logs, source and shell tracing. Keep journal access private. Use only the latest setup token (`docs/sign-in.md:93-110`).

### D3: Use existing database and broker tools

- **Choice:** Use a dedicated local PostgreSQL 16 cluster and JetStream store for the stopped-copy recipe. Give `evaluation stream-init` an explicit `--local` form selecting `nats://127.0.0.1:4222`. No argument still selects `nats:4222`. Reuse `nats.go` v1.55.0 and every compatibility check in `E/helper/broker.go:10-61`.
- **Rejected:** A second stream file or `nats` CLI sequence would repeat the compatibility checks. Changing the default would break Compose. Running checks at boot would make startup race a slow broker.
- **Reversal cost:** low
- **Important:** no, internal helper invocation for the specified localhost services. No new transport or retention contract.
- **Chosen by:** agent

1. PostgreSQL 16 on `127.0.0.1:5432` needs its own cluster because backup covers the whole cluster. Use password login for non-superuser `correlia`, owner of database `correlia`. Set the generated password at the private `createuser -P correlia` prompts, then `createdb -O correlia correlia`. Override the default in `S/config/production.yaml:17-24` with `SERVERPOD_DATABASE_USER=correlia` (Serverpod 4.1.0 `serverpod_shared/src/environment_variables.dart:316`).
2. Run [NATS](https://github.com/nats-io/nats-server/releases/tag/v2.15.3) with JetStream on `127.0.0.1:4222`, a dedicated persistent store with more than 900 MiB free, no other exposed ports and no login on trusted loopback. Link the [upstream unit](https://github.com/nats-io/nats-server/blob/v2.15.3/util/nats-server.service). Copy `B/ingest.example.yaml` once, replacing only `nats://nats:4222` with the local URL.
3. On install and each update, after the broker is ready and before first starting the version, run `bin/correlia-plugins verify --dir plugins` and `./evaluation stream-init --local` once as `correlia` from the physical release directory. Stop the procedure on error. The helper creates only a missing stream. Both `correlia.v1.ev.>` and `correlia.v1.incident.>` share SD3's limit. An existing duplicate window of at least ten minutes is valid. It refuses incompatible settings without repair. Slow consumers lose the oldest messages, not PostgreSQL incidents.

### D4: Let systemd supervise the foreground server

- **Choice:** Ship `P/systemd/correlia.service` and `correlia.env.example`. Install the unit at `/etc/systemd/system/correlia.service`. Set `WorkingDirectory=/opt/correlia/current` and `CORRELIA_PLUGIN_DIR=plugins` so Dart sees the physical directory. Use `Type=exec` and only `ExecStart=/opt/correlia/current/bin/main --mode production --process-role=all --apply-migrations`.
- **Rejected:** No launcher, pidfile, shell startup loop or notify protocol. The existing binary owns migration and shutdown. An active unit alone does not prove readiness.
- **Reversal cost:** low
- **Important:** no, standard settings implement the assigned restrictions. Boot and crash choices are separate.
- **Chosen by:** agent

| Setting | Purpose |
|---|---|
| `User=correlia`, `Group=correlia`, `UMask=0077` | Match checked file owners and keep newly created files private. |
| `NoNewPrivileges=yes`, empty `CapabilityBoundingSet=` | No privilege gain on exec, no retained capabilities for the server or plugin. |
| `ProtectSystem=strict`, `ProtectHome=yes` | Make the release, plugin tree and private files read-only even for their owner. Hide home directories. |
| `PrivateTmp=yes` | Provide private writable scratch space for plugin Unix sockets. No persistent writable directory. |
| `KillMode=mixed`, `TimeoutStopSec=120s` | Send TERM to the main process first so it can stop children. Kill stragglers on main exit or timeout. Match the Compose grace period. |
| `EnvironmentFile=/etc/correlia/correlia.env` | Require one file of ordinary settings and paths, not passwords or shell expressions. |
| `After=network.target` and ordering after the site's database and broker units | Order starts and reverse shutdown when scheduled together. Use a site drop-in for actual unit names. `After` neither starts nor probes them. |
| `WantedBy=multi-user.target` under Install | Permit enablement without enabling it by installing the file. |

See Debian 12's [execution settings](https://manpages.debian.org/bookworm/systemd/systemd.exec.5.en.html), [kill rules](https://manpages.debian.org/bookworm/systemd/systemd.kill.5.en.html) and [service rules](https://manpages.debian.org/bookworm/systemd/systemd.service.5.en.html). No BPF, network namespace, forwarding or outbound restrictions. Leave `CORRELIA_LISTEN_ADDRESS` and `CORRELIA_EXIT_ON_STDIN_CLOSE` unset. Set `CORRELIA_INGEST_CONFIG=/etc/correlia/ingest.yaml`, `CORRELIA_INGEST_SECRETS` and `CORRELIA_SECRET_KEY_FILE` to the absolute `secrets.json` and `storage.key` under `.private/server`. Include D3's database settings and plugin directory. Use `systemctl daemon-reload`, `systemd-analyze verify` and start. Require HTTP 200 on API `/startupz` and web `/incidents`, then check `/readyz` before sending. Storage pressure can fail readiness without losing the console (`B/compose.yaml:96-104`).

A wrong database password leaves the unit running but the HTTP checks failing. Check the journal and correct the login. Ignore Serverpod's Docker volume removal advice. Serverpod 4.1.0 `serverpod.dart:1490-1545` retries the database every ten seconds in this role. A late broker leaves work queued while the plugin retries (`S/lib/src/plugin/supervision_policy.dart:13-14`). A bad executable blocks its own launch, not intake. A one-shot connection at boot would defeat both recovery paths.

### D5: Use the shipped mail and HTTPS settings

- **Choice:** Use the five SMTP settings in `docs/sign-in.md:7-29`, with the password file under `.private/server`. For an existing loopback relay set only port and sender. For HTTPS use `B/nginx.conf.example:1-49` inside nginx `http`, keep every loopback upstream and substitute only the site name, operator CIDR and certificate paths. Use exactly `SERVERPOD_ALLOWED_ORIGINS=https://<name>` and `SERVERPOD_AUTH_COOKIE_SECURE=true` from `B/compose.https.yaml:1-6` in the host environment. Restart Correlia, run `nginx -t`, reload nginx and use only that DNS name. To turn it off, close the site before restoring local defaults.
- **Rejected:** Another site template or proxy would duplicate the origin, log, rate, health, hook and WebSocket rules. Compose YAML itself cannot be loaded by nginx or systemd.
- **Reversal cost:** low
- **Important:** yes, user-visible boundary.
- **Chosen by:** user, ADR 0052 and part 7.

Use a dedicated 443 listener and operator-renewed certificate. On RHEL the optional site needs [Red Hat's nginx proxy setting](https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/deploying_web_servers_and_reverse_proxies/setting-up-and-configuring-nginx_deploying-web-servers-and-reverse-proxies). `setsebool -P httpd_can_network_connect on` lets confined web services across the host connect out. Allow HTTPS on TCP 443 through firewalld for the operator network only. Keep the application ports closed. Correlia needs no SELinux boolean or custom policy.

### D6: Switch only after a stopped backup

- **Choice:** Keep the old folder. Root alone replaces `current` with a sibling link and `mv -Tf` on the same filesystem while stopped. Restore old data before going back.
- **Rejected:** In-place updates mix binaries. `pg_dump` loses table OIDs and transaction IDs (ADR 0051:35-39). A link alone cannot reverse migrations.
- **Reversal cost:** high
- **Important:** yes, data recovery.
- **Chosen by:** user, ADRs 0051 and 0054 and part 7.

1. Verify and stage beside the old version. Do not rerun setup. Save the active revision and snapshot using `B/README.md:202-211` with local `psql -X -v ON_ERROR_STOP=1`. Pause senders. For a plugin change use the exact query at `B/README.md:302-311`: pending `raw_inbox` and plugin `outbox` in queued, delivering or dead states. Check for `0|0` while running and again after stop. Otherwise keep or restart the old service. Repair and replay with `B/dead-letters` as admin or wait for normal expiry. A dead delivery can delay the switch by 14 days by default. Expiry is loss, not an acknowledgement or a deadline for all pending work.
2. Record enablement. Disable and stop Correlia for maintenance so a reboot cannot start a half-switched install. Wait for inactive, successful exit, empty unit group and released listeners. Stop the dedicated broker and actual cluster, not a shared machine's other services. Verify shutdown before copying. Use a root-only fresh backup outside the inputs. Adapt `B/README.md:250-293` to numeric-owner tar of the [whole stopped cluster](https://www.postgresql.org/docs/16/backup-file.html), including WAL, tablespaces and external configuration, broker store and settings, `/etc/correlia`, unit and drop-ins, old release and link, and site settings and keys if used. Record versions and ownership. Inventory paths while running with `SHOW data_directory`, `SHOW config_file`, `SHOW hba_file` and tablespace locations. Archive link targets separately when external. Check tar success and contents including `PG_VERSION`, JetStream data and key. Never roll back shared stores for one application.
3. Preserve operator settings. Compare the new unit, environment and site, install needed changes and reload systemd. For changed plugin pins update the version, advance revision and use the saved snapshot ID. On RHEL run `restorecon -RF /opt/correlia /etc/correlia` after the copy. Start dependencies, complete D3 step 3 from the new folder, switch and start the service. Check sign-in, a known incident, a fresh delivered alert and HTTPS if selected. Restore the chosen enablement and resume senders only after success.
4. On failure keep intake paused. Stop and save failed state separately, move affected trees aside and restore the matching physical set into empty paths on the same compatible host with owners and modes. On RHEL run `restorecon -RF /opt/correlia /etc/correlia` and restore labels on the other restored paths before restarting anything. Reload systemd and repeat startup checks. Never merge stores or run the old server on updated data. Later writes can be lost and external deliveries cannot be recalled. The cross-install drill stays in M10 change 4.
5. For removal disable and stop, remove the dedicated nginx site, unit and its drop-ins, reload both managers and remove only the link and selected release directories. Keep private inputs, service UID, backups and both stores by default. Describe separate deliberate retirement after backup, never delete operator services or unrelated data.

### D7: Reuse the two native jobs

- **Choice:** Append a `systemd` step under `inputs.native` to `W/packaging-verify.yml` after existing suites release ports. Forward the step outcome through job and workflow outputs. Require each receipt in `W/ci.yml` and extend `tool/test/ci_workflow_test.dart:87-119,366-450`. Keep `native` and `bundle` independent. Reuse the same extracted source and BuildKit cache, not another job's files.
- **Rejected:** New jobs would download and compile everything twice more. Existing image proofs never start a host service. A single combined receipt would conceal a skipped step.
- **Reversal cost:** low
- **Important:** no, job layout implements S3.
- **Chosen by:** agent

Guard one Python lifecycle test alongside `P/test/native_image.py` like `E/install-ci-docker.sh:4-7`. Refuse occupied paths, account or ports. Only on disposable hosted runners, install the shipped unit with sudo. Run the pinned PostgreSQL, NATS and Mailpit images from `B/compose*.yaml` with fresh private credentials and unique names. Publish only to `127.0.0.1` on 5432, 4222, 1025 and 8025. Use psql inside that PostgreSQL container on both CPUs. The arm64 host lacks it. Never use an existing host service or containerize systemd or Correlia for this proof.

Reuse `P/test/probe.py` and the sign-in and delivery sequence at `P/test/native_image.py:321-349,364-400`. Read only this service invocation's journal privately. Wait for a newly committed code and matching mail. Observe transitions and exits, not elapsed time. One outer hang guard, no fixed sleeps or reruns. Clean only created resources even on failure. Never upload logs, secrets or binaries.

### D8: Wait before verification, not after a failed verification (#178)

- **Choice:** After `gh release edit` in `W/release.yml`, poll the [release attestation endpoint](https://docs.github.com/rest/repos/attestations#list-attestations) for the approved commit. Then run the unchanged `gh release verify "$tag"` once. Use existing permissions and the same job.
- **Rejected:** [gh release verify](https://cli.github.com/manual/gh_release_verify) has no wait flag. Its [implementation](https://github.com/cli/cli/blob/trunk/pkg/cmd/release/verify/verify.go#L140-L155) reports **any** fetch failure as no attestations. Retrying that text could hide another error. Release publication and a green upstream job do not signal signature availability.
- **Reversal cost:** low
- **Important:** no, how to implement the requested wait.
- **Chosen by:** agent

[The rehearsal](https://github.com/sh1ny/correlia/actions/runs/51960386241) published both assets correctly. The read-only lookup `gh api "repos/$GH_REPO/attestations/sha1:$GITHUB_SHA?predicate_type=release&per_page=100"` returned a GitHub record for that SHA and HTTP 404 for an unsigned commit. Use the same filter as gh. With `jq` select `initiator == "github"` and match the decoded `.bundle.dsseEnvelope.payload` statement's `.predicate.tag` to `$tag`. Presence only permits verification. It proves no signature.

Allow 13 reads, ten seconds apart, at most 120 seconds asleep in the existing 15-minute job. Retry only a not-found response on this endpoint or a valid list without this tag. Capture the HTTP status separately from the body (`gh api --include`), preserve diagnostics and fail immediately on any other error, including transport, permission, rate limit, malformed data or failed verification. A 404 can also mean inaccessible data, so fail on exhaustion, naming the public tag. Never repeat a write. No new action, executable or dependency.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Distribution | Same signed source | Native assets | high | yes | user |
| S2 | Scope | One host with local dependencies | Second stack | medium | yes | user |
| S3 | Proof | Hosted Ubuntu and manual release checks | Simulated boot | low | yes | user |
| S4 | #178 | Require the signature after publication | Retry publication | low | no | agent |
| D1 | Export | Scratch target | Separate builder | low | no | agent |
| D2 | Setup | Share credential generation | Host installer | low | no | agent |
| D3 | Dependencies | Prepare once per install or update | Boot checks | low | no | agent |
| D4 | Process | Foreground unit | Wrapper | low | no | agent |
| D5 | HTTPS | Existing site | Duplicate rules | low | yes | user |
| D6 | Recovery | Stopped set | Link alone | high | yes | user |
| D7 | Verification | Extra receipts in native jobs | New jobs | low | no | agent |
| D8 | Signature | Bounded lookup before verification | Retry ambiguous errors | low | no | agent |

## Assumptions

- **A1:** Hosted Ubuntu on both CPUs permits the namespace probes and has free dedicated paths and ports. No hosted job ran during planning. Depends on it: D7. Probe prerequisites before installation, never free a port by stopping its owner.
- **A2:** The export meets the same ABI ceiling on arm64. The planning export ran on x86-64 only. Depends on it: D1. Inspect both real builds before running the host proof. Do not lower support if it fails.

## Carried constraints

- **C1:** One private same-CPU export, no compiled release or CI transfer. Kind: invariant. Destination: ADR 0055
- **C2:** Resolve plugins from the physical working directory and restore stopped state with old software. Kind: invariant. Destination: ADR 0055
- **C3:** Only host nginx may admit remote clients. Kind: invariant. Destination: ADR 0055

## Diagrams (FULL)

T1. The application runs on the host.

```mermaid
flowchart LR
  Peer -->|443| nginx -->|loopback| Correlia
  systemd --> Correlia --> PostgreSQL
  Correlia --> plugin --> JetStream
  Correlia --> SMTP
```

T2. Only one selected release runs.

```mermaid
stateDiagram-v2
  Running --> Stopped: pause and stop
  Stopped --> Running: work remains
  Stopped --> Saved: copy both stores
  Saved --> New: switch and start
  New --> Running: verify
  New --> Stopped: failed, stop and restore saved set
```

T3. Explicit stop always wins.

```mermaid
sequenceDiagram
  systemd->>Server: TERM
  Server->>Plugin: stop
  Server-->>systemd: exit
  systemd->>systemd: remove remaining processes
  systemd-->>Operator: inactive
```

T4. Only source crosses jobs.

```mermaid
flowchart LR
  Source --> BuildKit --> Tree[Installed tree]
  Tree --> Image
  Tree --> Export --> Host
  Private[Host credentials] --> Host
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation or rebuild | Authority |
|---|---|---|---|---|
| Build output | Operator | One install | Rebuild verified version | Source and pins |
| Versions, link, unit, environment | Root | Until retired | Stopped replacement | Installed files |
| Keys, ingest and mail | Operator | Installation | Restore matching backup | `/etc/correlia` |
| Database | PostgreSQL | Across upgrades | Physical restore | Dedicated cluster |
| Stream | JetStream | Until eviction or restore | Reopen store | Broker files |
| Process and scratch | systemd | Invocation | Stop and start | Service group |
| Backup | Operator | Until deliberately retired | Never overwrite | Completed archive |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Build or copy | Partial tree | New path | Yes | Operator sees exit status |
| Generator | Partial files | Investigate before discarding an unused set | Never overwrite | Operator sees mkdir failure |
| Install or update | Plugin or stream check fails | Halt before starting the version, correct and repeat | Yes | Operator sees command error |
| Database | Unit active but login fails | Fix credentials or cluster, restart for changed files | Server retries | HTTP probes fail, journal explains |
| Broker | Delivery stalls | Restore broker and check backlog | Plugin retries from 1 to 60 seconds | Admin queues and journal |
| Publisher | Signature late, absent or invalid | D8, investigate the published tag without republishing | Only absence, bounded | Release job |
| Server | Migration or startup fails | D6 if data changed | No blind downgrade | Operator checks journal and probes |
| Mail or plugin | Healthy pages but no code or delivery | Fix destination and replay | New code, possible duplicate delivery | Mailbox, journal and admin queues |
| nginx | TLS, policy or upstream failure | Keep site closed | Test before reload | Client, access log and AVCs |
| Backup | Incomplete archive | Keep old version, copy anew | Yes while stopped | Operator checks tar exit and listing |
| Hosted run | Missing proof | Correct defect | No retry to turn green | Required gate |

## Resource Bounds (FULL)

| Resource | Bound | At bound | Timeout | At 10x or 100x |
|---|---|---|---|---|
| Build, copies and retained releases | Operator disk, one build per CPU job | Fail before activation | Existing 60/45 minute job guards | Reclaim unused versions and local cache separately |
| Backup | Size of both stores plus installation, limited by free disk | Abort switch | No fixed copy deadline | Longer outage, provision space first |
| Stream | SD3 | Drop oldest | Existing helper connection 4 s, operation context 10 s | Shorter consumer history |
| Database queues | Existing ADR 0035 bounds | Existing backpressure and expiry | D6 | Longer drain, never bypass |
| Service | One invocation | systemd serializes | D4 stop, check HTTP separately | No parallel instance |
| Hosted proof | One isolated set per job | Fail and clean up | Existing job guard | Jobs queue, no shared state |

Estimate **4 to 8 extra runner-minutes per CI run**. Budget 2 to 4 per CPU for warm export, fixture setup, sign-in, delivery, switch, crash and cleanup. If both builds miss cache, allow about five more minutes total using 161 s and 114 s. Measure in the PR. Only publication adds D8's wait, up to two runner-minutes plus lookup time. No timing assertion.

## Flow & State Gaps (FULL)

Only one operator changes a host at once. A crash before selection leaves an unused directory. After selection inspect `readlink -f`, the journal and the backup before restarting. Never run two versions. Recheck counts after stop because intake can race the first query. A reboot during planned maintenance leaves the unit disabled. A stale snapshot requires re-reading the active revision, not overwriting it. A crash can lose an unmailed code request under ADR 0052.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | What would change the choice |
|---|---|---|---|
| Docker local exporter and systemd settings | Reuse | Standard tools already build, isolate and supervise | Unsupported hosts |
| Shared credential writer | Extract only | D2's linked random files are application-specific | Existing tool writes all formats |
| Stream check | Extend existing client | Docker and systemd cannot compare JetStream subjects and retention | Operator owns stream validation instead |
| Plugin check | Reuse during install and update | Only the CLI knows the pins and layout | Equivalent upstream checks |
| Signature wait | Inline D8 | Neither the command nor the publication result waits for this signature | Targeted wait in gh |
| CI fixture and gate | Extend | Stock tools cannot match an emailed code, event and incident or require both results | Existing proof runs the real unit |
| Update script, retry daemon, policy generator, proxy, new library | No | Standard commands and existing software cover the requirements | New owner requirement |

## Risks / Trade-offs

The ABI floor has no margin for the SQLite library. Fail the build check on drift. The standard stopped backup costs downtime. No live migration or automatic restore. Public access depends on the operator's DNS, network and certificate. Keep the local site until mail works.

## ADRs

- **In force, constraining this change:** 0001, 0014, 0035, 0045 to 0049, 0051 to 0054. ADR 0044 is superseded. `openspec/architecture.md:111-123,211-222` needs the native exception alongside Compose.
- **To record during apply:** ADR 0055 or next free for C1 to C3 and the owner's selected policy. Update the index and production section. Do not edit accepted ADRs.

## Open Questions

The coordinator takes these to the owner before build approval. No default is assumed. The two choices are independent. Both use D4 and SD12. Change only the relevant setting, its expected result and one operator sentence. No configuration flag or alternate unit.

- **Q1, reboot:** Recommend `systemctl enable --now correlia` after enabling and ordering local dependencies. A reboot restores intake without a person. With `systemctl start correlia` and the unit disabled, an operator decides when intake resumes but must remember every reboot. Test the actual reboot before release.
- **Q2, crash:** Recommend `Restart=on-failure` with `RestartSec=10s` to shorten outages. A service that keeps failing starts again about every 10 seconds, without end. `Restart=no` leaves the first failure visible and intake down until a person acts. In CI kill only the main PID. Expect a new invocation and readiness or a failed unit with unchanged restart count, respectively. Neither restarts an explicit stop. Compose stays manual.

### Version decision before merge

Only the owner chooses the next version. Recommend one small task here once the owner supplies it. Change `VERSION`, the default image in `tool/evaluation/bundle/compose.yaml` and add `changes/<version>.md` covering changes since the rehearsal. Keep `changes/0.1.0-rc.1.md`, plugin pins and package versions. No other version input changes. Run `P/test/source.py` and inspect the packed name, tag and notes. No publication.

Without that task CI can pack new bytes under the spent archive name with old Compose-only notes (`E/build.sh:18-36`). Local builds can replace the rehearsal image tag and the versioned folder collides. The public release stays intact. The publisher refuses the existing tag before writing. A separate version PR works if the owner wants to decide later, but leaves that ambiguity on main until it merges. See the size comparison in tasks.
