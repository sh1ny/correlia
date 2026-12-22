# Tasks

## Test map

These are proposed tasks for review, not permission to build. The coordinator runs the independent Opus 5.6 design review and supplies `review.md`. No verdict yet. Two rounds maximum. Round two checks fixes and their effects only. Resolve any blockers with the coordinator, then wait for the owner's separate build approval.

Each row counts one named test. Paths start at `correlia_server/test/`. A row with several inputs exercises them in one test. Green rows cover unchanged behavior. Rerun them with the indicated group. Turn red rows green only after the named check passes.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Private mail settings | E12 | unit/people/sign_in_mail_test.dart | demo sender reaches only the local catcher without AUTH | red |
| Private mail settings | E12 | unit/people/sign_in_mail_test.dart | a server that offers TLS is refused without starting it | green |
| Private mail settings | E13 | unit/people/sign_in_mail_test.dart | password spaces survive LF, CRLF and no line ending | red |
| Private mail settings | E13 | unit/people/sign_in_mail_test.dart | only a fresh load sees a replaced password | red |
| Private mail settings | E14 | unit/people/sign_in_mail_test.dart | each partial or blank remote setting disables mail | red |
| Private mail settings | E14 | unit/people/sign_in_mail_test.dart | invalid host, port, sender and username name only the setting | red |
| Private mail settings | E14 | unit/people/sign_in_mail_test.dart | missing, nonregular, linked, shared and wrong-owner files fail closed | red |
| Private mail settings | E14 | unit/people/sign_in_mail_test.dart | reject empty, multiline, NUL, invalid UTF-8 and oversized passwords | red |
| Authenticated submission | E15 | unit/people/sign_in_mail_test.dart | 465 selects implicit TLS and 587 and 2525 require STARTTLS | red |
| Authenticated submission | E15 | unit/people/smtp_submission_test.dart | implicit TLS delivers once after LOGIN | red |
| Authenticated submission | E15 | unit/people/smtp_submission_test.dart | STARTTLS delivers once after PLAIN | red |
| Authenticated submission | E16 | unit/people/smtp_submission_test.dart | absent STARTTLS with advertised AUTH sends nothing private | red |
| Authenticated submission | E16 | unit/people/smtp_submission_test.dart | rejected STARTTLS never falls back | red |
| Authenticated submission | E16 | unit/people/smtp_submission_test.dart | broken handshakes send no credentials in either mode | red |
| Authenticated submission | E16 | unit/people/smtp_submission_test.dart | untrusted chains stop both modes before login | red |
| Authenticated submission | E16 | unit/people/smtp_submission_test.dart | trusted certificates for another name stop both modes | red |
| Authenticated submission | E17 | unit/people/smtp_submission_test.dart | missing or unsupported AUTH stops both modes before MAIL | red |
| Authenticated submission | E17 | unit/people/smtp_submission_test.dart | refused passwords stop both modes before MAIL | red |
| Delivery wait and privacy | E18 | e2e/first_admin_test.dart | claim survives restart and cannot repeat | green |
| Delivery wait and privacy | E18 | e2e/code_sign_in_test.dart | only invited mailbox receives a code | green |
| Delivery wait and privacy | E19 | unit/people/smtp_submission_test.dart | deadline returns while held and a late error stays private | red |
| Delivery wait and privacy | E19 | db/code_limits_test.dart | a failed send leaves no new request to redeem | red |
| Delivery wait and privacy | E19 | db/code_limits_test.dart | wrong attempts and expiry exhaust proof | green |
| Delivery wait and privacy | E19 | db/first_admin_test.dart | mismatched proof leaves setup open | green |
| Delivery wait and privacy | E20 | unit/people/smtp_submission_test.dart | echoed private values never reach delivery diagnostics | red |
| Delivery wait and privacy | E20 | e2e/code_sign_in_test.dart | mail failure hides membership and body | green |

## Size and checks

10 tasks in 3 groups. One changed spec, no new specs. Nine scenarios, 26 mapped tests, 20 new or changed and 6 unchanged. Estimate additions plus deletions including fixtures and operator instructions:

