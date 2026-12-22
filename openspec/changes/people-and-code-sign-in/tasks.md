# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| people → First admin | P1 Claim once | correlia_server/test/e2e/first_admin_test.dart | claim survives restart and cannot repeat | green |
| people → First admin | P2 Incomplete or wrong proof | correlia_server/test/db/first_admin_test.dart | mismatched proof leaves setup open | green |
| people → First admin | P3 Concurrent claims | correlia_server/test/db/first_admin_test.dart | concurrent claims grant one session | green |
| people → Current membership | P4 Manage a person | correlia_server/test/db/people_test.dart | role follows the same person | green |
| people → Current membership | P5 No delegated privilege | correlia_server/test/e2e/people_rpc_test.dart | only current admins manage people | green |
| people → Current membership | P6 Remove and invite again | correlia_server/test/db/people_test.dart | reinvite restores no previous proof | green |
| people → Current membership | P7 One person across sign-in methods | correlia_server/test/db/people_test.dart | linked identities share one role | green |
| people → Last admin | P8 Keep the last admin | correlia_server/test/db/people_test.dart | last admin cannot leave or step down | green |
| people → Last admin | P9 Two admins leave at once | correlia_server/test/db/people_test.dart | concurrent departures keep one admin | green |
| code-sign-in → Private email admission | E1 Same reply, different mail | correlia_server/test/e2e/code_sign_in_test.dart | only invited mailbox receives a code | green |
| code-sign-in → Private email admission | E2 Delivery fails | correlia_server/test/e2e/code_sign_in_test.dart | mail failure hides membership and body | green |
| code-sign-in → Private email admission | E3 No other admission route | correlia_server/test/e2e/people_rpc_test.dart | no provider or account discovery route | green |
| code-sign-in → Code limits | E4 Use a code once | correlia_server/test/db/code_limits_test.dart | fifth try after two minutes works once | green |
| code-sign-in → Code limits | E5 Exhaust or expire | correlia_server/test/db/code_limits_test.dart | wrong attempts and expiry exhaust proof | green |
| code-sign-in → Code limits | E6 Request limit | correlia_server/test/db/code_limits_test.dart | address shares budget until success or expiry | green |
| code-sign-in → Browser sessions | E7 Reload and sign out | tool/evaluation/test/browser.mjs | cookie survives reload but not sign-out | green |
| code-sign-in → Browser sessions | E8 Idle and absolute expiry | correlia_server/test/db/session_limits_test.dart | idle and absolute boundaries apply independently | green |
| code-sign-in → Browser sessions | E9 Missing proof | correlia_server/test/e2e/people_rpc_test.dart | unauthorized callers cannot read or change people | green |
| code-sign-in → Staged access | E10 Existing clients | correlia_server/test/e2e/people_rpc_test.dart | enabling auth preserves existing reads and operators | green |
| code-sign-in → Staged access | E11 Existing restrictions | correlia_server/test/e2e/people_rpc_test.dart | worker startup and machine restrictions hold | green |
| evaluation-packaging → Prepare sign-in without opening the installation | B1 Fresh setup | tool/evaluation/test/credentials_test.dart | fresh private keys support real email sign-in | green |
| evaluation-packaging → Prepare sign-in without opening the installation | B2 Existing installation | tool/evaluation/test/upgrade_test.dart | populated upgrade adds auth once | green |
| evaluation-packaging → Prepare sign-in without opening the installation | B3 Incomplete inputs | tool/evaluation/test/credentials_test.dart | partial keys never trigger replacement | green |

**Build gate.** The owner approved the design on 2026-12-22, including the module's request behavior and the last-admin rule. No alternative limiter or expanded scope is authorized. Mark each row green only after its named test passes. Stop on a disproved assumption or growth beyond the agreed limits.

Use fixtures in the test tree or shipped executables, templates, schemas and settings, never human prose. Tag `withServerpod` groups `db`, use real commits for races and clean up their isolated rows. Give all code and SQL in each expiry test one clock. Coordinate with barriers, mail receipts, readiness and exit events. No sleeps, elapsed-time assertions or retries. Use one generous outer hang guard. Use private resources per test, not process-wide settings. Run project tools through mise.

## 1. Record the approved boundary

- [x] 1.1 Write ADR 0046 or the next free number carrying C1, C7 and C8. Record the limited supersession of 0009 and update the architecture index and affected sections. Verify the links, unchanged prior ADRs and the distinction between new calls and step 3.

## 2. Schema and private inputs

- [x] 2.1 Pin the server and client auth packages at 4.1.0. Generate the models, client, test bindings and managed migration for auth, people and setup. Inspect dependency changes and migration SQL for unintended drops, especially SQL-owned data. Verify generation and fresh embedded PostgreSQL startup before relying on the schema.
- [x] 2.2 Verify A3's installer assumptions with failing B1 input and B3 cases. Cover missing, partial and malformed values, interrupted setup, private staging and an existing local file. Add fresh development, test and private demo peppers without overwriting local files. Document manual addition for existing local sections. Run setup and demo startup tests.
- [x] 2.3 Extend evaluation setup, validation and staging under the current lock. Generate both keys privately and add them together only on explicit setup of a complete legacy set. Run B3 and the input checks of B1, including image and log leakage checks. Keep B1 red until real delivery. Document setup and the private copy needed before upgrade.

