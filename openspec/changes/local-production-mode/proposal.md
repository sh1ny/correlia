# Sign in to production on one Linux machine
## Why
Packaging PR 3 of 7 can now open the local production console because [#158](https://github.com/sh1ny/correlia/pull/158) protects its data and live views. The owner checks installation at M10 foundations close, after both installs and the backup guide are ready.
## What Changes
- Start the compiled candidate in `production` with local PostgreSQL 16. Bind the API and web server to `127.0.0.1` by default, leave outgoing connections alone and omit Insights.
- Let the installer claim the first admin and invited people sign in at `http://127.0.0.1:18082`. Use the same cookies, sessions, current roles and closed list of calls as the signed-in console.
- Check the browser origin on both public code calls even without cookie mode. Keep native sign-in without an Origin. Keep development, evaluation, test and staging rules unchanged.
- Inspect the compiled process's listening sockets on both native Linux CPUs. Replace the three tests that expect production refusal. Reuse the existing role matrix.
## Capabilities
### New Capabilities
None.
### Modified Capabilities
- `process-roles`: production settings, listener selection and startup refusal.
- `call-access`: admit ready production API processes under the existing role table.
- `code-sign-in`: production setup, cookies and public code calls.
- `change-feed`: apply the same installation rules to incident reads.
- `icinga2-event-streams`: let local production operators read status.
## Impact
Change the server startup and access checks, production YAML, candidate staging and private image tests. Update the operator instructions and record the narrow exception to ADR 0048. No protocol, schema, dependency, UI or evaluation bundle change.

Protect against remote connections, requests from other browser origins and unauthorized callers. Keep private values out of the build, arguments and logs except for the installer token in the private server log. Trust the machine, database, config and secrets. The local request exhaustion and alert delay risks in ADR 0046 remain accepted only here.
## Decision Making
DECISION_MAKING: important
- **Source:** setting
### S1: Open only the local production candidate
- **Choice:** Enable local production after the access changes. Leave production Compose, data moves, nginx, HTTPS, the sign-in limit and early reply in #148, releases and systemd to their own PRs.
- **Rejected:** Exposing sign-in to other machines now would let remote callers stall alert intake.
- **Reversal cost:** high
- **Important:** yes, this sets the installation boundary.
- **Chosen by:** user, approved seven-PR plan and PR 3 brief.

The coordinator runs the independent design review. The owner must approve the build separately.
