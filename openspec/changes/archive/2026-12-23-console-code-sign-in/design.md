# Console code sign-in

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Two forms and a session controller join the list shell and generated client. |
| T2 State | Yes | Address, code, confirmation, identity and sign-out have different lifetimes. |
| T3 Concurrency | Yes | Navigation can overtake a request or a live update. |
| T4 Boundaries | Yes | Two browser paths and credentialed HTTP and WebSocket traffic. |
| T5 Volume | No | This adds one form and one current person per tab, no history or collection. |
| T6 Risk | Yes | The browser handles the installer token and the person's session. |

TIER: FULL

## Context

Scope and size are in proposal.md. Base: `81348864`, after PR 147. No change to the server.

- `correlia_flutter/lib/client.dart:24-29` creates one generated client with connectivity monitoring. `correlia_flutter/lib/main.dart:19-24,53-87` uses path URLs and starts both controllers at the app root. The parser maps everything except `/incidents` to Alerts and restores by enum name (`correlia_flutter/lib/main.dart:102-121`). The list shell retains both pages by index (`correlia_flutter/lib/main.dart:145-155,347-369`). `correlia_server/lib/src/runtime/console_subsystem.dart:52-57` mounts the built Flutter app at `/`.
- Both lists subscribe to `alertConsole.wakeUps` (`correlia_flutter/lib/src/console_api.dart:20-21,79-80`). Disposal invalidates older work and cancels subscriptions and timers (`correlia_flutter/lib/src/alert_feed_controller.dart:356-367`, `correlia_flutter/lib/src/incident_feed_controller.dart:798-813`). List denials include 401 and 403 (`correlia_flutter/lib/src/console_connection.dart:29-32`). The denial text still says sign-in is unavailable and directs everyone to localhost (`correlia_flutter/lib/main.dart:478-485`).
- Generated requests return void. Both exchanges return `AuthSuccess`, not a person (`correlia_client/lib/src/protocol/client.dart:108-125,198-223`). `me.get` requires login and returns the active person's ID, email and role (`correlia_server/lib/src/endpoints/me_endpoint.dart:9-23`, `correlia_server/lib/src/people/people.dart:28-33`). The wire role is `incidentOperator` (`correlia_client/lib/src/protocol/person_role.dart:15-24`). The module keeps only current-device sign-out, with local and active-person checks (`correlia_server/lib/src/people/sign_in_module.dart:77-99`).
- A request can return normally without mail. The ordinary call hides even an invalid address (`correlia_server/lib/src/people/code_sign_in.dart:15-31`). Setup rejects a bad token or invalid email separately but hides delivery, limit and busy failures (`correlia_server/lib/src/people/first_admin.dart:63-68,86-94,135-143`). Unclaimed starts replace the logged token (`correlia_server/lib/src/people/first_admin.dart:34-48,171-173`). Claims check the address and request, then create the admin and close setup (`correlia_server/lib/src/people/first_admin.dart:105-127`). Both exchanges collapse failures into one refusal (`correlia_server/lib/src/people/code_sign_in.dart:81-87,103-110`). Inviting does not send an invitation email (`docs/sign-in.md:72`).
- The evaluation build supplies the API URL (`tool/evaluation/build.sh:44`). `tool/evaluation/development.yaml:1-10,17-20` sets the ports, plain HTTP cookie exception and sole origin. The existing Chrome check signs in by fetch, not the forms, and measures remaining cookie lifetime against wall time (`tool/evaluation/test/browser.mjs:23-35,44-52`). Its caller already claims the admin and runs Chrome before and after restart (`tool/evaluation/test/credentials_test.dart:262-286`).

## Decisions

### D1: Use the browser cookie and ask for the current person

