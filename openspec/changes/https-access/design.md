# HTTPS access and sign-in under load

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | nginx routes to two listeners. Proof also uses PostgreSQL and SMTP. |
| T2 State | Yes | A place goes from reserved to running to released. nginx retains rate state. |
| T3 Concurrency | Yes | Mail outlives the RPC. Revocation races with live updates. |
| T4 Boundaries | Yes | TLS, cookie scope, browser origin, upgrade and webhook bytes. |
| T5 Volume | No | Fixed counter and rate zone, no backlog or new history. |
| T6 Risk | Yes | A wrong route can expose private data. A crash can lose a code request. |

TIER: FULL

## Context

Scope: [proposal](proposal.md). Protect against remote clients, including unauthenticated callers on the admitted network, wrong origins, people with insufficient roles and sources without proof. The operator controls the server, network, DNS, config, certificates and secrets. Compromise of those, the database, the build host or the release account is outside this change. This is not a public Internet deployment.

The coordinator runs the independent design review, at most two rounds. Check the simplest standard solution first and name what can be deleted. A blocker must break the brief or a spec, harm this installation through an in-scope caller, or regress main. Give concrete steps. Record other notes once. In round two check only fixes and their effects. Send remaining blockers to the owner. The review does not authorize implementation.

### Differences from the approved plan

Main `754caf09` after #164. `S` = `correlia_server`, `L` = `S/lib/src`, `E` = `tool/evaluation`, `B` = `E/bundle`, `P` = `tool/packaging`, `W` = `.github/workflows`. Numbers refer to this baseline, not the earlier `81348864`.

