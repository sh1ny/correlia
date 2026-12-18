# Review

## Metadata

- **Round:** 28
- **Prior round:** 27 (REVISE)
- **Reviewer:** cross-model CLI (omp)
- **Reviewed:** `proposal.md`, `design.md`, `review.md`, all eleven capability deltas, the affected current requirements, `openspec/architecture.md`, roadmap M4 and M4b, strategy R17–R25, ADRs 0009, 0014, 0017 and 0042–0044, legacy audit section 6 and access-related findings, the eight requested project skills, and the Specwright review schema.
- **Source evidence:** Server startup, generated dispatch and test helpers, all seven existing endpoint families, console access policy, operator authorization and transaction handling, incident readers, feed streaming, schema and clock definitions, Flutter client and feed controllers, demo startup and ownership checks, child-server harness, setup, evaluation packaging, and the affected database, end-to-end and browser tests.
- **Verification limit:** Static design review. The available tools provided no shell for `git ls-files` or `mise exec -- openspec instructions review`. I checked source paths against the worktree’s Git index and followed the review checks in `openspec/schemas/specwright/schema.yaml`. I could not independently certify every citation's Git mode or the external SDK assumptions. No implementation tests were run. There is no `tasks.md` to review yet.

## Findings

### Critical (blocking)

None.

The revised design addresses the principal authentication, authorization and session-recovery risks identified in earlier rounds. The remaining findings concern recovery progress, reproducible acceptance scenarios and consistency between specifications. None requires reversing an owner decision.

### Moderate

#### M1. A stalled configuration refresh can stop pending-sign-out recovery

**Evidence:** `design.md:297`, D21, “A moved API address”; `design.md:1036`, Mechanism Ledger; `specs/operator-console/spec.md` CS9q and CS9r; `specs/sign-in-sessions/spec.md` SI19k.

The new configuration refresh fixes the case where a pending sign-out keeps using an obsolete API port. However, the refresh itself has no specified termination condition.

Consider this sequence:

1. A page has a pending sign-out for live session S.
2. Its send reaches the 15-second abort.
3. Before retrying, the page fetches `/assets/assets/config.json`, as D21 now requires.
4. The web listener accepts the connection but never finishes the response.
5. The correct API becomes available again.

D21 specifies what happens when the configuration fetch **fails**, but not when it remains outstanding. The 15-second abort applies to the sign-out send, not expressly to this prerequisite.

A page that awaits the refresh can therefore stop retrying S indefinitely. If it performs the refresh as part of the shared recovery loop, other eligible keys can also be held up.

This is the same failure class the mechanism ledger explicitly addresses for stalled sign-out requests. It does not require a waiting-time guarantee for the recovery queue.

The refresh needs its own cancellation rule, an explicit failure transition and protection against a late response replacing a newer client configuration. The evidence should include a configuration response that stalls, not just an API connection that fails.

#### M2. CS9r's second run assumes an eligibility ordering that the scheduler does not guarantee

**Evidence:** `design.md:297`, D21, “Recovery runs in rounds”; `specs/operator-console/spec.md:184–186`, CS9r.

CS9r's second run writes S's key during the third round, **after the twelve older keys have failed twice**.

The first round starts twelve stalled sends in pairs. With the specified two slots and 15-second aborts, the last pair fails at second 90. Its first backoff expires at second 100.

At second 90, however, the ten earlier keys have already become eligible. The second round can start immediately without the last pair.

Consequently, when the third round starts, ten keys have failed twice but two have failed only once. The test cannot assume that all twelve have failed twice at a convenient point during that round. The end of the last pair's second attempt can itself be the transition to the following round.

The production scheduling rule is sound for the owner's chosen fairness contract. The fixture should establish the insertion point from the scheduler's actual round membership rather than from an inconsistent attempt count.

A deterministic test can pause the third round after it has selected its eligible keys, retain at least one outstanding send, then append S. It should verify that S is sent after the selected keys and before any subsequent round begins.

#### M3. Two origin-mismatch scenarios still require two console-serving processes

**Evidence:** `design.md:215`, D14; `design.md:582`, C22g; `specs/process-roles/spec.md:5–19`; `specs/sign-in-sessions/spec.md:458–460` and `482–485`.