- **Choice:** Set `cookieAuth = kIsWeb` and attach `FlutterAuthSessionManager()` on the existing client before any calls. Restore through `me.get`, never status validation, profile, session scopes or stored identity. Sign out this device once. Treat a missing reply as unconfirmed.
- **Rejected:** A bearer in script would expose a usable secret. Automatic status validation would rely on a disabled method. Persisting a pending sign-out could end a later session.
- **Reversal cost:** medium
- **Important:** yes, binds the browser and server boundary.
- **Chosen by:** user, in the approved cookie and console plan.

### D2: Keep form navigation separate from the list tabs

- **Choice:** Extend the existing parser and delegate with explicit `/sign-in` and `/first-admin` paths. Keep one list shell across tabs and put each standalone form outside it. Use `/incidents` after either confirmed entry.
- **Rejected:** Gating the app would break anonymous reads. A new router adds a second navigation convention. The mockup's first-use destination needs the excluded wizard.
- **Reversal cost:** low
- **Important:** yes, changes where the installer lands.
- **Chosen by:** agent, on the coordinator's delegation. The owner approved it with the design on 2026-12-22.

### D3: One controller for the browser's identity

- **Choice:** An app-owned notifier calls a small injected adapter over the generated client. The page owns its fields. The existing list subtree owns and disposes its two controllers together. Pass the real adapter at startup and hand-written fakes in widget tests.
- **Rejected:** Giving each list its own identity lookup lets a late answer from the hidden tab undo sign-out. Keeping the old list controllers across sign-out retains personal state.
- **Reversal cost:** low
- **Important:** no, internal ownership only.
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Order | Optional sign-in | Gate lists now | medium | yes | user |
| S2 | Pilot | Existing local access boundary | Custom infrastructure and wider access | low | yes | user |
| D1 | Proof | Cookie and current person | Script bearer, status validation, retry | medium | yes | user |
| D2 | Navigation | Direct paths, both land on Incidents | Gate, new router, wizard | low | yes | agent |
| D3 | State | Single controller, form-local fields | Per-list identity | low | no | agent |

## Assumptions

- **A1:** The 4.1.0 Flutter manager exposes the core behavior below and resolves with this workspace's pinned SDK. The Flutter auth package is not yet a console dependency (`correlia_flutter/pubspec.yaml:26-38`). The installed core client source supports this sequence, but its wrapper and runtime interaction with the restricted server need verification before D1. Task 1.1 checks the resolved sources, then the live cookie check proves it. Stop on contrary evidence.
- **A2:** A fresh browser with the built app can submit the two forms through Flutter semantics in all three engines. The earlier experiment used a probe, not these controls. Exercise a real field, submit and live open in each engine before relying on that driver for group 4. Do not add a test-only login path.

## Carried constraints

- **C1:** Lists stay public to existing local callers in this stage. Kind: deliberate gap. Destination: spec: specs/operator-console/spec.md → Requirement: Optional sign-in pages.
- **C2:** An acknowledgement is not proof of mail. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Request and enter a code.
- **C3:** Only the server confirms the browser identity. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Confirm the browser session.
- **C4:** Never remember or retry sign-out. Kind: rejected alternative. Destination: spec: specs/operator-console/spec.md → Requirement: Sign out this browser once.
- **C5:** Setup is not a public status check. Kind: invariant. Destination: spec: specs/operator-console/spec.md → Requirement: Claim the first admin in the console.

## Diagrams (FULL)

T1. Components

```mermaid
flowchart LR
  Router --> Forms
  Router --> Shell
  Forms --> Identity
  Shell --> Identity
  Shell --> Lists
  Lists --> Client
  Identity --> Adapter --> Client
  Client --> API
```

T2. Form steps

```mermaid
stateDiagram-v2
  [*] --> Details
  Details --> Requesting: submit
  Requesting --> Details: error
  Requesting --> Code: acknowledged
  Code --> Details: Use another address
  Code --> Entering: submit
  Entering --> Code: refused
  Entering --> Confirming: success
  Confirming --> Incidents: matching person
  Confirming --> Unconfirmed: no match or no answer
  Unconfirmed --> Details: start again
```

T3. Sign-out with an older read in flight

