# Tasks

## Test map

Opus 5.6 [closed B1 and passed the design in round two](review.md). The owner approved the build on 2026-12-23: "Build the mail pull request now? → Yes, build it".

Each row counts one named test, including any table of inputs. Paths start at `correlia_server/test/`. Rerun unchanged green cases. Mark a red row green only after its test passes.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Private mail settings | E12 | unit/people/sign_in_mail_test.dart | demo sender reaches the plain local catcher without AUTH | green |
| Private mail settings | E12 | unit/people/smtp_submission_test.dart | local mail uses an offered STARTTLS without a login | green |
| Private mail settings | E12 | unit/people/sign_in_mail_test.dart | local STARTTLS refuses an untrusted certificate | green |
| Private mail settings | E13, E14 | unit/people/sign_in_mail_test.dart | one password line preserves spaces and rejects invalid contents | green |
| Private mail settings | E14 | unit/people/sign_in_mail_test.dart | partial or blank remote settings disable mail without a local connection | green |
| Private mail settings | E14 | unit/people/sign_in_mail_test.dart | no sender turns mail off and says so | green |
| Private mail settings | E14 | unit/people/sign_in_mail_test.dart | a world-readable password file disables mail | green |
| Authenticated submission | E15 | unit/people/sign_in_mail_test.dart | 465 selects implicit TLS and 587 and 2525 require STARTTLS | green |
| Authenticated submission | E15 | unit/people/smtp_submission_test.dart | implicit TLS delivers once after LOGIN | green |
| Authenticated submission | E15 | unit/people/smtp_submission_test.dart | STARTTLS delivers once after PLAIN | green |
| Authenticated submission | E16 | unit/people/smtp_submission_test.dart | absent STARTTLS with advertised AUTH sends nothing private | green |
| Authenticated submission | E16 | unit/people/smtp_submission_test.dart | STARTTLS refuses a trusted certificate for another name | green |
| Authenticated submission | E17 | unit/people/smtp_submission_test.dart | missing AUTH stops mail even when anonymous delivery is allowed | green |
| Authenticated submission and delivery privacy | E17, E20 | unit/people/smtp_submission_test.dart | refused login sends no mail and hides the echoed password and address | green |
| Delivery wait and privacy | E18 | e2e/first_admin_test.dart | claim survives restart and cannot repeat | green |
| Delivery wait and privacy | E18 | e2e/code_sign_in_test.dart | only invited mailbox receives a code | green |
| Delivery wait and privacy | E19 | unit/people/smtp_submission_test.dart | deadline returns while held and a late error stays private | green |
| Delivery wait and privacy | E19 | db/code_limits_test.dart | wrong attempts and expiry exhaust proof | green |
| Delivery wait and privacy | E19 | db/first_admin_test.dart | mismatched proof leaves setup open | green |
| Delivery wait and privacy | E20 | e2e/code_sign_in_test.dart | mail failure hides membership and body | green |

The first pre-ship review added the two STARTTLS rows of E12 and extended the refused-login, expiry and settings cases. The counts below are the estimate from before the build.

## Size and checks

9 tasks in 3 groups. One changed spec, no new specs. Nine scenarios, 18 mapped tests, 13 new or changed and 5 unchanged. Counts include the corrected missing-sender case and count each merged test once.

| Group | Code and instructions | Test lines | Mapped tests |
|---|---:|---:|---:|
| Settings and catcher | 135 | 105 | 5 |
| Submission and privacy | 145 | 300 | 7 |
| Deadline and integration | 120 | 115 | 6 |
| Total | 400 | 520 | 18 |

Estimate 920 hand-written lines including deletions, fixtures and instructions, zero generated lines, about 390 planning lines including `review.md`, 80 kB total and 37,000 review tokens including related source. Stop and report at 50% growth. The original packaging estimate was 10 tasks and 1,520 hand-written lines.

Use mise and run the named cases, `db` and `e2e` separately. Aim for about a minute per check. Use private fixtures, ephemeral loopback ports, one injected clock per timing test, completion events and one generous hang guard. No real accounts, shared trust changes, sleeps, elapsed-time assertions, retries or tests of prose. Keep child logs in files and await exit before cleanup.