The revised SI29b correctly uses a second API process with its web server off and a test-served page on port 9082. SI29c correctly replaces the only serving process.

Two other fixtures still describe simultaneous web servers for the same installation:

- **SI29:** the first process serves web port 8082 and the second serves web port 9082.
- **SI29e:** A serves web port 8082 while B serves web port 9082 and waits for its origin to become valid.

Both processes use the same database. D14 and the process-roles requirement explicitly permit only one console-serving process per installation.

The distinction matters particularly in SI29e. The scenario exists to prove that an old-origin process refuses a session before its next periodic key check. It should not depend on running a topology that the product does not support.

The scenario can preserve the genuine API, cookie, origin and database checks by disabling the second process's web server and serving the second page from the test, as SI29b already does. SI29's simultaneous first starts need the same distinction.

#### M4. MA20g's second-stage barrier can prevent the reset it is meant to observe

**Evidence:** `design.md:105`, D5; `design.md:245–257`, D18; `specs/method-access/spec.md:229–231`, MA20g; `specs/sign-in-sessions/spec.md:25–27`, SI1d.

MA20g now establishes the barrier before the reset and covers both public key-read stages. That fixes the ordering defect described in round 27.

The remaining problem is where it holds an already admitted request.

D18 requires an ordinary code request for an invited person to acquire the person lock **before** its locked key re-read. The reset locks every invited or active person before changing the key-check row.

A test that pauses an admitted request immediately before its locked re-read can therefore produce this ordering:

1. The request acquires an invited person's lock.
2. The barrier holds it before the locked key re-read.
3. The reset waits for that person's lock.
4. The barrier waits for the stream batch to apply its verdict after the reset.

The test can escape through a deadline rather than through the intended interleaving. That changes which work occupies the write places and which failure the test demonstrates.

SI1d already identifies the safe location: after the first key read and **before the person lookup**.

MA20g should explicitly hold admitted calls at that location and drain or account for calls already beyond it before allowing the reset to proceed. It should also establish that a held public request owns no lock needed by the reset.

This is a fixture correction, not a change to the transaction order or the caller-deadline decision.

#### M5. The pending-sign-out configuration refresh does not cover an obsolete API that still answers

**Evidence:** `design.md:215`, D14; `design.md:297`, D21; `specs/method-access/spec.md` MA10i; `specs/sign-in-sessions/spec.md` SI19k; `specs/operator-console/spec.md` CS2c.

The new recovery rule refreshes the API address after a transport failure. That handles a closed port, a reset connection and an aborted request.

A moved API address does not necessarily produce a transport failure.

For example, the old API port can remain occupied by another Correlia process. That process can return a well-formed `otherInstallation` response, or HTTP 503 because it no longer has a matching service key or origin. Meanwhile, the original installation has returned on its recorded console origin with a different API port.

Neither response settles the pending key, which is correct. Neither necessarily triggers a configuration refresh, so the page can continue directing every retry to the obsolete endpoint.

The installation check prevents incorrect settlement, but it does not ensure recovery through the current endpoint.

The design should refresh the server-provided API address following an unsettled response from an obsolete destination, without changing which responses settle a key. The test should distinguish an unreachable old API from one that continues answering.

### Suggestions

#### S1. Finish the sign-out validation cutover in the dispatch description and diagram

**Evidence:** `design.md:165–173`, D10; `design.md:294`, D21; `design.md:619`, Components diagram; `specs/method-access/spec.md:54–55,81–83`.

D21 now clearly defines the two-argument sign-out and delays its database work until the wrapper has checked the arguments. The method-access requirement also contains that exception.

D10's numbered credential step still describes sign-out as reading the session resolved by the handler, and the Components diagram still routes the handler's “person or sign-out rule” directly to the access pool.

The later qualification resolves the intended behavior, but an implementer following the diagram alone could reproduce the original defect.

Show the sign-out branch separately: wrapper shape validation, write-place admission, cookie resolution and locked transaction.

Also make the missing-argument wire case explicit. SI19k expects `invalid_input` rather than merely an arbitrary HTTP 400, so the generated argument decoder must allow the wrapper to deliver that answer or an earlier adapter must supply it.