```mermaid
sequenceDiagram
  participant UI
  participant State
  participant API
  State->>API: read person
  UI->>State: sign out
  State->>State: invalidate old results and clear local view
  State->>API: sign out this device once
  API-->>State: older read
  State->>State: discard
  API-->>State: confirmation or transport failure
  State-->>UI: no person, warn if unconfirmed
```

T4. Browser boundary

```mermaid
flowchart LR
  Form -->|POST proof| API
  API -->|Set-Cookie| Browser
  API -->|masked success| Manager
  Browser -->|credentialed person read| API
  Browser -->|cookie handshake| Socket
  API -->|email and role| Shell
```

## State & Ownership (FULL)

| State | Owner | Lifetime and invalidation | Authority |
|---|---|---|---|
| Path | Router delegate | Browser history, no fields in route data | Current path |
| Token, email, code, focus and inline error | Mounted form | Clear code on step exit, token on invalidation or leaving setup, all fields on completion or disposal | Input only |
| Busy operation and current generation | Session controller | One tab. Invalidate obsolete reads on entry, sign-out or disposal. Suppress stale page callbacks on navigation | Controller |
| Current person or unconfirmed status | Session controller | Memory only until next confirmation or clear | `me.get` |
| Cookie | Browser, from server response | Until revoked, expired, removed or replaced | Server session |
| Masked auth metadata | Module manager | Restore without validating through status. Clear on refusal and sign-out | Never evidence of a person |
| Filters, focus, selection, expansions, counts, source display, subscriptions | Current list subtree | Keep across tabs. Dispose together at identity boundaries. Rebuild from fresh reads | Public server snapshots for list data |

### Client and navigation

Pin `serverpod_auth_core_flutter: 4.1.0`. It holds the session manager that `serverpod_auth_idp_flutter` 4.1.0, the package used in the experiment, only re-exports. The larger package also brings in `google_sign_in_web`, whose plugin registration requests `https://accounts.google.com/gsi/client` on every page load, even without a Google button. The smaller package adds 18 packages to the lockfile instead of 42 and leaves `xml` at 7.1.0. The coordinator chose this on 2026-12-22, after the owner's approval and design review round 2. If the live cookie check needs anything from the larger package, stop and ask. Use the existing API URL, not a hardcoded host. Keep the local development and private demo origins separate from evaluation.

1. Start the list independently of identity restoration. Call `client.auth.restore()` rather than `initialize()` or `validateAuthentication()`, then `me.get()` even if storage is empty. Do not let a local storage error prevent the cookie check or block list startup. Publish only a current answer. Display viewer, operator or admin by exhaustive role mapping, never an ID. A new page load rechecks the role. No new polling or cross-tab protocol.
2. Use the existing path strategy and distinct page keys. Do not feed form routes to the list index. Keep ordinary tab history, scroll and selection unchanged. No setup discovery or automatic redirect away from direct form URLs. On submit, freeze the inputs, ignore duplicate Enter or tap, and keep one operation in flight across route changes. Discard outdated callbacks. A completed server operation can still change the cookie even after navigation. Reconcile with a fresh person read on the list after such an exchange, without forcing a redirect.
3. Trim the address, check for a full email and require a nonempty trimmed setup token. Send the snapshot to `codeSignIn.requestCode(email)` or `firstAdmin.requestCode(token,email)`. Treat ordinary acknowledgements alike. At setup request only, map `SignInRefusedException` to the drawn token error and `PeopleException` with `invalidEmail` to the address error. Keep the token and address in the form for "Use another address". Clear the code on return. Do not submit automatically.
4. Strip whitespace from code input and validate exactly six ASCII digits as text. Never implement mock magic values. Call `codeSignIn.signIn(email,code)` or `firstAdmin.claim(token,email,code)`. On a masked success use `client.auth.updateSignedInUser(result)` and confirm via `me.get`. Require the submitted email, normalized as in `correlia_server/lib/src/people/sign_in_runtime.dart:53-59`, and admin for a claim. A refused cookie can leave an older session intact. Never show an unrelated person as success. If proof is missing, clear local metadata and give recovery instructions. A lost exchange reply may mean setup finished. Offer reload to check the session or ordinary sign-in rather than resubmitting the claim.
5. Keep an authorization failure on `me.get` separate from a real list denial. Preserve the list denial and manual retry path. Correct the obsolete denial explanation without telling evaluation users to switch to localhost. Do not claim that signing in grants list access.
6. On sign-out hide the person immediately, discard any form, and retire the list subtree including both controllers, the shared source IDs and the denial notifier. Let the module close its streams and call `client.auth.signOutDevice()` once. Do not pre-clear the manager before the call. Require a true result for confirmation. On false or exception clear any remaining local manager state with `updateSignedInUser(null)` if needed and warn that reloading may bring the person back. Do not re-read the person on reconnect after this attempt. Remount a clean anonymous list on the current list path after settlement. Browser history cannot restore the disposed tree. A new page load or deliberate sign-in starts a new check.