| Group | Code and instructions | Tests | Mapped tests |
|---|---:|---:|---:|
| Settings and catcher | 220 | 220 | 8 |
| Submission | 120 | 460 | 10 |
| Timeouts and privacy | 80 | 240 | 8 |
| Total | 420 | 920 | 26 |

Estimate 1,340 hand-written lines, zero generated lines, about 340 planning lines before the review, 100 kB total and 45,000 review tokens including related source. Stop and report at 50% growth. The original packaging estimate was 10 tasks and 1,520 hand-written lines.

Run only the named files or cases through mise, `db` and `e2e` separately. Aim for about a minute per check. Use private fixtures, ephemeral loopback ports, one injected clock per timing test, completion events and one generous hang guard. No real accounts, global trust changes outside an isolated test, sleeps, elapsed-time assertions, retries, or reads of prose. Keep child logs in files and await exit before cleanup.

## 1. Settings and catcher

- [ ] 1.1 Add E12 to E14 cases. Keep a listening catcher during partial configurations and assert no connection. Exercise the file boundary at 4096 and 4097 bytes, owner-only modes, symlinks, directories and the existing owner check using a synthetic UID. Check that bad input exposes no values. Confirm the new cases fail against loopback-only handling, and rerun the local STARTTLS refusal with an event barrier instead of its short timer.
- [ ] 1.2 Implement D1 and D2 in `lib/src/people/sign_in_mail.dart`, await loading in `lib/server.dart` and update existing callers. Keep workers off the file path. Preserve the two-key local path. Verify E12 to E14 including replacement and a diagnostic without the file path. Confirm C1 in the private settings requirement.
- [ ] 1.3 Update only the mail section of `docs/sign-in.md` for local and authenticated settings, file ownership, restart, unsupported implicit TLS on other ports and evaluation network isolation. Compare it with E12 to E15 and the shipped demo values by inspection. Run the mail settings and catcher tests.

## 2. Authenticated submission

- [ ] 2.1 Verify A1 before integrating. Use a private test receiver with real TLS, the two CA and server pairs from `correlia_icinga2_notify/test/fixtures`, and made-up logins. Trust only the first test CA in the isolated client test, not in product code. Compare `127.0.0.1` with `localhost` for the wrong name. Run both modes on ephemeral ports with the library, including the held-send check from 3.1. Stop if A1 fails.
- [ ] 2.2 Add the E15 to E17 tests against Correlia. Test port selection separately from the handshake so no test binds 465. Pass the selected mode to the same sender on a fixture port. Record TLS, AUTH, envelope, body and connection count. Allow anonymous mail at the fixture to expose any skipped login. Verify the cases fail for missing secure submission, not fixture errors.
- [ ] 2.3 Implement D3. Share message construction, use the original host for certificate checks, and keep the local socket hook off the remote path. Verify C2 in the authenticated submission requirement and pass E15 to E17. Assert the envelope sender, single recipient, matching code, no earlier private data and no second connection. Document LOGIN and PLAIN support beside the settings.

## 3. Timeouts and privacy

- [ ] 3.1 Exercise E19 and E20 before changing the timeout path. Fire the 15-second timer in a test zone after the receiver holds a reply. Assert the timeout category before release. Then reject with fake private values, await the send's end and check for unhandled errors and leaked output. Exercise both modes in that one test. Replace the old silent-server and no-late-delivery tests with this check. Confirm the missing remote handling is red.
- [ ] 3.2 Implement D4. Write C3 on `SmtpSignInMail.sendCode`, confirm C4 in the delivery requirement and document late mail in `docs/sign-in.md`. Pass the held-send and echo tests. Check captured logs and errors for the address, code, message, username, password, encoded credentials and server reply, including failures before AUTH and after timeout.
- [ ] 3.3 Add the E19 database case with a sender that records the code then throws the timeout failure. Verify no new request survives and the code cannot sign in. Use the existing movable clock for both expiry controls. Run the three mapped database cases and keep the `db` tag.
- [ ] 3.4 Run the two mail test files and the three mapped end-to-end cases. Check first-admin claim, ordinary sign-in, identical failed and unknown replies, no new session and no secret in server output. Use isolated child settings without inherited remote credentials. Run strict OpenSpec validation for this change and recount the test map and diff.