#### S2. Make WT2b's bundle-cookie assertion specific to IPv4

**Evidence:** `specs/workspace-tooling/spec.md`, WT2b; `design.md` D26 and D30; `specs/evaluation-packaging/spec.md` PK32.

WT2b now checks two printed sink addresses but still says that in the second run requests to “the printed address” carry the bundle cookie.

A bundle cookie for `127.0.0.1` reaches the sink on `127.0.0.1`, not `[::1]`. Both are deliberately different from the demo's `localhost` cookie host.

Name all three expected results for each cookie. D30's description should also name both printed demo addresses rather than describing only IPv4.

#### S3. Give the console-serving topology its own carried-constraint destination

**Evidence:** `design.md:582`, C22g; `specs/sign-in-sessions/spec.md`, “A sign-out names its installation”; `specs/process-roles/spec.md`, “Subsystems per role.”

C22g combines two independent invariants:

- The installation ID prevents another installation from settling a pending sign-out.
- Only one process serves the installation's console web port.

Its named destination is the sign-in-sessions requirement, which specifies the former but not the latter.

Split the topology sentence into a separate constraint whose destination is the process-roles requirement. This makes the constraint useful when a later change revisits process deployment without touching sign-out.

#### S4. Distinguish theoretical multi-process capacity from the browser client's routing behavior

**Evidence:** `design.md:215`, D14; Resource Bounds, lines 897–909 and 921; `correlia_flutter/lib/client.dart:13–29`.

D14 generates one API address from the web-serving process's own bound API port. Resource Bounds correctly calculates that 10,000 tabs need at least ten API processes at the present stream limit.

Adding processes does not itself distribute the shipped browser clients among those processes. They receive the same API address.

The design already excludes 10× and 100× from supported load. Add request distribution to the prerequisites for reaching those sizes, alongside database capacity and mail throughput. No new routing mechanism is needed in this change.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

The revised design is suitable for implementation once the specific recovery and fixture corrections below are made. The remaining issues do not require new authentication authorities, a different session model, or a wider milestone scope.

## Required Changes

1. **D21, Mechanism Ledger and SI19k:** Give the configuration refresh a finite abort, including response-body consumption. On failure or cancellation, retain the previous address and every pending key, allow recovery scheduling to continue and retry the refresh later. Ignore obsolete refresh completions. Add a deterministic stalled-configuration case proving eventual recovery after service returns.

2. **CS9r:** Replace the second run's requirement that all twelve older keys have failed twice with an observable barrier after third-round selection and before that round finishes. Insert S there and assert that it joins the current round's tail, with no older key entering another round first. Preserve the two slots, 15-second aborts, per-key backoff and separate reload case.

3. **SI29 and SI29e:** Identify exactly one web-serving process in each simultaneous-process fixture. Disable the other process's web server. Wherever a browser page on the other port is needed, serve it from the test as in SI29b and CS9n. Preserve the existing independent lookup, stream-open, sign-out and stream-batch assertions.

4. **MA20g:** Place the already-admitted-call barrier after the first key read and before acquiring a person or session lock, as in SI1d. Account for requests already past that point before committing the reset. Assert that held public requests cannot block the reset, and retain the evidence that no public mismatch observation precedes the designated batch verdict.

5. **D21 and SI19k:** Extend moved-address recovery to the obsolete API that still returns `otherInstallation` or an unavailable response. Refresh the server-provided API address without settling the pending key, and demonstrate that a subsequent send through the restored installation's current API ends S. Keep ordinary pending-key backoff and the existing settlement rules.

6. **D10, Components diagram and method-access:** Show the sign-out-specific order consistently, including how missing arguments receive the typed `invalid_input` answer before database admission. Keep SI19k's live-cookie, expired-cookie and saturated-pool cases.

7. **WT2b, D30 and C22g:** State the separate cookie expectations for `127.0.0.1`, `[::1]` and `localhost`; update D30 to name both printed sink addresses; move the one-console-server invariant into a separate carried constraint pointing to “Subsystems per role.”

CHANGES_APPLIED: yes

## Rebuttals

### Round-27 findings