### Binding screens and proposed exceptions

Owner-confirmed snapshot, 2026-12-22. No source commit exists. The reference directory is `F:/Dev/study/correlia-overall-design/final/`, available under `/mnt/f/Dev/study/correlia-overall-design/final/` on the planning machine. It is not a build or test input. Verify the SHA-256 values before making comparison images. Stop on mismatch.

| File | SHA-256 |
|---|---|
| `console.html` | `8786acd8e472e535fdfef4933de228e59629f20d13a91f6d6555f5bd8afcc8e7` |
| `assets/rec.js` | `243159de603875dc49e50039b9a2da89772953045118a5d905de786df80ba2d9` |
| `assets/new.js` | `2e05fa0e53023729005337c57e3b347b5cd2b09c1d905213c7c9efc9f3a43900` |

Render `console.html?#/signin` and `console.html?person=jonas#/first-admin` with their styles and fonts. The screen sources are `assets/rec.js` lines 17, 18 and 59, `assets/new.js` lines 253 through 259 and `design.md` lines 191 through 201. Use the paths in the design document, not the mockup hashes. The mockup bar, gap notes, demo instructions and wizard are not product UI. The pictures bind every visual property and word listed in CS1's requirement. Do not replace them with PR 132 or a generic sign-in widget.

Match the centered 400 px sign-in and 440 px setup cards, 28 px padding, 24 px vertical and 16 px horizontal outer space, 18 px bold Correlia mark and 22 px heading. Preserve the drawn control heights including the 700 px boundary, large spaced 20 px ordinary code in a 44 px field versus plain setup code, monospace token, hints, quiet action, link and inline errors. Use the matching palette and local Atkinson Next (`correlia_flutter/lib/src/console_foundation.dart:15-43,63-79`). Bundle the reference's licensed Atkinson Hyperlegible Mono face and OFL locally in a Flutter-supported format for the token. The current font list contains Next (`correlia_flutter/pubspec.yaml:70-76`). No network typography or silent fallback.

Only these replacements apply to the drawings. The owner approved them with the design on 2026-12-22. `{email}` means the submitted address. Retain all other sentences, including "It works for 10 minutes.", and all controls.

| Screen | Drawn sentence | Proposed sentence | Reason |
|---|---|---|---|
| Sign-in address | An admin of your Correlia sends invitations. | An admin of your Correlia can invite you. | Inviting sends no mail. |
| Sign-in code | If {email} is invited, a six-digit code is on its way. | If {email} is invited, check its inbox for a six-digit code. | An invite does not guarantee delivery. |
| Setup | This Correlia has no admin yet. | Use this page if your Correlia has no admin yet. | Direct entry cannot tell. |
| Setup | On its first start it wrote a token to the server log. | Copy the latest setup token from the server log. | Restart replaces it. |
| Setup code | A six-digit code is on its way to {email}. | Check {email} for a six-digit code. | An acknowledgement can mean no send. |
| Setup code | The token still works. | If Correlia restarted, copy the latest setup token from the server log. | The original may no longer work. |
| Both code errors | This code is wrong or older than 10 minutes. | This code did not work. | There is only one refusal. Keep "Ask for a new one." |

