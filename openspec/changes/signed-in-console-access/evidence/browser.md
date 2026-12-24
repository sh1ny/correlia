# Browser proof (CS12)

Run on 2026-12-24 with `tool/evaluation/test/console_sign_in.mjs` as committed with this file. "Check sign-in in real browsers" in `docs/sign-in.md` gives the commands. All three runs ended with exit code 0. The addresses are made up. The script prints no code, token or cookie, and this file holds none.

## Build and browsers

The bundle came from `mise run package:build` on the source committed with this file. The image was `correlia-eval:86884797946b-bAuGjphj`. Each browser got its own new install, mailbox and first admin. Playwright 1.66.1 drove them.

| Browser | Version | Result |
|---|---|---|
| Chromium | 161.0.8219.4 | passed |
| Firefox | 162.0.1 | passed |
| WebKit | 27.2 | passed |

## What each browser did

1. **No session.** Opened `/`, `/alerts` and `/incidents`. Each showed the sign-in form. No list call and no live connection left the browser.
2. **First admin.** Claimed it at `/first-admin` with the token from the server log and the mailed code. Incidents opened with the address and "admin". The admin invited a reader through the API.
3. **Sign-in.** Signed the reader in at `/sign-in` in a second browser profile as "viewer". After the admin changed the role, a reload showed "operator".
4. **Lost connection.** Showed a new alert, then the script restarted the server container. The page opened a new live connection by itself, and two more alerts arrived on it. Both lists showed the last one without a reload.
5. **Interrupted sign-out.** Pressed "Sign out" with the reply blocked. The form appeared with the warning that the sign-out was not confirmed. A reload brought the reader back, because the server had never ended the session.
6. **Confirmed sign-out.** Pressed "Sign out" again. The form said "You are signed out." The old cookie, put back by hand, got 401 and showed the form.
7. **Refused cookie.** Signed in with a cookie the browser never received. The page said "Not confirmed" and opened no list. A new sign-in then worked.
8. **Expired cookie.** Deleted the cookie while a list was open and pressed "Sign out". The server answered 401. The form said "You are signed out." without the warning.
9. **Removal.** Signed in again and opened Incidents. The admin removed the reader. The rows and the address went away and the form said "You are signed out." An alert sent afterwards reached the admin's page. The reader's page made no further list call or connection.
10. **Return.** The admin invited the reader again. A new sign-in opened the lists as "viewer", with the alert sent in between.

## What the script checked

| Check | Observation in all three browsers |
|---|---|
| Entry request | `Origin: http://127.0.0.1:18082`, `x-serverpod-auth-mode` in a cookie mode |
| Entry reply | `Access-Control-Allow-Origin` is exactly that origin, credentials allowed, `token` is empty |
| `Set-Cookie` as sent | one cookie, `HttpOnly`, `SameSite=Lax`, `Path=/`, `Max-Age=604800`, no `Domain` |
| Cookie in the browser | the same value, for `127.0.0.1` only |
| `me.get` | answers with the cookie and the cookie mode header, gives 401 without the header |
| `status.isSignedIn` | refused |
| List traffic without a person | none before the first sign-in, after a confirmed or interrupted sign-out, after an expired cookie, or after removal |
| Live connection | every open says cookie mode and carries no authentication value |
| No replay | each press sent one request. Later sign-ins and reloads caused no sign-out call |
| Session value | absent from every body and stream message read (344 to 380 texts for each browser), and from URLs, console output, page content, `document.cookie`, local and session storage |
| Other browser storage | the console keeps no IndexedDB database and no Cache Storage cache |
| Codes and setup token | absent from URLs, console output, page content and storage |

A reload discards replies that are still arriving, so the script cannot read those bodies. It reads every sign-in and claim reply directly.

The pages contacted only `http://127.0.0.1:18082`, `http://127.0.0.1:18080` and `ws://127.0.0.1:18080`.

## The owner's points after four pull requests

`coverage.md` names the tests for each point. The first three pull requests are #147 (people and codes), #151 (sign-in pages) and #155 (operator calls). This change closes what was still open.

| Point | State | Proof |
|---|---|---|
| Proof 1: hashing works in the image | met | Every sign-in above ran in the built image |
| Proof 2: one browser cookie for calls and live data | met | Steps 2 to 4 in three browsers |
| Proof 3: code entry without sign-up or recovery | met | `people_rpc_test.dart` and `call_access_e2e_test.dart` refuse every other sign-in call |
| Admin first, other access in stages | met | #147, #151, #155 and this change. No staged exception is left |
| 1.1 First admin | met | Step 2, `first_admin_test.dart` |
| 1.2 Invite, change and remove, keep the last admin | met | Steps 3, 9 and 10, `people_test.dart` |
| 1.3 Same answer for everyone, mail only for invited people, no codes in logs | met | `code_sign_in_test.dart`. Response time can still show who is invited (#148, planned for M10) |
| 1.4 Six digits, ten minutes, five tries, five requests an hour | met | `code_limits_test.dart` |
| 1.5 Cookie, sign-out, 12 idle hours, seven days | met | Steps 5 to 8, `session_limits_test.dart`, `live_access_test.dart`. An open list counts as activity, so an open tab can stay signed in for seven days |
| 1.6 A company sign-in can be added later | met | ADR 0046, `people_test.dart` |
| 2.1 Approved screens and real entry | met | `visual-review.md`. The owner accepted the pictures on 2026-12-24 |
| 2.2 Email and role, no name, sign out of this browser | met | Steps 3 and 5 to 8. Both defects noted in #151 are fixed: no list opens before the check, and an ended session gives no false warning |
| 3.1 Every call has a role, unlisted calls are refused | met | `call_access_e2e_test.dart` asks each registered call as nobody, viewer, operator and admin |
| 3.2 The next call uses the current role | met | Step 3, `call_access_e2e_test.dart` |
| 3.3 Removal ends access | met | Step 9, `live_access_test.dart` |
| 3.4 The demo and every reader sign in | met | `simulate_cli_test.dart`, `enrichment_demo_e2e_test.dart`, the signed evaluation tests |

People, sessions and roles still have no screens in the console. The plan leaves them out.
