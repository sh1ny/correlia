# Tasks

## Test map

All rows belong to `operator-console`. Bare Dart filenames are under `correlia_flutter/test/`. Flip a red row to green only after the named check passes for all its cases.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Optional sign-in pages | CS1 Direct entry without a session | `console_shell_test.dart` | direct form links leave both live lists public | green |
| Optional sign-in pages | CS2 Forms fit and errors are accessible | `sign_in_layout_test.dart` | both steps fit and expose focus labels and errors | green |
| Optional sign-in pages | CS3 Compare every state | Task 4.5 | Owner compares the pictures and judges differences | green |
| Request and enter a code | CS4 Invited reader | `sign_in_page_test.dart` | spaced code opens Incidents as the confirmed person | green |
| Request and enter a code | CS5 No mail | `sign_in_page_test.dart` | every acknowledgement permits the same address again | green |
| Request and enter a code | CS6 Invalid or refused entry | `sign_in_page_test.dart` | distinguish field errors from the one code refusal | green |
| Claim the first admin in the console | CS7 Create the admin | `first_admin_page_test.dart` | claim uses the retained token and corrected address | green |
| Claim the first admin in the console | CS8 Setup refused or unfinished | `first_admin_page_test.dart` | only the setup request distinguishes token and address errors | green |
| Confirm the browser session | CS9 Restore the current person | `console_shell_test.dart` | reload shows the current role on both live lists | green |
| Confirm the browser session | CS10 Missing or rejected proof | `console_session_test.dart` | old metadata and a rejected cookie cannot confirm entry | green |
| Confirm the browser session | CS11 Interrupted or overlapping submissions | `console_session_test.dart` | abandoned or unanswered submissions never replay or redirect | green |
| Confirm the browser session | CS12 Cookie and live connection | `tool/evaluation/test/console_sign_in.mjs` | real forms survive reload and reconnect without exposing credentials | green |
| Sign out this browser once | CS13 Confirmed sign-out | `console_shell_test.dart` | sign-out discards both list states even on Back | green |
| Sign out this browser once | CS14 Lost sign-out reply | `console_shell_test.dart` | clear locally and warn once without replay | green |

**Before apply:** the owner approved the design, wording and build on 2026-12-22. Keep the four groups within the proposal's limits. Stop on design drift. Opus 5.6 owns the build, including any delegated Sonnet 5.6 work. Apply the 2026-12-22 scope rules to code review: different model family, three rounds maximum, fixes and affected areas only after round one.

Use only isolated fixtures and shipped executable inputs, never prose, mockups, developer state or live addresses. Use controlled replies, events and exit handles, not sleeps, elapsed-time assertions or retries. Drive time-dependent behavior with one injected clock per test. A generous outer hang guard is the only real-time test deadline. Use mise for project tools. Each group runs its named Flutter tests with `mise exec -- flutter test` in `correlia_flutter` and checks the touched code with the analyzer.

## 1. Browser identity

- [x] 1.1 Verify A1 before depending on D1. Resolve `serverpod_auth_core_flutter` 4.1.0 in the workspace. Check the lockfile, including that `xml` stays at 7.1.0, manager restore, masked update, stream and device sign-out paths against the resolved sources. Verify the adapter can use cookie mode without calling disabled module methods. Stop on a mismatch.
- [x] 1.2 Make CS10 and CS11 fail with controlled completions. Cover missing storage, revoked proof, a previous different person, a wrong role on claim, duplicate input, navigation and lost replies. Start the CS12 browser check against the built app and establish the missing-form failure before adding the routes.
- [x] 1.3 Configure the single client, add the injected session adapter and controller, and confirm the server person before publishing identity. Run CS10 and CS11 to green, including recovery with a new session. Check C3 in `Confirm the browser session` in the operator-console delta.

## 2. Two direct forms