The full refusal is "This code did not work. Ask for a new one." Keep "When you enter it, you become the admin and the token stops working." for a valid setup code.

For the existing list denial, keep the heading and "Try again". Body, approved by the owner on 2026-12-22: "Correlia answers this console only on the computer that runs the server, and only in development or test mode. Open it there, using the address from your setup instructions. Signing in does not change this." Both run modes are permitted (`correlia_server/lib/src/console/console_access_policy.dart:8-16`).

Drawn states: both initial and code steps, typed and focused fields, incomplete address, missing or rejected token, short code and refused code on the applicable steps. Undrawn: pending or disabled submission on each step, unavailable request or entry, uncertain claim, rejected cookie or failed confirmation, restoring or unavailable identity, both lists with the email, role and sign-out including long addresses, signing out, confirmed clear, uncertain sign-out and corrected local denial. Include recovery, focus and any other distinct state the build adds. Opus draws missing states from the existing parts before comparison, labels them as new and shows them to the owner. This plan approves no new styling.

For every screen and state, make a planned-left, built-right pair in light and dark at the same desktop and phone viewport and comparable data. Use synthetic values only. Keep the original drawn text visible for comparison and list approved edits. Strip only nonproduct chrome and explanatory notes. Store the pairs in a durable owner-accessible gallery outside Git. Commit a small evidence index with links, viewport, state, reference, differences and individual dispositions. Before the walk or PR fix every difference or obtain the owner's specific acceptance. A design change needs an approved replacement reference. Reviewers must inspect the images and difference list, not just code or the index.

### Permitted reuse

Reference only: PR 132 at `21b9869662c2bbc6e1ba70a481912b8207fee4cc`. Adapt only these files under `correlia_flutter/`, by file, never merge the branch:

| File | Keep and change |
|---|---|
| `lib/src/sign_in_pages.dart` | Keep form parts, focus and layout where they match. Replace old API, person type, exceptions, token format checks, browser helpers and copy. No mail-config branch. |
| `test/sign_in_fakes.dart` | Keep the pump and control helpers. Replace transport, replies and people with 1a contracts and controlled completions. |
| `test/sign_in_page_test.dart` | Keep interaction and focus cases. Test generic acknowledgement, repeat request and confirmation instead of old mail status. |
| `test/first_admin_page_test.dart` | Keep claim, link and back cases. Remove token bit checks and special claim refusals. Test the latest binding and interrupted claim. |
| `test/sign_in_layout_test.dart` | Keep the viewport, keyboard and theme matrix. Check the confirmed drawings, corrected text and real control sizes, including 700 px. |

No other PR 132 files, design rules, browser plumbing, pools, SQL, pending sign-out or secret checks. No code from other projects.

## Failure & Visibility (FULL)

| Failure | Visible result and recovery | Retry |
|---|---|---|
| Request fails before an answer | Stay on the step with a safe error. An acknowledged request instead shows the code step, even without mail. | User action only, a new accepted request replaces its predecessor. |
| Entry refused or interrupted | Show the generic refusal or explain that the result is unknown. Check the session by reloading a list or use ordinary sign-in if setup may have finished. | Never replay an exchange. |
| Restore, storage or identity read fails | No cached identity. A refused session means no person. For transport or storage failures tell the reader what could not be confirmed, without disabling lists. | Reload checks the cookie afresh. |
| List stream lost | Existing connection status and recovery, no form or sign-out retry. | Only existing feed recovery. |
| Sign-out fails or the tab closes during it | Clear personal state. Warn a present reader. A closed tab cannot display a warning and the cookie can remain valid. | A reader can reload and sign out again explicitly. |

## Resource Bounds (FULL)

