# Browser proof (CS12)

Run on 2026-12-23 with `tool/evaluation/test/console_sign_in.mjs` as committed with this file. "Check sign-in in real browsers" in `docs/sign-in.md` gives the commands. The run ended with exit code 0. The addresses are made up. The script prints no code, token or cookie, and this file holds none.

## Build and browsers

The bundle came from `mise run package:build` on commit `414f194d`, the last commit that changes the app. The image was `correlia-eval:414f194debc7-X1zxi96D`. Each browser got its own new install and its own first admin. Playwright 1.66.1 drove them.

| Browser | Version | Result |
|---|---|---|
| Chromium | 161.0.8219.4 | passed |
| Firefox | 162.0.1 | passed |
| WebKit | 27.2 | passed |

## What each browser did

1. Opened Incidents without a session. The list loaded and showed nobody.
2. Claimed the first admin at `/first-admin` with the token from the server log and the mailed code. Incidents opened with the address and "admin". The admin invited a reader through the API.
3. Signed the reader in at `/sign-in` in a second browser profile. The role was "viewer". After the admin changed it, a reload showed "operator".
4. Showed a new alert on the Alerts list. The server container was then restarted, which cut the live connection. The page opened a new one by itself. Two more alerts followed, and the script required two messages on the same new alert stream. A new stream starts with at most one message about older activity, so the second one shows that a new change came through it. The list showed the new alert without a reload.
5. Pressed "Sign out" with the reply blocked. The page removed the person and warned that the sign-out was not confirmed. A reload brought the person back, because the server had never ended the session. Pressing "Sign out" again ended it. The old cookie, put back by hand, no longer worked.
6. Signed in with a cookie the browser never received. The script first checked that the server had accepted the code and issued a cookie. The page said "Not confirmed" and showed nobody. A new sign-in then worked. After the cookie was deleted, a reload showed nobody and the list still loaded.

## What the script checked

| Check | Observation in all three browsers |
|---|---|
| Entry request | `Origin: http://127.0.0.1:18082`, `x-serverpod-auth-mode` in a cookie mode |
| Entry reply | `Access-Control-Allow-Origin` is exactly that origin, credentials allowed, `token` is empty |
| `Set-Cookie` as sent | one cookie, `HttpOnly`, `SameSite=Lax`, `Path=/`, `Max-Age=604800`, no `Domain` |
| Cookie in the browser | the same value, for `127.0.0.1` only |
| `me.get` | answers with the cookie and the cookie mode header, gives 401 without the header |
| `status.isSignedIn` | refused |
| Live connection | every open says cookie mode and carries no authentication value, before and after the reconnect |
| No replay | each press sent one request. Two presses of "Sign out" made two calls. Neither the reloads nor the later sign-ins added one |
| Session value | absent from every body and stream message read (303 to 365 texts for each browser), and from URLs, console output, page content, `document.cookie`, local and session storage |
| Other browser storage | the console keeps no IndexedDB database and no Cache Storage cache |
| Codes and setup token | absent from URLs, console output, page content and storage |

A reload discards replies that are still arriving, so the script cannot read those bodies. It reads every sign-in and claim reply directly.

## Hosts the pages contacted

Only these, in every browser and both profiles:

- `http://127.0.0.1:18082`, the console
- `http://127.0.0.1:18080`, the API
- `ws://127.0.0.1:18080`, the live connection

## Assumptions

- **A1 holds.** The session manager in `serverpod_auth_core_flutter` 4.1.0 signed in, restored, streamed and signed out with a cookie the page never saw. Nothing from `serverpod_auth_idp_flutter` was needed.
- **A2 holds.** All three browsers typed into the real fields and pressed the real buttons through Flutter's semantics. No test-only path was added. The script waits until Flutter has taken over a field before it types, because earlier keys are lost.

## Related check

`credentials_test.dart`, "fresh private keys support real email sign-in", passed on the bundle from `7d3153ce`. The later fixes do not touch what it checks. It now reads `Max-Age=604800` from the reply header instead of comparing the expiry with the clock. This PC has no Google Chrome, so it ran with the Chromium above. CI runs it with Chrome.