| Earlier plan or assumption | What applies now |
|---|---|
| Stage a production candidate and still use a development evaluation image. | #149 and #161 already build the console with the literal local API URL and stage production YAML. #164 uses that image and selects production in Compose (`P/stage.sh:27-33,37-51`, `E/build.sh:24-38`, `B/compose.yaml:60-81`). Override the one HTTP response, not the image. No image build change. |
| Prepare the console for production and replace the old operator access path. | The complete allowlist, role checks and signed-in stream shipped before this PR (`S/lib/server.dart:143-151`, `L/people/sign_in_module.dart:72-140`, `L/people/people.dart:29-53`, `L/endpoints/alert_console_endpoint.dart:10-35`). #161 already enforces ordinary POST and the single present Origin, admits ready production roles and registers setup (`L/console/console_access_policy.dart:15-55`, `L/people/sign_in_runtime.dart:19-31`, `L/runtime/registry.dart:97-101`). No second proxy policy in the app. |
| Late SMTP acceptance leaves ten minutes to use the code. | #150 bounds the wait, not transport completion. Rollback makes a late code unusable. A previous working code survives rollback. Keep mail and its diagnostics (`L/people/sign_in_mail.dart:162-178`, `L/people/code_sign_in.dart:15-32`, `docs/sign-in.md:25-31`). |
| Move evaluation data and check that upgrade. | #164 superseded the move. Fresh `correlia-production`, its own volumes, no migration from evaluation. Keep data on production updates. The base passes no mail settings. Real submission uses `compose.smtp.yaml`, not the demo inbox. Manual restart only (`docs/adr/0051-production-compose-stack.md:16-46`, `B/compose.yaml:1-10,72-87`, `B/compose.smtp.yaml:1-15`). |
| Move HTTPS and #148 and replace the single binary in the roadmap. | Already in foundations change 2, including the native folder and seven parts (`openspec/roadmap.md:167-175`). Do not move the broader final-pass work. PR 6 owns signing and publication. PR 7 owns systemd and native archives. The later owner decision puts both before 0.1.0. No permission to release. |
| Add the nginx profile to the base file with no override. | The app passes neither Serverpod override (`B/compose.yaml:72-81`). A [profile](https://docs.docker.com/compose/how-tos/profiles/) selects a service, not another service's environment. S3 replaces that instruction. Keep the two public host settings and bind override from #161 (`S/config/production.yaml:7-16,26-39`). |
| Restrict only proxied locations. Return the public config before the access phase. | The owner requires the network check on the whole example. Use the same early guard for config and proxy routes. Limit upgrades to the live path. Keep sensitive URLs out of error logs too. Do not apply the JSON body ceiling to hooks (D4). |
| Limit the four methods at their entry points. | Serverpod also authenticates optional request credentials before entry (D2). Endpoints alone miss that database work. The old plan also misses callers that equate a successful response with committed mail (D5). |
| Change `ci.yml` for browser callers. | Both Docker pairs already verify one assembled artifact. The actual file list is in `W/evaluation-verify.yml:43-60`. Preserve `W/ci.yml:187-220,269-271`, both native jobs and `tool/test/ci_workflow_test.dart:315`. The bundle has an exact file list in both `E/build.sh:30-34` and `E/test/bundle_test.dart:13-24,175-184`. |

[#165](https://github.com/sh1ny/correlia/issues/165) covers setup failures, project selection through `.env`, first-run guidance and backup checks. No change to setup, its project checks, restore, backup commands or their tests here. Shared file: `B/README.md`. Add a separate HTTPS section and qualify the local URL and restart examples (`:3,46-59,87,90-102`), not the recovery instructions (`:15,44,169-213`). No intended same-line fix. Keep the HTTPS test entry separate if the workflow also gains a backup check. `sign-in-cursor-and-link-size` owns the Flutter screen. No screen change here. Reconcile `E/test/console_sign_in.mjs` and `docs/sign-in.md` if that lane touches them. Preserve its controls and link assertions.

### Trial on main, 2026-12-25

`mise run package:build` built the x86-64 image `ed788b9b3cd0` from this checkout. Ran the resulting bundle in an isolated disposable project on Engine 29.6.0 and Compose 5.1.4 with its own PostgreSQL, NATS, demo mail, fake secrets, free loopback ports and a throwaway HTTPS overlay. Used stock `nginx:stable@sha256:3365b0811db5367912f2591c660ec6b4ec3795f3a9e02f675104d1bd25bbb652` (1.30.9), a self-signed certificate for `alerts.example.test`, an allowed client on the bridge and a denied host-side client. `nginx -t` passed.

- Playwright 1.66.1, headless Chromium 161 with the test key pinned: claimed the first admin, signed out, then signed in by email in a separate run. Both saw `me/get` and snapshots, `/v1/websocket`, a real authenticated hook, a wake-up, a new visible alert without reloading and successful device sign-out. The person cookie alone could not submit an alert. Chromium's cookie selection excluded numeric loopback and included another TLS port of the same name. This checked URL eligibility, not a second listening TLS server.
- `curl --resolve` trusting the test certificate: 403 for `/`, config, `/rpc/me/get`, `/v1/websocket` and `/hooks/` off the allowlist. Wrong Host returned 421. A wrong Origin on an ordinary request got 400. Eight concurrent mixed path/body requests immediately after that call returned five 200 and three 429. An unrelated anonymous read still got 401. This sample is not a throughput threshold.
- Removed the project, volumes, test client, trial images and files. Did not run the proposed server changes, a public listener, host nginx, a routed outside peer, a second allowed sender, certificate rotation, app replacement, real submission, HMAC, pressure, revocation/reconnect, other browsers, arm64, the other Docker pair or any suite. The trial is evidence for the routing choice, not acceptance of the future shipped files.

## Decisions

### D1: One nonwaiting limit for both endpoints

- **Choice:** Apply H10-H12 after the existing request, role and startup checks, before any proof, lookup or transaction. One process-local count in `SignInRuntime`, incremented synchronously before any await or scheduling. The three synchronous RPCs await their original operations inside `try/finally`. The ordinary request transfers its place to D2. Release once, including exceptions. No place belongs to a socket. Keep both setup proofs, cookie marker and row locks (`L/endpoints/{code_sign_in,first_admin}_endpoint.dart:10-30`, `L/people/first_admin.dart:56-119`, `L/people/code_sign_in.dart:78-122`).
- **Rejected:** `limit_conn` with `proxy_ignore_client_abort` stops counting after the reply and misses local calls. Enlarging the pool moves the stall. Neither Serverpod's address limit (`L/people/sign_in_module.dart:19-31`) nor application sender limits count active work. No queue, Redis or new pool.
- **Reversal cost:** high, opening the site depends on it.
- **Important:** yes, this bounds access for every installation.
- **Chosen by:** user, approved #148 limit. The coordinator settled the existing reply mapping below, not a new owner decision.

At capacity return empty 200 for `codeSignIn.requestCode`. The person sees the normal code-sent step but gets no mail and must ask again. Use the existing generic `ConsoleAccessDeniedException` for `firstAdmin.requestCode`, not `server_starting` or an incorrect-token message. Both exchanges use `SignInRefusedException`. The client distinguishes these at `correlia_flutter/lib/src/console_session.dart:257-267,283-296`. A full place costs no attempt, mail, invalidation or session. A sender refusal at nginx is different (H6).

Dart has no synchronous try-acquire on [pool](https://pub.dev/documentation/pool/latest/pool/Pool/request.html) (`pool.dart:98-125`), [semaphore](https://pub.dev/documentation/semaphore/latest/semaphore/Semaphore-class.html) or [semaphore_plus](https://pub.dev/documentation/semaphore_plus/latest/semaphore_plus/Semaphore-class.html). Their waiting APIs fail the first requirement. A timed-out waiter is still a waiter. Follow `L/console/incident_read_budget.dart:19-28,72-79` without its read transaction or timer. `L/output/delivery_permit.dart:4-34` tracks a plugin generation and has no capacity bound. Keep the existing Dart SDK, Serverpod and auth packages unchanged. No library fork, added transitive dependency or copied code.

### D2: Complete the ordinary RPC independently of proof

- **Choice:** Keep the service `CodeSignIn.requestCode` awaitable. At the endpoint capture only the pod and input string. Once admitted, return the existing void result and start work on the next Dart event with `Future`, not a directly invoked async function or a microtask. Run the existing service under `pod.withSession(enableLogging: false)`. Catch errors inside the callback before they reach session logging, and catch session lifecycle failures outside. Use `SignInRuntime.logFailure` once by category only. Release after session cleanup even on error. Keep no request, session, credential or result in a queue. The ordering is server reply before lookup, not a guarantee of packet arrival before mail.
- **Rejected:** Starting the service inline can begin lookup before the reply. Reusing the request session crosses close. A future call would require persistence and retries the owner did not request.
- **Reversal cost:** medium, only dispatch and its tests own the scheduling detail.
- **Important:** no, this implements S1 and the unchanged proof protocol.
- **Chosen by:** agent

[Serverpod 4.1.0 dispatch](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/server/server.dart#L485-L645) merges body and query, resolves method and endpoint, creates the session, calls the method, constructs the response and then closes the session before returning. [Session initialization](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/server/session.dart#L638-L667) calls authentication when a key is present (`:716-738`), even for a public call. [withSession](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/server/serverpod.dart#L1218-L1239) owns the separate session. Do not log raw exceptions through its error path (`session.dart:217-231`).

After `initializeAuthServices` in `L/people/sign_in_module.dart:14-50`, capture the installed handler once. On a `MethodCallSession` matching exactly the two ordinary and two installer endpoint/method pairs, treat optional session proof as absent. These calls use the code or installer token, never session identity. All other calls and streams delegate unchanged. This avoids an authentication query before the cap and does not refresh an old session on these public methods. Keep framework origin, cookie and serialization checks, and `restrictCalls`. Test through the actual boot handler, not the test replacement at `S/test/support/sign_in_fixture.dart:113-122`. No URL parser, module wildcard or broad exemption.

### D3: Use the operator's nginx or the stock image

- **Choice:** Apply S3. In `compose.https.yaml` set `SERVERPOD_ALLOWED_ORIGINS` by required nonempty Compose substitution from `.env` and fix `SERVERPOD_AUTH_COOKIE_SECURE: 'true'`. Require one exact `https://alerts.example.org` origin, no path or trailing slash. This is an operator input, not a new URL validator. Keep `compose.yaml` unchanged. The packaged service uses the trial digest, `profiles: [https]`, `443:443`, no automatic restart, read-only operator site replacing `/etc/nginx/conf.d/default.conf` and read-only TLS directory at `/etc/nginx/tls`. Use `depends_on: {correlia: {condition: service_started, restart: true}}` for explicit Compose updates. No Dockerfile. Aim for about twenty YAML lines.
- **Rejected:** One base profile cannot set app environment. Editing the image would make TLS secrets and the site name build inputs. An automatic certificate stack would change renewal ownership.
- **Reversal cost:** medium, installation commands and mounts change.
- **Important:** yes, operators choose the file, name and profile.
- **Chosen by:** user, S2 and S3.

Ship one `nginx.conf.example` inside the bundle for inclusion in `http`. Copy to an operator-owned `nginx.conf`, replace the example name, network and certificate paths, and for the container replace both loopback upstream hosts with `correlia`. Never send the key to Correlia. Use a private directory and 0600 key readable by the stock master. Keep the file and TLS directory on update. For host nginx use loopback and the operator's existing config paths. Test the config before reload. For the container mount the certificate directory so renewed files are visible, and recreate after replacing a single bind-mounted site file by rename.

Use `docker compose -f compose.yaml -f compose.smtp.yaml -f compose.https.yaml` with optional `--profile https` before `up -d --wait`. Keep the same files and profile for `stop`, later starts and updates. [Compose startup order](https://docs.docker.com/compose/how-tos/startup-order/) covers explicit dependency operations, not a crash, DNS refresh after `--no-deps`, or a reboot. If replacing the app alone, explicitly recreate nginx too. Wait for a successful HTTPS read, not just container start. Stop and remove the packaged site with its original selection before dropping the profile or overlay. Stop host publication first on rollback. Restore the local settings and sign in again. Never remove data volumes.

### D4: Route one restricted name

- **Choice:** Use stock nginx modules. Apply the network guard before any content response. Use H6 on sign-in only, not a request queue. Preserve upstream authorization, Origin, cookie marker and source proof. Do not set `X-Real-IP`, use forwarded identity, or replace app checks.
- **Rejected:** An open network lets anyone replace known invitees' codes. Plain `allow` and `deny` alone miss the inline config because [rewrite runs before access](https://nginx.org/en/docs/dev/development_guide.html#http_phases). An application proxy duplicates nginx and cannot improve the proof checks.
- **Reversal cost:** high, all remote clients depend on the name and routing.
- **Important:** yes, this defines the external boundary.
- **Chosen by:** user, network and sender policy in the approved plan. The coordinator confirmed sustained limiting, not guaranteed capacity.

Use [geo](https://nginx.org/en/docs/http/ngx_http_geo_module.html) with default deny against the actual peer and one example documentation CIDR. Reject the wrong `$host` with 421 and a denied address with 403 at server level before any location `return`. Use a dedicated TLS listener or a rejecting default host on a shared installation. Keep access logs off and suppress site request error logging to protect path and query secrets. Keep startup and `nginx -t` diagnostics. No debug logging. Losing request diagnostics is a cost. Never allow the bridge gateway, even if a test client appears there. If Docker hides real addresses, keep the site closed and use host nginx where source addresses survive.

| Incoming request | Destination and constraint |
|---|---|
| `/assets/assets/config.json` | Exact inline JSON with the fixed HTTPS API base and trailing `/rpc/`. No cache of the local asset. |
| `/rpc/…` | POST only, JSON ceiling `2560k`. [proxy_pass](https://nginx.org/en/docs/http/ngx_http_proxy_module.html#proxy_pass) to API port 18080 with trailing `/` strips only the prefix. Map normalized `$uri` to `$binary_remote_addr` for either `/rpc/codeSignIn` or `/rpc/firstAdmin` followed by a slash or end of path, otherwise empty. Use one [limit_req](https://nginx.org/en/docs/http/ngx_http_limit_req_module.html) zone, `1m`, `rate=10r/m`, `burst=5 nodelay`, status 429. Include endpoint-only query and body dispatch. |
| `/v1/websocket` | Exact location to API without URI replacement. HTTP/1.1, [Upgrade and Connection](https://nginx.org/en/docs/http/websocket.html) here only. The client replaces the path (`serverpod_client/lib/src/serverpod_client_shared.dart:77`), not `/rpc/v1/websocket`. Keep the normal 60 s read timeout with 30 s pings. |
| Health | Refuse direct and `/rpc/`-prefixed probes with or without final slash, and the empty RPC root. Leave local health checks alone. |
| `/hooks/…` | Web port 18082, no URI in `proxy_pass`. Preserve raw target and signing bytes, stream the request over HTTP/1.1 with `proxy_request_buffering off`, no nginx JSON cap here. Apply the existing per-source body limits. Do not intercept errors or replay POSTs. |
| Other web paths | Web port 18082 without URI change, including deep links and assets. For hooks-only use the same site guards and hooks location and deny everything else, including config, RPC and live routes. |

### D5: Wait for a new committed code in automated callers

- **Choice:** In test and demo callers take a mailbox watermark before asking, await the new message for that address and the completed request transaction before exchange or the next request. The SMTP callback runs inside that transaction (`L/people/sign_in_module.dart:28-47`, `L/people/code_sign_in.dart:18-25`). A second call can hit `NOWAIT` (`:110-122`). Use a completed worker barrier in process. In isolated installations observe a new committed OTP request ID for that address through the fixture's own database. Use message IDs or counts, not inequality of six-digit strings. Preserve negative checks after work settles.
- **Rejected:** Reading the latest mail immediately can reuse a previous code. Retrying an exchange can spend a guess or replay a successful sign-in. The module deletes the previous request and inserts a new one (`serverpod_auth_idp_server/lib/src/providers/email/business/utils/email_idp_otp_login_util.dart:108-130`), so the fixture can observe a new row without exposing proof. Keep human prompts such as `docs/sign-in.md:201-204`.
- **Reversal cost:** low
- **Important:** no, fixture synchronization only.
- **Chosen by:** agent

Affected reads: `S/test/support/test_people.dart:61-65`, `incident_operator_pipeline.dart:74-75`, `S/test/e2e/code_sign_in_test.dart:34-62,118-142,146-200`, `local_production_test.dart:84-93`, `people_rpc_test.dart:195-199`, `E/test/install.dart:215-250,265-291`, `E/test/console_sign_in.mjs:66-74`, `P/test/native_image.py:332-342,366-379`. Keep synchronous installer callers. The demo exposes its mailbox before SMTP acceptance (`S/tool/demo/operator.dart:62-65,129-139,153-165`). Publish the fixture's viewer file and operator result after acceptance and commit, outside the SMTP handler, using the owned database check at `S/tool/demo/private_database.dart:72-116`. Wait for each atomic replacement in `S/test/support/enrichment_demo_process.py:181-189` and `S/tool/demo/test/browser_enrichment_demo_test.dart:531-538`.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Order | #148 before access | Open first | high | yes | user |
| S2 | Scope | One operator network | Public or custom proxy | high | yes | user |
| S3 | Activation | Separate file | Edit base | medium | yes | user |
| D1 | Capacity | Four, no queue | Connection count | high | yes | user |
| D2 | Lifetime | Next event, owned session | Inline or durable job | medium | no | agent |
| D3 | Install | Host or profile | Bake settings into image | medium | yes | user |
| D4 | Site | Stock routes and sender limit | Open site | high | yes | user |
| D5 | Callers | Observe mail and commit | Retry proof | low | no | agent |

## Assumptions

- **A1:** The supported Compose pairs restart the dependent nginx with the new upstream address on a normal full update. Not checked because the trial used one pair and no replacement. Depends on it: D3, tasks 3.2 and 3.3. Test before relying on restart propagation.

## Carried constraints

- **C1:** Count work after reply and after disconnect. Kind: invariant. Destination: spec: specs/code-sign-in/spec.md → Requirement: Four active sign-in calls
- **C2:** Optional identity on the four sign-in RPCs must not consult the pool before admission. Kind: invariant. Destination: doc comment: correlia_server/lib/src/people/sign_in_module.dart initializeSignIn
- **C3:** The sender allowance is not fair scheduling. People behind one IP share it. A known address can still lose its code or hourly allowance. Kind: deliberate gap. Destination: ADR 0052
- **C4:** Only the operator's restricted HTTPS name may expose the installation. Ports do not isolate cookies. Kind: invariant. Destination: ADR 0052
- **C5:** A code request is not proof of mail or commit. Kind: invariant. Destination: doc comment: correlia_server/lib/src/endpoints/code_sign_in_endpoint.dart CodeSignInEndpoint.requestCode

## Diagrams (FULL)

T1. Components

```mermaid
flowchart LR
  Client --> nginx
  nginx --> API --> PostgreSQL
  nginx --> Web --> PostgreSQL
  API --> SMTP
  Web --> Intake --> JetStream
```

T2. One place

```mermaid
stateDiagram-v2
  Free --> Reserved: admit
  Reserved --> Working: event or inline
  Reserved --> Free: cannot start
  Working --> Closing: finish or fail
  Closing --> Free: cleanup ends
```

T3. Ordinary request with held mail

```mermaid
sequenceDiagram
  Client->>API: request code
  API->>Limit: reserve
  API-->>Client: empty success
  API->>Session: next event, look up active person
  Session->>Mail: send if admitted
  Source->>Web: alert
  Web-->>Source: accepted
  Mail-->>Session: accepted or failed
  Session->>Limit: settle transaction, close and release
```

T4. Network and proof

```mermaid
flowchart TD
  TLS --> Site{Host and peer}
  Site -->|wrong| Refusal
  Site -->|RPC| Rate{Sign-in allowance}
  Rate -->|excess| Refusal
  Rate -->|pass| API[Call list and proof]
  Site -->|upgrade| Live[Session and current role]
  Site -->|hook| Source[Source credential]
  Site -->|page| Console
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Active count | API isolate | Process | Finally or process exit | Memory |
| Request after reply | Reserved operation | Through session close | Lost on exit | No persisted work |
| Code, proof, session | Existing auth module | E4-E8 | Commit, rollback, use or revocation | PostgreSQL |
| Sender allowance | nginx | Shared zone | Drain, eviction or restart | Peer IP entry |
| Site and key | Operator | Installation | Replace and reload | Private operator files |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| API full | D1 replies, no new work | Ask again after release | Yes for a refused attempt | Ordinary caller sees no mail |
| API exits after reply | Uncommitted work disappears | Operator starts stack, person requests again | New request can replace old | Person and operator |
| Mail or session fails | Roll back uncommitted changes, release | Correct mail settings if needed | Never auto-replay | Operator gets sanitized category |
| nginx or TLS fails | No site, or 502 during replacement | Check configuration, certificate and upstream, start manually | Check state before repeating writes | Client and operator |
| Live connection ends | No more updates on it | Existing authenticated reconnect and refresh | Read only | Console |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Sign-in database demand | D1, at most two connections each of ten (ADR 0046:50-56) | No waiter | Existing DB and E19 mail limits | At most eight attributable to sign-in. Other work can still contend. |
| Detached input | One RPC string per admitted request, LP4 ceiling | No backlog | No new deadline | Same maximum retained |
| Sender state | D4 zone and burst | 429 | Rate drains, stale entries expire | Shared NAT contention, no app IP map |
| Request bodies | LP4 for RPC, source budget for hooks | Existing refusal or 413 | Stock nginx I/O limits | No new app buffer or unlimited queued bodies |
| Live sockets | Existing nginx and host connection limits | No further connections | D4 idle limit | No new subscription store or guarantee against connection floods |

## Flow & State Gaps (FULL)

Admission happens before the next event. Membership at lookup wins, not at acknowledgement. Requests can complete in a different order than their replies. Existing row contention can skip a send. Only a committed replacement wins. A mail transport that finishes after E19 cannot restore the rolled-back code. Its residual socket is not a database user. Stop or crash can interrupt work. No new drain guarantee. If a reply is lost, check identity before another exchange. No automatic replay of ambiguous actions.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| D1 and D2 including optional identity guard | Yes | Proxy cannot count detached work or stop pre-dispatch database use | Framework offers a matching admission hook |
| D3 and D4 | Yes | Origin, client network, routing and certificate ownership cross installations | Owner changes the supported topology |
| D5 | Yes | Immediate reads race with mail and commit | Protocol supplies a commit signal without revealing membership |
| Mail worker, durable queue, retry or second pool | No | Owner accepts loss, retries can replace proof | Guaranteed delivery becomes a requirement |
| Per-sender application state, fair queue or reservation | No | nginx already limits sustained requests | Owner requires isolation under a burst |
| Custom proxy, relay or certificate manager | No | Stock services cover the supported case | Different deployment requirement |

## Risks / Trade-offs

- One IP can submit six calls at once under D4 and temporarily fill all places. The rate is not a free-place guarantee. Restrict the network, account for shared NAT and disclose C3 before enabling it. This does not hide every side channel. It removes membership work from the ordinary reply path.
- ADR 0049:50-53 remains true for local HTTP. A cookie scoped to a dedicated DNS name is not sent to `127.0.0.1` even if that name resolves there. Secure alone is not port isolation. Do not share the name with an unrelated TLS service. Switching origin does not revoke existing cookies or sessions. Sign out locally before switching and sign in at the new name. The old local page is not a second supported browser origin. Local native tools still use loopback.
- A stale or bad nginx configuration can interrupt alerts. Validate, reload and send a real test alert. If the proposed remedy for a review finding needs new machinery, take it back to the owner rather than expanding this change.

## ADRs

- **In force, constraining this change:** 0014, 0029, 0041, 0045, 0046, 0047, 0048, 0049, 0050 and 0051. Keep session, actor, sender and source rules.
- **To record during apply:** ADR 0052, or the next free number. Replace only 0046's accepted pool stall and local-only assumptions, 0048 and 0049's local-only reach and 0051's prohibition on any other publication. Keep the local cookie warning, private listeners and manual recovery. Update `openspec/architecture.md:93-109,358-363` and its ADR index. No edits to accepted ADRs.