- [x] 2.1 Write failing CS1, CS2 and CS4 through CS8 tests for both steps, including back, reload, keyboard submit, spaced paste, focused errors, busy and interrupted calls. Verify failures for missing behavior. Only adapt the five files listed in the design, one at a time from the pinned PR 132 revision.
- [x] 2.2 Extend the current path parser and delegate outside the list tabs. Build the ordinary form and shared fields with the approved wording and colors. Use the existing palette and local text faces. Pass CS4 through CS6 for ordinary entry, including another request without editing the address. Check C2 in `Request and enter a code`. Document `/sign-in` and the no-mail path in `docs/sign-in.md`.
- [x] 2.3 Build `/first-admin` with the token and code steps, local licensed Mono asset, ordinary sign-in link and corrected-address path. On a lost claim response never presume the token still works. Pass CS1 and CS4 through CS8 including first-admin refusals and confirm both successful routes open Incidents. Check C5 in `Claim the first admin in the console`. Update installer instructions in `docs/sign-in.md` and the bundle README.
- [x] 2.4 Pass CS2 on both forms in light and dark, including phone, desktop, 700 px boundary, 320 px at 200% text, long email, keyboard and touch, semantics, autofill and no persistent form data. Confirm all group 2 rows green. Draw the missing form states from existing parts and keep the new references for 4.4.

## 3. Lists, reload and sign-out

- [x] 3.1 Make CS9, CS13 and CS14 fail with two live lists, filter and expansion state, old delayed results, history, role change, refused identity versus denied list, and sign-out returning false or throwing. Verify a later login cannot trigger an old sign-out.
- [x] 3.2 Wire production startup and injected shell tests. Show the confirmed email and role on either list without blocking anonymous startup. Preserve tab state and genuine denial handling. Pass CS1 and CS9 and the existing shell, source-display and incident-namespace tests. Check C1 in `Optional sign-in pages`. Correct the denial text and README without promising protected reads.
- [x] 3.3 Clear identity and dispose the old list state on sign-out. Call the module once, restore clean public lists and warn on unconfirmed outcomes. Pass CS13 and CS14 including reconnect, late replies and a surviving cookie on explicit reload. Check C4 in `Sign out this browser once`. Explain the warning in `docs/sign-in.md`.
- [x] 3.4 Draw missing list states from existing parts for 4.4. Exercise long addresses, all roles, loading, failure, cleared state and both themes at phone and desktop sizes. Rerun the affected widget files with no overflow or lost controls. Confirm all group 3 rows green.

## 4. Browser and visual proof

- [x] 4.1 Verify A2 before relying on the complete driver. Use the built evaluation app and Playwright in fresh Chromium, Firefox and WebKit contexts. Exercise a real field, submit, observe the request and a live open in each engine. Stop if that requires a bypass.
- [x] 4.2 Complete CS12 against serial isolated evaluation installs. Read only new mail for each UI request from the private test mailbox, never issue a second request to retrieve it. Claim with the logged token, invite by API, sign in through the UI, change the role and reload. Check `http://127.0.0.1:18082`, API and socket on `127.0.0.1:18080`, exact credentialed origin, `x-serverpod-auth-mode: cookie`, cookie attributes including raw `Max-Age=604800`, masked responses, page and storage, cookie-mode stream opens, a real update after disconnect and reconnect, and `me.get` with unused status validation denied. Reject and delete cookies, exercise confirmed and interrupted sign-out, then sign in again. Pass all engines, retain the anonymous and Chrome cookie checks and replace the old wall-time age assertion with the header check. Await shutdown before cleanup. Document how to run this proof.
- [x] 4.3 [evidence] Record the builds, engines, redacted observations and results for CS12, including proof of no replay and no usable session secret in bodies, page, storage or stream messages. List every host the pages contacted, expecting only the local console and API addresses. Never record actual credentials. Mark CS12 green only after all three pass → evidence/browser.md
- [x] 4.4 [evidence] Recheck the three hashes. Capture every screen and state listed in the design plus any new states, including all errors, on desktop and phone in both themes. Make one planned-left, built-right picture per combination with matching viewport and data. Label new drawings. Publish the pairs for the owner and reviewers before a walk or PR. Link each pair and list each difference. Fix it or present it individually for acceptance. A design change needs an approved replacement reference → evidence/visual-review.md
- [x] 4.5 [user] Compare all CS3 pairs, including the newly drawn states. Accept each remaining difference explicitly or send it back. Only the owner ticks this task. CS3 turns green after acceptance. Code reviewers must inspect the pictures and difference list before clearing the UI.