| Work | Bound and overflow | Timeout | At 10x or 100x |
|---|---|---|---|
| Inputs | One address, token and code. Check normalized email up to 254 characters, keep token input to the logged size after trimming and code to six digits plus the drawn separator allowance. Reject overflow without submitting a truncated valid prefix. | Form lifetime | Constant per tab |
| Identity | One person, one form and one pending submission. Ignore repeated activation. Settle local restore before changing manager state. No queue. | Existing client connection timeout for RPCs. No user deadline for typing. | Each tab independent. No extra periodic calls. |
| Lists and socket | One pair of list controllers per active shell. Dispose before replacing, not on tab switch. | Existing feed timers | No new list storage or fan-out. |

## Flow & State Gaps (FULL)

A busy request looks like any other acknowledgement. A restarted server or competing claim can invalidate setup between steps. Never infer which happened. While restoring, keep local role and email hidden. Serialize manager writes and ignore an obsolete person result even if it completes after sign-out. Distinguish abandoned navigation from an answered request on a mounted page. A different tab may change the shared cookie. The next reload reads the current person, not a copy from this tab. The role shown is the last server answer, not permission to act.

## Mechanism Ledger (FULL)

| Mechanism | Build? | Consequence without it or reason to omit | Reconsider when |
|---|---|---|---|
| Single submission and stale-result check | Yes | A double submit replaces the code or an old answer restores personal state. | Library owns form lifecycle. |
| Current-person confirmation and fresh list subtree | Yes | Cookie rejection can look like success and the next reader can inherit a filter. | Console state ownership changes. |
| Status endpoint, mail probe, pending retry, custom cookie store, new access policy | No | They conflict with staged access, generic replies or sign-out rules. | A new approved contract requires them. |

## Risks / Trade-offs

- The old cookie may survive unconfirmed sign-out. Explain that risk instead of claiming revocation.
- Per-address disruption, timing disclosure and simultaneous sign-ins delaying intake remain accepted local risks. No new limiter or load test. See issue #148 for M10 work.
- **Waived by the owner on 2026-12-23, a known limit.** A late sign-in reply can replace a newer session cookie.
  - Cause: when the console's client gives up waiting for a reply, the browser does not cancel the request. The browser still stores the cookie from a reply that arrives later.
  - Trigger: the reply to one sign-in takes longer than the client's time limit, and a second person signs in from the same browser before it arrives.
  - Effect: the first person's cookie replaces the second person's. Later requests from that browser act as the first person. The console still shows the second person until its next identity check, for example after a reload.
- **Accepted by the owner on 2026-12-23, a known limit.** Signing in again with the same address can look successful when the browser refuses the new cookie.
  - Cause: the console confirms an entry by comparing the address that `me.get` returns with the address typed. The older session of the same person gives the same answer.
  - Trigger: someone who is already signed in signs in again with the same address, and the browser refuses the replacement cookie but keeps the old one.
  - Effect: the page reports a successful entry and shows the right person, but the older session stays in use and ends at its own time.
- The proof must not mistake a public stream for authenticated access. Verify cookie-mode opens and real updates separately from protected `me.get`. Check each engine on the built evaluation app with a private mailbox, not the old probe. Inspect credentialed requests, exact CORS origin, cookie header and attributes, masked bodies, storage and stream messages. Test deletion, rejection, live disconnect and reconnect, lost sign-out and fresh entry. Record every host the console pages contact. Only the local console and API addresses are expected. Preserve the anonymous package check and existing Chrome cookie checks. Assert the raw `Max-Age` value instead of measuring how fast the test ran.

## ADRs

- **In force:** 0003, 0009 as amended by 0046, 0014 and 0044. Keep generated calls, local serving and the existing access rules. The phrase "Until the console has authentication" in `openspec/specs/operator-console/spec.md:64-73` refers to access enforcement, not the arrival of optional forms. See `openspec/specs/code-sign-in/spec.md:54-60` and `openspec/specs/evaluation-packaging/spec.md:25-27`.
- **To record during apply:** none. The paths belong to the console spec and the session boundary already has ADR 0046.
