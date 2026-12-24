# Local production on Linux
## Triage
| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Startup configures Serverpod, the console policy and first-admin setup. |
| T2 State | No | The setup row, session and code lifetimes do not change. |
| T3 Concurrency | Yes | Listeners open before setup finishes. A restart can replace an unclaimed token. |
| T4 Boundaries | Yes | Bind addresses, configuration and browser requests cross the process boundary. |
| T5 Volume | No | No new storage or queue. The RPC body limit is fixed. |
| T6 Risk | Yes | A wildcard listener exposes sign-in. A wrong origin can spend an invitation's code requests. |

TIER: FULL
## Context
### What differs from the packaging plan on main
Baseline `ea2e6d72`, including [#158](https://github.com/sh1ny/correlia/pull/158). Below, `lib/`, `config/` and `test/` start at `correlia_server/`, `P/` at `tool/packaging/`.

- Production already parses and can start. The refusal is in `lib/src/console/console_access_policy.dart:9-19`, not the command line (`lib/src/runtime/process_options.dart:81-86,130-139`). `lib/src/runtime/registry.dart:97-102` also omits first-admin setup. `config/production.yaml:8-45` still names example hosts, Insights and a 524,288-byte limit.
- The ten listed calls, including the stream, already require the right role. `lib/server.dart:145-151` installs `restrictCalls`. `lib/src/people/sign_in_module.dart:68-140` filters methods and streams and wraps device sign-out. `lib/src/people/people.dart:29-53` checks admission and the current role. `lib/src/endpoints/alert_console_endpoint.dart:10-35` guards live access. `test/e2e/call_access_e2e_test.dart:24-104,159-247,250-298,393-490` tests the table, anonymity, unlisted calls and role changes. The table agrees with the plan.
- Three expectations now conflict: `test/unit/console/console_access_policy_test.dart:35-37`, the production row of AC4 (`test/e2e/call_access_e2e_test.dart:300-390`) and `test/e2e/icinga2_stream_consumer_e2e_test.dart:111-123`. Replace those negatives only. The Icinga setup requirement also still says development/test. Preview and simulation already refer to the shared policy (`openspec/specs/integration-generic-webhook/spec.md:253,290-292`, `openspec/specs/rule-simulator/spec.md:73-75`).
- Serverpod checks the cookie **marker**, not the presence of a cookie. `lib/src/people/code_sign_in.dart:78-97` already refuses both exchanges from pages without that marker. It does not guard a marker-free code request. `test/support/sign_in_process.dart:21-36` substitutes a different origin and cookie setting. `test/support/child_server.dart:192-200` injects an Insights port, which by itself creates an incomplete server once YAML omits Insights (`serverpod_shared/lib/src/config.dart:238-251,521-535,1467-1480,1644-1657,1974-1985`).
- PR 1 already compiles both targets, sets the right web API URL and tests real mail, hashing, native sign-in and delivery, but in development in a loopback-only namespace (`P/stage.sh:28-31,35-50`, `P/test/compose.yaml:17-33,83-103`, `P/test/native_image.py:69-72,251-287`). The evaluation settings already match the intended local values (`tool/evaluation/development.yaml:1-23`). Keep that bundle independent.
- PR 2 already handles remote submission, including required STARTTLS on any non-465 port. A late message after rollback has an unusable code, not ten minutes of validity (`docs/sign-in.md:9-29`, `lib/src/people/sign_in_module.dart:30-45`). Do not change mail. The roadmap still says single binary and later TLS (`openspec/roadmap.md:167-173`); the approved native folder and PR 5 sequencing do not add work to this server change.
## Decisions
### D1: Select the socket address at startup
- **Choice:** In production only, resolve `CORRELIA_LISTEN_ADDRESS` in `ProcessOptions.parse` after mode selection. Unset means `127.0.0.1`. Accept only that literal and `0.0.0.0`. Reject other values with the existing usage error before constructing the pod (`lib/server.dart:42-50,116-121`). No shipped command selects the wildcard here. Reserve it for the later isolated container with host publication limited to loopback. A trusted setting, not a Docker detector, controls it.
- **Rejected:** `publicHost` advertises a URL. Neither it nor a proxy changes which sockets accept traffic. A firewall or a second HTTP server would leave the original wildcard socket or replace Serverpod dispatch.
- **Reversal cost:** medium
- **Important:** yes, this key binds later installs.
- **Chosen by:** user, packaging section 3.
### D2: Keep Serverpod 4.1.0 and use the Dart bind hook
- **Choice:** Pass the selected address to `ServerpodAdapter`. Scope [IOOverrides.runZoned](https://api.dart.dev/dart-io/IOOverrides/runZoned.html) to `pod.start` (`lib/src/runtime/serverpod_adapter.dart:41-54`). Replace the address of Serverpod's wildcard TCP binds only. Delegate to `ServerSocket.bind` in the captured parent zone to avoid recursion. Preserve port, backlog, shared and v6Only. Do not override connect, DNS, file operations or global IO. Both guarded and stdin-owned starts use this path.
- **Rejected:** Upgrading or forking would still require an address change. No new dependency. The earlier interpreted test-mode experiment is not compiled evidence. Require LP1 on the real candidate.
- **Reversal cost:** low
- **Important:** no, this is a replaceable implementation of D1 using the approved SDK hook.
- **Chosen by:** agent, retaining the plan's implementation after checking the alternatives.

[4.1.0 ServerConfig](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod_shared/lib/src/config.dart#L494-L535) has no address field. [API](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/server/server.dart#L182-L186) and [web](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/web_server/web_server.dart#L152-L156) pass `anyIPv6` through Relic to Dart (`relic_io/lib/src/adapter/bind_http_server.dart:20-45`). The same files in [4.1.2](https://github.com/serverpod/serverpod/tree/4.1.2/packages) and [4.2.0](https://github.com/serverpod/serverpod/tree/4.2.0/packages) still hardcode it. Pub's latest stable, [4.2.0](https://pub.dev/packages/serverpod/versions/4.2.0/changelog), defaults to native HTTP, outside Dart's bind hook. An upgrade would need `httpAdapter: io`, coordinated changes to nine Serverpod pins and `relic_core` across `correlia_server/pubspec.yaml:25-27,39-41`, `correlia_client/pubspec.yaml:10-11` and `correlia_flutter/pubspec.yaml:36-37`, Relic 2.0 and native assets, lock resolution, regeneration and renewed socket and auth checks.

The Serverpod team maintains both packages. [Pub](https://pub.dev/packages/serverpod/versions) lists 4.2.0 on December 5, 2026. The advisory feeds for `serverpod`, `relic_core` and `relic_io` listed none at planning. The [license terms](https://github.com/serverpod/serverpod/tree/4.1.0#license) distinguish the SSPL server from the client. Relic uses BSD-3. Self-hosting an app is supported. That alone does not clear closed-source redistribution. No new packages ship here. Pub searches for Serverpod binding and Relic CORS found no adapter that sets the address of these two existing listeners or enforces a per-method origin rule.
### D3: Use the existing sign-in path
- **Choice:** Use LP4, `requireSsl: false` for local PostgreSQL and [Serverpod cookie settings](https://docs.serverpod.dev/concepts/authentication/web-authentication) with `authCookie.secure: false` for local HTTP only. Keep host-only, `/` and Lax defaults. Serverpod writes HttpOnly cookies and withholds the token (`serverpod_shared/lib/src/config.dart:1146-1155`, `serverpod/lib/src/server/auth_cookie.dart:26-51,124-137`). Set `database`, `serviceSecret`, `emailSecretHashPepper` and `serverSideSessionKeyHashPepper` in the private `production:` passwords section. Supply the storage key, ingest inputs and working SMTP as today. No embedded data path, Redis, Insights or request logs. Use the existing `web/app` build and local `SERVER_URL` (`lib/src/runtime/console_subsystem.dart:24-46`, `correlia_flutter/lib/client.dart:16,28-33`).
- **Rejected:** A second session provider, first-admin command or role table would bypass the one-time setup and current-person checks. Keep `FirstAdminSubsystem` in its existing order and add production to its mode list. Only `api` and `all` run it (`lib/src/people/first_admin.dart:150-175`, `lib/src/runtime/role_runtime.dart:88-93,124-146`).
- **Reversal cost:** medium
- **Important:** yes, people see the URL and installation rules.
- **Chosen by:** user, packaging section 3 and ADRs 0046-0048.
### D4: Check the two public methods before code work
- **Choice:** Route both `CodeSignInEndpoint` methods through one helper before calling `CodeSignIn` (`lib/src/endpoints/code_sign_in_endpoint.dart:11-24`). Check Origin when supplied. Native omission passes. Require POST first, because browsers send no Origin on a simple GET and Serverpod accepts arguments in the URL.
- In every mode refuse a missing request or non-POST with the existing console denial before checking Origin. Then call `SignInRuntime.check` and retain `server_starting` (`lib/src/people/sign_in_runtime.dart:17-28`). In `ConsoleAccessPolicy.check` keep the request and `api` or `all` requirements. Return for production after these checks. Preserve the development/test peer, Host and Origin checks, including in evaluation. Refuse staging.
- Only in production, compare a present Origin directly to `session.serverpod.config.allowedOrigins`. Require exactly one raw matching value. Reject repeated or joined values and `null` as text. Use [Serverpod settings](https://docs.serverpod.dev/concepts/lookups/configuration-reference) for `SERVERPOD_ALLOWED_ORIGINS` and `SERVERPOD_AUTH_COOKIE_SECURE` (`serverpod_shared/lib/src/config.dart:1996-2042`). Never infer authority from Host, peer or forwarded headers. Keep both installer proofs and page cookie requirements.
- **Rejected:** CORS response headers do not prevent mail. [Serverpod 4.1.0](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/server/server.dart#L332-L352) uses the first value, normalizes it and gates [WebSockets](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/server/server.dart#L441-L450) and [marked calls](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/server/server.dart#L539-L559). Keep those checks. A path filter would miss alternate RPC encodings. Relic supplies raw headers, not the method policy. No URI parser or second allow-list.
- [Server.addMiddleware](https://github.com/serverpod/serverpod/blob/4.1.0/packages/serverpod/lib/src/server/server.dart#L168-L172) could check every API request but would need the same POST rule. Applying it globally would also affect health and WebSocket GETs. Scoping it by URL would repeat the dispatch rules for both RPC forms (`serverpod/lib/src/server/server.dart:507-524`). The helper runs after dispatch and only on these two calls.
- **Reversal cost:** medium
- **Important:** yes, this changes how clients may submit codes.
- **Chosen by:** user for the production origin rule in packaging section 3. The coordinator requested POST in every mode after review B1 and will put that extension to the owner with build approval.

No repository caller needs GET. `correlia_client/lib/src/protocol/client.dart:103-130` uses Serverpod's native and browser POST transports (`serverpod_client/lib/src/serverpod_client_io.dart:58`, `serverpod_client/lib/src/serverpod_client_browser.dart:71`). That covers Flutter, the demo, simulator and native tests (`correlia_flutter/lib/src/console_session.dart:55-59`, `correlia_server/tool/demo/operator.dart:62-65`, `correlia_server/tool/simulate.dart:102-104`, `test/support/test_people.dart:61-64`). Raw callers post bodies too: `test/support/sign_in_process.dart:44-59`, `test/support/enrichment_demo_process.py:165-188`, `docs/verification/m2-real-feeds/drive.py:37,87-94`, `tool/evaluation/bundle/dead-letters:28,48-52`, `tool/evaluation/test/browser.mjs:37-50`, `tool/evaluation/test/install.dart:147,180-185,351-353` and `P/test/probe.py:17-25`.
### Decision summary
| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Local production after #158 | Remote access now | high | yes | user |
| D1 | Listener | Loopback default, private container option | Advertised host or proxy alone | medium | yes | user |
| D2 | Implementation | Scoped Dart hook on 4.1.0 | Upgrade or fork | low | no | agent |
| D3 | Identity | Existing setup, cookies and roles | New auth path | medium | yes | user |
| D4 | Public code methods | POST first, then the mode's origin policy | CORS or API-wide middleware | medium | yes | user for production origin, coordinator for POST pending owner confirmation |
## Assumptions
- **A1:** The scoped override reaches both sockets in the compiled Linux candidate. The earlier test ran from source and cannot establish this. Task 3.2 checks the actual executable before task 3.3 relies on it. If either socket escapes the override, stop rather than widen access.
## Carried constraints
- **C1:** Never deploy the wildcard directly on a host. Access from another machine requires the later HTTPS boundary, Secure cookies and #148 first. Kind: deliberate gap. Destination: ADR 0049
- **C2:** A native HTTP adapter bypasses the Dart hook. Repeat the compiled check before changing adapters or SDK versions. Kind: invariant. Destination: doc comment: correlia_server/lib/src/runtime/serverpod_adapter.dart ServerpodAdapter.start
- **C3:** Both ordinary methods require POST before the origin check. Neither may rely on a cookie marker for that check. Kind: invariant. Destination: spec: specs/code-sign-in/spec.md → Requirement: Local production sign-in
## Diagrams (FULL)
```mermaid
flowchart LR
  Options --> Adapter --> Serverpod
  Serverpod --> API --> Policy --> People
  Serverpod --> Web
  Registry --> Setup --> PostgreSQL
  People --> PostgreSQL
```

```mermaid
sequenceDiagram
  participant S as Server
  participant D as Database
  participant B as Browser
  S->>S: Open local listeners
  B->>S: Eligible call during startup
  S-->>B: server_starting
  S->>D: Replace unclaimed proof under lock
  S->>S: Log new token if issued, then mark ready
  B->>S: Request code with installer token
  S->>S: Send code to installer mailbox
  B->>S: Claim with token and code
  S->>D: Commit admin, session and closed setup together
  S-->>B: HttpOnly cookie
```

```mermaid
flowchart LR
  Page[127.0.0.1:18082] -->|Origin| API[127.0.0.1:18080]
  Native -->|No Origin| API
  API -->|Ordinary code calls| POST --> Origin --> OTP
  API -->|Cookie or stream| Serverpod --> Session --> Role
  API -->|First admin| Token --> OTP
```
## State & Ownership (FULL)
| State | Owner | Lifetime and invalidation | Authority |
|---|---|---|---|
| Bind choice and settings | Startup | Read once per process, restart to change | Parsed options and pod config |
| Installer proof | FirstAdmin | Replace before claim, never reopen after claim | Locked setup row, not log history |
| Role | People | Recheck every call and during subscriptions | Active person row |
| Codes and sessions | Serverpod auth module | Replace or consume codes, expire or revoke sessions | Database, not cookie or client |
## Failure & Visibility (FULL)
| Failure | Result and recovery | Retry and visibility |
|---|---|---|
| Bad setting, occupied port, missing pepper or database failure | No ready server. Correct the input and restart. Never retry on a wider address. | Operator sees startup failure. Check the latest token. |
| Wrong origin, absent authority or early call | Refuse before business work. Only an eligible early caller gets `server_starting`. | Client can retry after correction or readiness. |
| Mail failure or crash | Roll back incomplete work. Ordinary requests keep the generic reply. | Operator sees a category or process exit. Request a fresh code within existing limits. |
## Resource Bounds (FULL)
| Resource | Bound and overflow | Timeout | At 10x / 100x |
|---|---|---|---|
| Listeners and RPC body | Two sockets, 2,621,440 bytes per RPC. Serverpod rejects excess. | Existing transport limits | Same sockets and per-call bound. Concurrent bodies still add up. |
| Origin check | One value against the configured list, one entry shipped. Reject duplicates. | Synchronous | No request history or DNS. Cost per call stays fixed for that list. |
| Codes and mail | Five requests per address per hour, five guesses. No new queue. | Ten-minute code, 15-second send wait | Many addresses can exhaust the ten-connection pool at either load. No throughput guarantee before #148. |
## Flow & State Gaps (FULL)
Before readiness even an eligible session cannot read. Startup replaces pending setup under a row lock. After a lost claim response, sign in normally if committed, otherwise use the latest proof. A failed or late mail cannot commit a rolled-back request. Revocation and expiry keep the existing one-minute stream bound. See `lib/src/people/first_admin.dart:21-49,102-125`, `lib/src/people/sign_in_module.dart:17-45` and ADRs 0046 and 0048.
## Mechanism Ledger (FULL)
| Mechanism | Build? | Reason and reconsideration |
|---|---|---|
| Scoped bind | Yes | The default socket accepts remote traffic before any endpoint runs. Remove when the SDK can bind both listeners directly and LP1 passes. |
| Public POST and origin check | Yes | A page can send an originless GET. Remove when Serverpod enforces LP7 without a marker. |
| Peer filter, proxy, extra session checks or retries | No | The listener limits reach and existing auth decides access. Revisit network policy only with the later deployment changes. |
## Risks / Trade-offs
A healthy image can still lack working native hashing. Keep the mailed sign-in and delivery checks. A private network can hide wildcard sockets. Inspect both kernel socket tables, not only published ports. The local HTTP exception does not protect against a compromised host.
## ADRs
ADRs 0001, 0044 and 0046-0048 apply. During apply record ADR 0049 and update the architecture index. Supersede only ADR 0048's development/test-only clause, not its role table or the evaluation network.