## 1. Settings and catcher

- [x] 1.1 Write E12 to E14 cases. Keep a listening catcher during partial configurations, including each new key set alone or empty. Assert no connection. Use one password table for spaces, optional LF or CRLF, empty, multiline and non-ASCII input. Exercise one unsafe file with mode 0644. In the existing settings table expect `CORRELIA_SMTP_SENDER` for a missing sender, not `CORRELIA_SMTP_PORT`. Confirm the old diagnostic and local fallback fail the new checks.
- [x] 1.2 Implement D1 and D2 in `lib/src/people/sign_in_mail.dart`, await loading in `lib/server.dart` and update callers. Keep workers off the file path. Check that the local demo sender works, invalid input logs the setting name without its value or path, and partial settings never select the catcher. Run E12 to E14 and confirm C1 in the private settings requirement.
- [x] 1.3 Update only the mail section of `docs/sign-in.md` for the five settings, private file, restart and evaluation network isolation. Say that the username and password must use plain ASCII and implicit TLS on ports other than 465 is unsupported. Add this sentence: "`the mail server refused the message` can also mean that the server offers neither LOGIN nor PLAIN." Compare the instructions against D1, D2 and the shipped demo values by inspection.

## 2. Submission and privacy

- [x] 2.1 Verify A1 before integrating. Use one private receiver with real TLS, made-up logins and `ca_one.pem`, `server_one.pem` and `server_one.key` from `correlia_icinga2_notify/test/fixtures`. Trust the fixture CA only in the isolated client test. Confirm both submission modes with the pinned library and check the documented `Future.timeout` handling of late errors. Stop if A1 fails.
- [x] 2.2 Write the seven submission cases in the map. Test port selection separately so no test binds 465. Use the same sender on ephemeral ports. Compare `127.0.0.1` with `localhost` for the wrong name. Allow anonymous delivery when AUTH is absent. On login refusal echo the fake password and address, then check the log and error for leaked values. Confirm the new tests fail for missing secure submission or incorrect failure reporting.
- [x] 2.3 Implement D3 and the fixed texts in Failure & Visibility, including the unknown-error fallback. Delete `_Connection`, `_PlainSocket`, the I/O override, abort code, local STARTTLS refusal and no-late-delivery tests, and unused fixture behavior. Use one send. Check C2 and pass E12, E15 to E17 and the E20 echo case. Assert the envelope sender, single recipient, matching code, no earlier private data and no second connection. Document LOGIN and PLAIN. Replace the local TLS refusal in `docs/sign-in.md` with: "With only the port and sender set, Correlia connects to `127.0.0.1` without a login. It accepts plain local mail and uses STARTTLS if offered. The certificate must then be trusted and valid for `127.0.0.1`."

## 3. Deadline and integration

- [x] 3.1 Replace the silent-server test with the single E19 timeout case. Hold a STARTTLS submission reply. In a test zone advance the timers by seven seconds without a failure, then trigger the whole-send deadline before releasing the reply. Reject it with private values and await the send's end. Check for one timeout category, no uncaught error and no leaked output. Confirm a shorter library timeout fails this check.
- [x] 3.2 Implement D4 with one 15-second value for both `send` and the outer `Future.timeout` on every send. Remove the separate step limit. Write C3 on `SmtpSignInMail.sendCode`, confirm C4 in the delivery requirement and document late mail in `docs/sign-in.md`. Pass the held-send test and both mail test files.
- [x] 3.3 Run the two mapped database and three end-to-end cases. Check expiry at use, failed delivery followed by a fresh first-admin request, ordinary sign-in, identical failed and unknown replies, no new session and no secret in server output. Use isolated child settings without inherited remote credentials. Run strict OpenSpec validation for this change and recount the map and diff.

## Workflow follow-up

- Packaging PR 4, `production-compose`: omit all three remote keys for the local catcher. `${CORRELIA_SMTP_HOST:-}` would set an empty value, select incomplete remote settings and disable local mail. No Compose change here.