| Prior finding | Status | Evidence |
|---|---|---|
| C1 — interactive demo cannot obtain a code through IPv6 loopback | **Resolved** | D26 and the revised Interactive console check require the run-owned sink on both loopback families and actual sign-in through `[::1]`, followed by live recovery without a reload. WT2 and WT2b cover the printed addresses and host separation. |
| M1 — malformed installation ID rejected after database work | **Resolved** | D21 specifies `signIn.signOut(expectedSession, expectedInstallation)`, wrapper validation before database admission, and write-place resolution afterward. SI19k checks live and expired cookies and saturated places. The remaining editorial inconsistency is S1. |
| M2 — MA20g fails to exclude a public second key read | **Resolved** | MA20g now establishes the barrier before reset and excludes observations at both stages. M4 identifies a separate lock-order problem in positioning that barrier. |
| M3 — IPv6 origin accepted with IPv4-only listeners | **Resolved** | D14 and MA10k require compatible actual bind families, refuse incompatible configurations with `console_origin_bind` before recording a row, and require a successful real-browser IPv6 sign-in. |
| M4 — unsupported numerical recovery waiting bound | **Resolved** | D21 promises progress and order rather than a numerical waiting time. M2 concerns the deterministic scenario, not the chosen scheduling policy. |
| M5 — moved API address prevents recovery | **Partly resolved** | D21 and SI19k now cover transport failure followed by configuration refresh. The stalled refresh and still-answering obsolete API remain; see M1 and M5. |
| M6 — interactive asset requirement describes removed behavior | **Resolved** | The workspace-tooling delta now modifies the original requirement, names `/assets/assets/config.json`, removes the demo's private write and preserves validation of the successful child's address. |
| S1 — incompatible pending-key representations | **Resolved** | D21 consistently places the handle in the key name and the installation ID and `writtenAt` in its value. Repair after a matching `whoAmI` is the only rewrite. |
| S2 — unclear ownership of the second console page | **Partly resolved** | SI29b now uses a test-served second page and SI29c uses a single restarted process. SI29 and SI29e still specify two web-serving processes; see M3. |

### Authentication, invitations and recovery

The invitation-only model is coherent. Ordinary code entry cannot create an account. First-admin creation is the deliberate exception and requires both the live bootstrap token and proof of access to the claimed mailbox.

The plan distinguishes the consequences of stolen credentials correctly:

| Authority obtained | What it permits |
|---|---|
| Valid unused sign-in code | One sign-in for its account before replacement, expiry, exhaustion or administrative invalidation. |
| First-admin token | A claim for a chosen mailbox while no admin exists. Completing the claim still requires its mailed code. |
| Session secret or copied cookie | The live session's current permissions until it expires or ends. |
| Public session handle or installation ID | No authentication authority. |
| Service secret | Code verification with a database copy and access to Insights where enabled; it cannot manufacture a random session secret. |
| Evaluation inbox password | Reading the catcher's mail, including live codes. |
| Service-user or database authority | Privileged installation and account operations; the command boundary does not claim to protect against this authority. |

Role promotion preserves sessions and outstanding codes. That is an intentional consequence, not an implementation oversight. The operating instructions correctly recommend ending sessions before a promotion when compromise is suspected.

Removal and reinvitation create different identities. The `person:<id>` namespace cannot collide with the current machine-name grammar in `operator_runtime.dart:27`. The existing receipt key in `0025_incident_operator.sql:33–39` supports keeping the two identities' request histories separate.

The first-admin guard, bootstrap advisory lock and reset ordering address distinct races. SI28j and SI28l cover the absent-row transition without introducing migration-created guard rows or refusing an early reset.

The three server commands share the database-classification, service-secret and commit-outcome rules. Their authority and recovery instructions are consistent with the decision not to expose equivalent privileged loopback methods.

### Method-access coverage

I checked the existing connector inventory against `correlia_server/lib/src/generated/endpoints.dart` and the proposed additional methods. The planned inventory is **35 RPC methods and one stream**.

For a ready serving process, after transport checks and with otherwise valid arguments, the intended matrix is:

