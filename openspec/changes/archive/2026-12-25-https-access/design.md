# HTTPS access and sign-in under load

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | nginx routes to two listeners. Proof uses PostgreSQL and SMTP. |
| T2 State | Yes | Active places and per-IP rate state |
| T3 Concurrency | Yes | Mail outlives the RPC. |
| T4 Boundaries | Yes | TLS, cookie, origin, upgrade and webhook bytes |
| T5 Volume | No | Fixed count and rate zone, no backlog |
| T6 Risk | Yes | Remote access and lost code requests |

TIER: FULL

## Context

[Scope and owner choices](proposal.md). Protect against remote clients, including unauthenticated callers on the listed network, wrong origins, insufficient roles and sources without proof. The server, database, config, secrets, DNS, operator, build host and release account are trusted. Do not put this site on the public Internet.

### Differences from the approved plan

Main `754caf09` after #164. `S` = `correlia_server`, `L` = `S/lib/src`, `E` = `tool/evaluation`, `B` = `E/bundle`, `P` = `tool/packaging`, `W` = `.github/workflows`.

| Earlier plan | Main and consequence |
|---|---|
| Build a production image beside evaluation. | #149, #161 and #164 already ship that image. Override one local API URL response, not the image (`P/stage.sh:27-33,37-51`, `E/build.sh:24-38`, `B/compose.yaml:60-81`). |
| Open the console and retire operator credentials. | Already done. Keep the call list, roles, signed stream, startup, POST and Origin checks (`S/lib/server.dart:143-151`, `L/people/sign_in_module.dart:72-140`, `L/people/people.dart:29-53`, `L/console/console_access_policy.dart:15-55`, `L/runtime/registry.dart:97-101`). |
| Late mail leaves ten minutes to use a code. | #150 bounds the wait, not transport completion. Rollback makes that code unusable (`L/people/sign_in_mail.dart:162-178`, `L/people/code_sign_in.dart:15-32`, `docs/sign-in.md:25-31`). |
| Migrate evaluation data. | #164 starts `correlia-production` empty. Keep production data on update. Real mail uses `compose.smtp.yaml`. Restarts are manual (`docs/adr/0051-production-compose-stack.md:16-46`). |
| Move HTTPS and #148 and replace the single binary. | Already in foundations change 2 with the native folder (`openspec/roadmap.md:167-175`). PRs 6 and 7 own releases and systemd. Both precede 0.1.0 by owner decision. |
| Add a profile to the base file. | A [profile](https://docs.docker.com/compose/how-tos/profiles/) cannot change another service's environment. S3 replaces this with an overlay. Neither app override is in `B/compose.yaml:72-81`. |
| Refuse before any database access. Assume the answer follows mail. | D1 allows Serverpod's short session lookup. D2 changes when callers can use a code. D5 lists the affected readers. |
| Restrict only proxied requests and turn logs off. | Apply the network guard to the inline config too. D4 keeps the address needed to diagnose refusals. |
| Change `ci.yml` for browser callers. | Add the test to `W/evaluation-verify.yml:43-60`. Preserve both Docker pairs and native CPU jobs (`W/ci.yml:187-220,269-271`, `tool/test/ci_workflow_test.dart:315`). Add both files to `E/build.sh:30-34` and `E/test/bundle_test.dart:13-24,175-184`. |

[#165](https://github.com/sh1ny/correlia/issues/165) shares `B/setup` and `B/README.md`. Change only the setup success hint and the file selection in the backup step (`:171,178`). Leave errors, project checks, recovery and backup behavior alone. Reconcile `E/test/console_sign_in.mjs` and `docs/sign-in.md` if `sign-in-cursor-and-link-size` touches them. No screen change.

## Decisions

### D1: Four active operations per API process

- **Choice:** After role, startup and request checks, reserve synchronously in `SignInRuntime` before sign-in work. Both endpoints share the count across all dispatch forms. Await setup and exchanges in `try/finally`. D2 owns the ordinary request's place. Release once after work ends, even on failure. Disconnects free nothing early.
- **Rejected:** nginx stops counting after reply and misses local calls. A larger pool moves the stall. The existing per-address limit counts attempts, not active calls (`L/people/sign_in_module.dart:19-31`).
- **Reversal cost:** high
- **Important:** yes, this bounds access for every installation.
- **Chosen by:** user, #148. The coordinator settled the replies and session lookup below.

At capacity an ordinary request returns empty 200. The person sees the normal code-sent step but gets no mail and must ask again. Setup returns the generic `ConsoleAccessDeniedException`, not `server_starting` or a bad-token message. Both exchanges use `SignInRefusedException` (`correlia_flutter/lib/src/console_session.dart:257-267,283-296`). None starts a sign-in transaction, looks up the person, spends proof or queues work.

Keep Serverpod authentication unchanged. With a supplied session, [4.1.0 session initialization](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/server/session.dart#L638-L667) can use one connection briefly before admission. It returns that connection before the method starts. The stall in [ADR 0046](../../../docs/adr/0046-people-roles-and-code-sign-in.md#limits-of-the-local-install-c7) came from holding one while waiting for a second. Do not wrap authentication to skip this lookup.

[pool](https://pub.dev/documentation/pool/latest/pool/Pool/request.html), [semaphore](https://pub.dev/documentation/semaphore/latest/semaphore/Semaphore-class.html) and [semaphore_plus](https://pub.dev/documentation/semaphore_plus/latest/semaphore_plus/Semaphore-class.html) wait for capacity. Use the existing nonwaiting counter pattern (`L/console/incident_read_budget.dart:19-28,72-79`) without a timer. No new dependency, queue, Redis or pool.

### D2: Complete the ordinary RPC before lookup

- **Choice:** Capture only the pod and email. Schedule the admitted operation for the next Dart event with `Future`, return the existing void result and keep `CodeSignIn.requestCode` awaitable inside the operation. Use `pod.withSession(enableLogging: false)`. Catch work errors inside the callback and lifecycle errors outside. Log by category once with `SignInRuntime.logFailure`. Release after close in `finally`.
- **Rejected:** Calling an async function inline can start lookup before the response. The original session closes during dispatch. A durable job would store work the owner accepts losing.
- **Reversal cost:** medium
- **Important:** no, this implements S1.
- **Chosen by:** agent

[Dispatch](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/server/server.dart#L485-L645) resolves path, query and body calls before entering the same endpoint, then constructs the response and closes the request session. The guarantee concerns the server's reply, not packet arrival. [withSession](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/server/serverpod.dart#L1218-L1239) owns cleanup. Keep the proof, cookie marker and row locks (`L/people/first_admin.dart:56-119`, `L/people/code_sign_in.dart:78-122`).

### D3: Host nginx or the stock image

- **Choice:** In `compose.https.yaml` require a nonempty `SERVERPOD_ALLOWED_ORIGINS` from `.env` and set `SERVERPOD_AUTH_COOKIE_SECURE: 'true'`. Use exactly one origin such as `https://alerts.example.org`, no path or trailing slash. Leave both public hosts, bindings and base file alone (`S/config/production.yaml:7-16,26-39`).
- **Rejected:** Baking the site into the app makes operator settings build inputs. A base profile cannot turn Secure on.
- **Reversal cost:** medium
- **Important:** yes, installation changes.
- **Chosen by:** user, S2 and S3. Item 615 replaces repeated flags with saved settings.

About twenty YAML lines, no Dockerfile. Pin `nginx:stable@sha256:3365b0811db5367912f2591c660ec6b4ec3795f3a9e02f675104d1bd25bbb652`. Use `profiles: [https]`, `443:443`, read-only binds for `./nginx.conf` over `/etc/nginx/conf.d/default.conf` and `./tls` over `/etc/nginx/tls`. Only the nginx master needs to read the private 0600 key. Like the base services, set `restart: 'no'`, `logging: {driver: json-file, options: {max-size: '5m', max-file: '2'}}` and `create_host_path: false` on both binds. Set `depends_on: {correlia: {condition: service_started, restart: true}}` for [explicit Compose updates](https://docs.docker.com/compose/how-tos/startup-order/), not automatic recovery.

For the base alone leave both settings unset. Otherwise write one row in the installation's `.env`, one `NAME='value'` per line. Keep SMTP settings and the public origin in that file. Never combine both mail files. Without mail nobody can sign in.

| Install | `COMPOSE_FILE` | `COMPOSE_PROFILES` |
|---|---|---|
| Base only | Unset, Compose finds `compose.yaml` | Unset |
| Demo mailbox | `'compose.yaml:compose.mail.yaml'` | `''` |
| Authenticated mail | `'compose.yaml:compose.smtp.yaml'` | `''` |
| Host nginx and authenticated mail | `'compose.yaml:compose.smtp.yaml:compose.https.yaml'` | `''` |
| Packaged nginx and authenticated mail | `'compose.yaml:compose.smtp.yaml:compose.https.yaml'` | `'https'` |

From that folder use `docker compose up -d --wait` and `docker compose stop`. An explicit [`-f` overrides `COMPOSE_FILE`](https://github.com/docker/compose/blob/v5.1.4/docs/reference/compose.md), not the profile. [Shell variables override `.env`](https://docs.docker.com/compose/how-tos/environment-variables/variable-interpolation/). Leave both unset in the shell. Omitting the HTTPS file restores local settings but can leave nginx running. Omitting its profile can leave it on an old address.

After changing the mail password run `docker compose up -d --wait --force-recreate --no-deps correlia`, then `docker compose restart nginx` for packaged nginx. Check HTTPS from another listed machine. The host can appear as the bridge gateway and get 403. Never allow the gateway, including for IPv6 clients. If Docker hides client addresses, use host nginx.

Keep `.env`, `nginx.conf` and `tls/` on update. Renew the files inside the mounted directory, validate with `nginx -t` and reload. Recreate packaged nginx after replacing its bind-mounted config by rename. Before reverting to local HTTP, sign out, stop and remove packaged nginx with the old settings or disable the host site. Then remove the origin and HTTPS file from `.env`, clear the profile and start again. Never delete volumes.

#### Which commands read the selection

- `B/setup:25-33` runs Docker, not Compose. It leaves `.env` alone but still tells every installer to pick mail and open loopback. Point the success message to the guide instead. `B/dead-letters` uses the local API directly.
- `B/send-example:6-12` deliberately selects only the base and Alertmanager files and starts only the sender with `--no-deps`. Plain `docker compose stop alertmanager` cannot find that service. Keep the guide's explicit command for stopping it. Do not add the sender to every start or parse `.env` in shell.
- `E/test/install.dart:68-87,175-213` uses fresh copies. Plain commands follow `.env`, but `withMail` pins demo files. `E/test/network_test.dart:215-250` rewrites `.env` and pins SMTP plus a fixture. Neither exercises the saved choice as written. For saved-choice tests write one complete `.env`, include any fixture file and profile there, and use plain `compose` or `checked` through teardown. Keep invalid-input tests isolated so teardown does not need missing variables.
- Intentional overrides still select their fixtures: `E/test/console_sign_in.mjs:53-54` and `P/test/native_image.py:68-87` pin demo mail, `E/test/lifecycle_test.dart:45-58` isolates the base, and `E/test/receive_test.dart:46-52` addresses the sender. CI stages a clean bundle without `.env` and invokes those tests, not an operator stack (`W/evaluation-build.yml:46`, `W/evaluation-verify.yml:43-60`). The enrichment demo does not run Compose.

### D4: One site with a safe access log

- **Choice:** Use the file below inside `http` on a dedicated HTTPS listener. Replace the name and network. For packaged nginx copy `nginx.conf.example` to `nginx.conf` and replace both upstream hosts with `correlia`. For host nginx use loopback and the operator's certificate paths. Use actual peer addresses, not forwarded identity.
- **Rejected:** `allow` and `deny` alone miss the inline response because [rewrite runs before access](https://nginx.org/en/docs/dev/development_guide.html#http_phases). With no access log the operator cannot diagnose a 403. Request errors can repeat private URLs.
- **Reversal cost:** high
- **Important:** yes, this defines remote access.
- **Chosen by:** user, network and sender policy. The coordinator chose the log fields.

```nginx
geo $correlia_client {
    default       0;
    192.0.2.0/24  1;    # Replace with the operator network.
}
map $uri $correlia_signin {
    default "";
    ~^/rpc/(codeSignIn|firstAdmin)(/|$) $binary_remote_addr;
}
# Omit queries and the optional token after the source ID.
map $uri $correlia_path {
    default -;
    ~^(/hooks/[^/]+/[^/]+) $1;
    ~^/(rpc|v1|assets)/ $uri;
}
log_format correlia '$remote_addr [$time_iso8601] $request_method $correlia_path $status upstream=$upstream_status $request_time';
limit_req_zone $correlia_signin zone=correlia_signin:1m rate=10r/m;

server {
    listen 443 ssl;
    server_name alerts.example.org;    # Replace with the public name.
    ssl_certificate     /etc/nginx/tls/fullchain.pem;
    ssl_certificate_key /etc/nginx/tls/key.pem;
    access_log /var/log/nginx/access.log correlia;
    error_log  /dev/null;              # Request errors repeat the full URL.

    if ($host != $server_name) { return 421; }
    if ($correlia_client = 0)  { return 403; }

    client_max_body_size 2560k;
    proxy_http_version 1.1;

    location = /assets/assets/config.json {
        default_type application/json;
        return 200 '{"apiUrl":"https://$server_name/rpc/"}';
    }
    location /rpc/ {
        limit_except POST { deny all; }
        limit_req zone=correlia_signin burst=5 nodelay;
        limit_req_status 429;
        proxy_pass http://127.0.0.1:18080/;
    }
    location = /v1/websocket {
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection upgrade;
        proxy_pass http://127.0.0.1:18080;
    }
    location ~ ^/(livez|readyz|startupz)/?$ { return 404; }
    location / { proxy_pass http://127.0.0.1:18082; }
}
```

[Proxy URI rules](https://nginx.org/en/docs/http/ngx_http_proxy_module.html#proxy_pass) strip `/rpc/` only. Web gets hooks unchanged, with normal buffering. Sources allow at most 1 MiB (`L/ingest/source_config.dart:575-582`). The fourth hook segment can hold a token (`L/ingest/ingress.dart:185-198,287-296`). Never log it. The [live upgrade](https://nginx.org/en/docs/http/websocket.html) needs its own path because the client replaces the API path (`serverpod_client/lib/src/serverpod_client_shared.dart:77`). Its 30-second pings fit the default 60-second timeout. For hooks-only, retain the guards, proxy only `/hooks/` to web without a URI and deny all other locations, including config.

Directive references: [geo](https://nginx.org/en/docs/http/ngx_http_geo_module.html), [map](https://nginx.org/en/docs/http/ngx_http_map_module.html), [logging](https://nginx.org/en/docs/http/ngx_http_log_module.html), [upstream status](https://nginx.org/en/docs/http/ngx_http_upstream_module.html#var_upstream_status), [error log](https://nginx.org/en/docs/ngx_core_module.html#error_log), [HTTP core](https://nginx.org/en/docs/http/ngx_http_core_module.html), [TLS](https://nginx.org/en/docs/http/ngx_http_ssl_module.html), [returns](https://nginx.org/en/docs/http/ngx_http_rewrite_module.html), [access](https://nginx.org/en/docs/http/ngx_http_access_module.html), [rate limit](https://nginx.org/en/docs/http/ngx_http_limit_req_module.html).

### D5: Wait for mail and commit

- **Choice:** Before asking, note the mailbox count or IDs and the current OTP row. Wait for fresh mail for that address and a new committed request ID, or await the operation in process. Mail runs inside the transaction. An immediate exchange can meet `NOWAIT` (`L/people/sign_in_module.dart:28-47`, `L/people/code_sign_in.dart:18-25,110-122`).
- **Rejected:** A prompt can precede mail. The last code can be old, and new digits can repeat. Retrying proof can spend a guess.
- **Reversal cost:** low
- **Important:** no, fixture synchronization only.
- **Chosen by:** agent

| Caller | Required wait |
|---|---|
| `S/test/db/simulate_cli_test.dart:46-51,234,283-296` | Allow an async prompt answer. On refused send, complete a completer in `beforeSend` just before throwing and await it before answering the prompt. `RecordingMail` records only after `beforeSend` returns, so no further wait is needed. Use `wrongCode` against the previous valid code, not a literal that might match. Assert no delivery. |
| `S/test/e2e/m2_lab_dead_list_e2e_test.dart:65-83,144-167` | Both command helpers use `SmtpReceiver.waitForCodes` with the prior count plus one (`S/test/support/smtp_receiver.dart:98-104`), then check commit. `join` can leave a used code. |
| `S/test/support/test_people.dart:61-65`, `incident_operator_pipeline.dart:74-75`, `S/test/e2e/code_sign_in_test.dart:34-62,102-142,146-200`, `local_production_test.dart:84-93`, `people_rpc_test.dart:195-199` | Use the owned database or await service completion. Check unknown recipients after completion in process, failures after the existing delivery diagnostic. No production test switch. |
| `S/tool/demo/operator.dart:62-65,129-139,153-165` | Acknowledge SMTP before waiting for commit on the owned socket (`private_database.dart:72-116`). Then publish the operator result or atomic private viewer file. Wait for replacement in `S/test/support/enrichment_demo_process.py:181-189` and `S/tool/demo/test/browser_enrichment_demo_test.dart:531-538`. |
| `E/test/install.dart:215-250,265-291`, `E/test/console_sign_in.mjs:66-74`, `P/test/native_image.py:332-342,366-379` | Check message and row in the test stack, including the interactive recipe driver. Leave the human prompts and synchronous first-admin calls alone. |

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Order | #148 first | Open first | high | yes | user |
| S2 | Scope | One network | Public proxy | high | yes | user |
| S3 | Activation | Save files and profile in `.env` | Repeat flags | medium | yes | user |
| D1 | Capacity | Four places | Connection count | high | yes | user |
| D2 | Lifetime | Next event, owned session | Inline or durable job | medium | no | agent |
| D3 | Install | Host or profile | Bake settings into image | medium | yes | user |
| D4 | Site | Stock routes and limiter | Open site | high | yes | user |
| D5 | Callers | Observe mail and commit | Retry proof | low | no | agent |

## Assumptions

- **A1:** Compose restarts nginx with the new app address on a normal full update. The reviewer observed it on Engine 29.6.0 with Compose 5.1.4 only. Not checked on 29.10.2 with 5.8.1 because that pair needs the other runner. Depends on it: D3 and task 3.2.

## Carried constraints

- **C1:** Count work after reply and disconnect. Kind: invariant. Destination: spec: specs/code-sign-in/spec.md → Requirement: Four active sign-in calls
- **C3:** NAT shares the sender limit. No reserved place or protection against replacement of a known address's code. Kind: deliberate gap. Destination: ADR 0052
- **C4:** Only restricted HTTPS may expose the installation. Ports do not isolate cookies. Kind: invariant. Destination: ADR 0052
- **C5:** A reply proves neither delivery nor commit. Kind: invariant. Destination: doc comment: correlia_server/lib/src/endpoints/code_sign_in_endpoint.dart CodeSignInEndpoint.requestCode
- **C6:** The early answer does not hide every sign of an invitation. The owner accepted both limits below on item 615: "Yes, write them down". Kind: deliberate gap. Destination: ADR 0052

## Diagrams (FULL)

T1. Components
```mermaid
flowchart LR
  Client --> nginx
  nginx --> API --> PostgreSQL
  nginx --> Web --> PostgreSQL
  API --> SMTP
```
T2. One place
```mermaid
stateDiagram-v2
  Free --> Reserved: admit
  Reserved --> Working: event or inline
  Reserved --> Free: cannot start
  Working --> Free: cleanup ends
```
T3. Ordinary request
```mermaid
sequenceDiagram
  Client->>API: request code
  API-->>Client: reserve and reply
  API->>Session: next event, lookup
  Session->>Mail: send if admitted
  Source->>Web: alert
  Web-->>Source: accepted
  Mail-->>Session: accepted or failed
  Session->>API: settle, close and release
```
T4. Proof
```mermaid
flowchart TD
  TLS --> Site{Host and peer}
  Site -->|wrong| Refusal
  Site -->|RPC| API[Call list and proof]
  Site -->|upgrade| Live[Session and role]
  Site -->|hook| Source[Source credential]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation | Authority |
|---|---|---|---|---|
| Places | API isolate | Process | Completion or exit | Memory |
| Codes and sessions | Auth module | E4-E8 | Use, expiry or revocation | PostgreSQL |
| Sender allowance | nginx | Shared zone | Drain, eviction or restart | Peer IP entry |
| Site and key | Operator | Installation | Replace and reload | Private files |

## Failure & Visibility (FULL)

| Failure | Effect | Recovery | Retry safe? | Visible to |
|---|---|---|---|---|
| Full | D1 replies | Ask again | Yes if refused | Person may only notice missing mail |
| Exit or mail failure | Uncommitted work lost | Restore service | New code can replace old | Person and operator |
| Site or upstream down | Requests fail | D3 | Check state before repeating writes | Client and operator |
| Stream ends | No updates | Reconnect and refresh | Reads only | Console |

## Resource Bounds (FULL)

| Resource | Bound | At capacity | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Proof transactions | Four calls, up to two connections each of ten | No waiter | Existing DB and E19 mail waits | Other work can still contend |
| Detached input | One RPC string per place | No backlog | No new deadline | Same maximum |
| Rate state | D4 zone and burst | 429 | Rate drains | NAT contention |
| Requests and streams | D4 and host limits | 413 or no new connection | nginx I/O limits | No new application buffer |

## Flow & State Gaps (FULL)

Membership at lookup wins. Replies need not follow commit order. A conflicting send can fail. Only a committed replacement wins. A late send cannot undo rollback. A crash can lose an acknowledged request. Nothing replays it. Check identity before repeating an ambiguous exchange.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Reason | Reconsider if |
|---|---|---|---|
| D1-D2 | Yes | Proxy cannot count detached work | Framework adds matching admission |
| D3-D4 | Yes | One origin and network | Topology changes |
| D5 | Yes | Mail races commit | Protocol gives a private commit signal |
| Mail queue or retry | No | Loss accepted | Delivery guarantee required |
| Authentication wrapper | No | D1 permits the short lookup | Session lookup starts holding a connection across proof |

## Risks / Trade-offs

One IP can send six calls at once and briefly occupy all places. The limit covers sustained requests, not fairness. Anyone admitted who knows an invited address can replace its code or exhaust its hourly allowance.

Only remote callers on the listed network can try to infer an invitation. A wrong code can take longer to refuse for an invited address because the server checks a slow hash. A caller who knows three invited addresses can occupy three places and infer whether another request held the fourth from the setup busy reply. Neither signal changes the ordinary request's reply. The owner accepted both rather than extend #148 beyond that reply.

[ADR 0049](../../../docs/adr/0049-local-production-listeners.md#consequences) still applies to HTTP. The HTTPS cookie belongs to the DNS name, not `127.0.0.1`, even when that name resolves there. Another HTTPS port on the same name can receive it. Changing origin does not revoke old sessions. Sign out locally before switching. The local page is no longer an allowed browser origin. Local native tools still work.

## ADRs

- **In force, constraining this change:** 0014, 0029, 0041 and 0045 through 0051.
- **To record during apply:** ADR 0052 or next free. Record D1's short optional session lookup and both accepted invitation signals in C6. Replace only 0046's accepted pool stall and local-only assumptions, 0048 and 0049's local-only reach and 0051's prohibition on any other publication. Keep the local cookie warning, private listeners and manual recovery. Update `openspec/architecture.md:93-109,358-363` and its ADR index.

## Trial evidence

On 2026-12-25, `mise run package:build` produced the x86-64 image from `754caf09`. Used Engine 29.6.0, Compose 5.1.4, D3's nginx 1.30.9, a disposable bridge, free loopback ports, private PostgreSQL, NATS, demo mail and a self-signed certificate. With the earlier site, headless Chromium 161 and Playwright 1.66.1 passed claim, ordinary sign-in, reload, live alert delivery and sign-out. Cookie eligibility excluded numeric loopback and included another TLS port of the same name. The person cookie alone could not submit an alert. Wrong Origin got 400. A mixed burst returned both 200 and 429.

With the revised D4 file and image built at `02cd922f6a`, `nginx -t` passed for both upstream forms. A trusted test client received the HTTPS config, claimed the admin, read with the cookie and submitted a real path-token alert (202). Wrong Host got 421. GET on an RPC and five denied routes got 403. A stopped app timed out at the client (499 in the log). A closed port at the old upstream address gave 502. All 13 records in the closed-port trial matched the format, the denied address matched the bridge gateway, and 202 and 502 kept both statuses. Neither log showed the query canary, path token, emailed code, session cookie or installer token.

`docker compose config --format json` on 5.1.4 rendered all five D3 choices using the shipped templates, a scratch HTTPS overlay and made-up settings. Explicit file lists selected the intended sender, base, mailbox and SMTP fixtures. A later plain command still selected packaged HTTPS. This checked selection only, not startup.

No new sign-in implementation, routed peer, host deployment, second allowed sender, real SMTP, HMAC, pressure, revocation, arm64, second Docker pair or suite ran in these trials. No browser rerun on D4.
