# Production walkthrough

Run on 2026-12-24 on Linux x86-64 in WSL.

- **Commit.** The server and console come from `dca4ace45268914588b9bf8862250d1ca1ecbdb8`. The candidate's switch to `config/production.yaml` is in the commit that adds this file.
- **Candidate.** `mise run package:candidate`, then `tool/packaging/image.sh`. Image `sha256:28d626082a2865a58622b3651864bb8387323659dc40c67eec4c03ff4568ece5`.
- **Stack.** `tool/packaging/test/compose.yaml` with its own PostgreSQL 16, NATS and Mailpit. The server log says `Run mode: production`. All containers share one network that has only a loopback address. No port was published and the host network was not used.
- **Browser.** Chromium 161.0.8219.4, headless, driven by Playwright 1.66.1 from a container in the same network.

| Step | Result |
|---|---|
| Open `http://127.0.0.1:18082/first-admin` and claim with the logged token and the mailed code | Pass. The browser got one HttpOnly, SameSite=Lax cookie without Secure, and the reply held no token. |
| Invite a viewer as the admin | Pass |
| Open the console as `http://localhost:18082` and ask for a code | Refused. No mail was sent. |
| Sign in as the viewer with a mailed code | Pass, with the same kind of cookie |
| Load the incident list as the viewer | Pass |
| Open the live stream | Pass. It opened in cookie mode. No call or stream carried a bearer. |
| Send a new alert | Pass. A wake-up arrived and the incident appeared without a reload. |
| Open the stream from a page on `http://127.0.0.1:19999` in the signed-in browser | Refused with HTTP 403 |
| Reload | Pass. The viewer stayed signed in. |
| Sign out | Pass. `me.get` and `incidentConsole.snapshot` then gave HTTP 401 in the same browser, and the console asked to sign in. |

The script that drove the browser is not in the repository. The arm64 image was not part of this walkthrough. CI runs its listener, sign-in and delivery tests.