| Methods | No person session | Viewer | Operator | Admin |
|---|---|---|---|---|
| `signIn.requestCode`, `enterCode`; `firstAdmin.requestCode`, `enterCode` | Public flow | Public flow | Public flow | Public flow |
| `signIn.signOut` | `notSignedIn` for a valid matching-installation request | Bound session | Bound session | Bound session |
| `me.whoAmI`; `sessions.listMine`, `end`, `endAllOthers` | 401 | Allow | Allow | Allow |
| `alertConsole.snapshot`, `feed`; `incidentConsole.snapshot`, `feed`, `members`, `refresh`; `icinga2Stream.status` | 401 | Allow | Allow | Allow |
| `alertConsole.wakeUps` | `authenticationFailed` | Allow | Allow | Allow |
| `incidentOperator.acknowledge`, `unacknowledge`, `close`, `link`, `merge`, `split`, `addNote`, `listNotes` | 401 without machine authority | 403 | Allow | Allow |
| `people.list`, `invite`, `changeRole`, `remove`, `endSessions` | 401 | 403 | 403 | Allow |
| `deadLetter.list`, `replay`, `replayBatch`, `status` | Dedicated credential required | Same | Same | Same |
| `mappingPreview.preview`, `ruleSimulator.simulate` | Local development/test policy | Same | Same | Same |

An explicit incident machine header selects the machine path and cannot fall back to a cookie. A dead-letter credential remains separate. Neither establishes a person.

The existing `OperatorRuntime` header middleware refuses a missing incident bearer today. D19 correctly identifies that this behavior must change for the person path, while retaining the early malformed-header refusal. The existing incident operator end-to-end test at lines 124–151 confirms that its missing-credential assertion must change as well.

The worker, starting-process, unknown-method and corrupt-role cases have distinct answers. MA1–MA3c require real entry-point coverage and independently maintained expected answers. That distinction matters because the generated `serverpod_test_tools.dart:153–159` constructs `Endpoints()` directly.

The local tools retain their deliberate exception until change 5. Their ability to inspect stored event information and use published query targets remains part of the single-user-host boundary.

### Secrets, browser behavior and accessibility

D27 identifies the four deliberate secret-bearing outputs. SI25 includes both negative searches and a positive logged-session control. The existing simulator logging test at `rule_simulator_rpc_test.dart:302–324,522,558` supports the need to migrate those controls rather than allowing an empty log to pass.

The browser coverage distinguishes HttpOnly confidentiality from the authority of script running on the console origin. Such a script can act through the browser and observe credentials as they are entered. A different local service on the cookie's host can receive and replay the cookie. The design documents both risks rather than claiming that loopback or HttpOnly prevents them.

The demo sink and evaluation inbox have intentionally different trust boundaries. The additional IPv6 sink address preserves the demo's cookie-host separation.

The cross-tab generation rules, account-switch checks, fixed session handle, pending-key checks and storage-failure behavior address different failure modes. No additional cross-tab sender or session-bound origin is needed.

CS10–CS12 and SI27c cover keyboard access, enlarged text, responsive layout, focus, accessible error descriptions, browser history and controller clearing. The owner-approved visual direction remains outside this review.

### Ordering, resource bounds and carried constraints

The caller-deadline model remains internally coherent. D28 distinguishes the caller's answer from transaction completion, backend lifetime, lock release and watermark advancement. The waiter contract appropriately requires acquisition of every necessary lock with enough time left to revalidate.

D15 and MA7g retain the agreed next-tick model: first periodic read by 19.25 seconds, verdict applied by 21.25 seconds and up to 1.25 seconds of withheld delivery. The subsequent check intervals and independent close timer are consistent with that model.

The load plan separates successful sign-ins from requests, admission from delivery, and live sessions from retained sessions. It identifies mail throughput, database connection capacity, reset duration and access-event retention as constraints beyond the supported load.

The connector guard, independent fixture, bootstrap lock, mismatch generation, installation identity, transactional sign-out check and round scheduler each address a concrete failure. I found no reason to remove those mechanisms.

The proposed ADRs account for departures from ADRs 0009, 0017, 0042 and 0044. The authenticated actor model addresses the legacy shared-bearer and caller-supplied-actor defects. Fixed mail content and validated recipients address the multiline-subject defect.

Partial scope remains with change 2 under C33–C37. Account-safe restoration remains the separate D32 change. Neither is a reason for this verdict.