## 3. Prove the module and send mail

- [x] 3.1 Verify A1 and A2 before depending on them. Use 4.1.0 on embedded PostgreSQL to test callback invocation for known and unknown addresses, null-password account creation between verify and finish, rollback of claim and session issuance, independent attempt recording, revocation notifications and cancellation. Check expired records without invoking cleanup and inspect startup for scheduled cleanup. Stop on contrary results.
- [x] 3.2 Write E4 to E6 and E8 against the actual module. Prove the real generator emits six digits. Use controlled distinct codes for replacement cases. Check defaults fail the target limits where they differ. Drive two callers, mixed case, the fifth and sixth requests, reset, rolling expiry, last-use write granularity, eleven and thirteen idle hours and hourly activity past day seven. Check that opening a call or stream validates expiry and an already open stream does not reauthenticate itself.
- [x] 3.3 Initialize auth services before serving, set the six controls in A1 and the local cookie policy. Verify E4 to E6 and E8 pass, including wrong attempts surviving a rolled-back request. Preserve process startup and health checks. Document the settings and the native hashing health gap.
- [x] 3.4 Test the sender first with a private SMTP fixture and explicit rejection and timeout signals. Implement one awaited delivery with bounded connection and send operations, no body logging and no send to an address lacking admission. Verify A3's private receiver path in the evaluation namespace, document the runnable local recipe and carry C5 to the evaluation requirement. Check exact recipient, code and sanitized diagnostics. E1 and E2 still need HTTP proof.

## 4. People and first admin

- [x] 4.1 Write failing P4 and P6 to P9 database tests. Include duplicate active invites, a demoted admin, two sessions, a pending code, reinvitation and a sign-in racing removal. Use two test identities for one auth user, not a second production provider. For P9, race real transactions for mutual removal, mutual demotion and two admins who each demote or remove themselves, one mixed removal and demotion, plus a control where two of three admins remove or demote themselves and both succeed. Assert the losing call's expected refusal, not just any error. Hold an admin's row behind a barrier, send more people changes from a viewer than pool slots, and require authorization refusals and a successful alert intake before releasing it. Verify missing authority and stale proof fail for the intended reasons.
- [x] 4.2 Implement current-person resolution and transactional invite, change and removal with bound values, the D5 admin check before the lock, the role recheck and last-admin check under the ordered admin locks, cancellation and module revocation. Verify P4 and P6 to P9, including session-role disagreement. Carry C9 to Current membership and C10 to Last admin, and document the admin API.
- [x] 4.3 Write failing P1 to P3 with independent competing transactions. Cover startup before and after claim, a replaced token, address switch, invalid and expired proof, ordinary entry with a setup code, mid-claim rollback and no usable session on failure. Confirm failure at the claim boundary.
- [x] 4.4 Implement the digest, pending binding, lock behavior and one-transaction admin claim after migration. Expose both first-admin calls behind the local ready check. Verify P1 to P3 and the log exception for the installer token only. Carry C6 to First admin and document first use.

## 5. RPCs, access and cookies

- [x] 5.1 Verify A3's registration assumption before relying on it. Write failing P5, E1 to E3, E7 and E9 to E11. Exercise the live registry after start and rebuild, both HTTP URL forms, all twelve inherited provider names, other providers, the four module methods, streams, uninvited entry and removed accounts. Confirm a direct module call cannot bypass the gate. Use the actual browser origin and module cookie mode, not a new console page.
- [x] 5.2 Implement the two ordinary code methods on a plain endpoint, the people and current-person endpoints, module method restrictions and current-device sign-out. Verify P5, E1 to E3, E9 to E11, including current-role decisions, denied origins, no session from machine credentials, log redaction and unchanged existing access. Carry C2, C3 and C4 to their named spec requirements. Document the API, replacement and reset behavior.
- [x] 5.3 Prove C-1 with more simultaneous requests and entries for one address than pool slots. Hold the person row behind a barrier. Require ordinary busy replies and successful alert intake before releasing it. Exercise both first-admin calls too. Verify `LockBehavior.noWait` lets every call complete. Stop if the module exhausts the pool. Recheck the existing incident operator, live feed and incident console e2e tests.

## 6. Bundle and migration proof

- [x] 6.1 Finish B1 and E7 with a real SMTP receiver, running image and browser. Verify hashing by completing sign-in, exact origin, credentialed requests, HttpOnly, SameSite, path and seven-day Max-Age, masked response, no script or storage secret, reload, sign-out, replay refusal and unchanged port isolation. Check both secrets survive repeated setup and restart.
- [x] 6.2 Write B2 against populated pre-auth data with original private inputs and run the managed migration twice through normal startup. Check original credentials, incident, member, retained output and real sign-in, with a single migration application. Extend the upgrade instructions with the verified sequence.
- [x] 6.3 Cover C-2 under existing PK27. Save the original configuration and `.private/`, run new setup, force pre-migration refusal with pending old plugin work and verify the schema is unchanged. Put the saved files back with the previous release's own helper, not the current helper copied by `build-previous.sh`. Finish and deliver the old work, repeat new setup and start successfully. Verify the upgrade test, document the refusal path, and never run an old binary on migrated data.
