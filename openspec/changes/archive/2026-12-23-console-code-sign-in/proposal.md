# Proposal

## Why

M4 change 1a gave installers and invited people an API but no way to sign in through the console. Change 1b covers the sign-in and first-admin flows in M4's desktop and phone widget checks, in both themes. The owner judges the outage exercise at milestone close because it also needs teams and incident actions.

## What Changes

- Open `/sign-in` or `/first-admin` directly. Use an emailed code, plus the latest installer token for the first admin. Let people ask again without promising delivery.
- Show the current email and role on both lists. Restore the person on reload. Sign out this browser and clear personal state even when the server does not answer. In that case warn that the session may remain open. Never queue another sign-out.
- Match the confirmed drawings. The owner approved the corrections to inaccurate wording on 2026-12-22 and must see every state beside its reference before the PR.
- Keep `/`, `/alerts` and `/incidents` and live updates available locally without a session. No change to existing access checks or machine callers.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `operator-console`: add the two pages, identity display, reload and sign-out. Use the existing `people` and `code-sign-in` contracts unchanged.

## Impact

Flutter client setup, path router, list shell, local fonts, workspace lockfile, widget tests, browser checks and operator instructions. No server, schema, generated protocol, listener or mail changes. M4 1c migrates operator calls. Only 1d will require sign-in for lists and enforce live removal.

Estimate for the complete PR, including changed lines and fixtures:

| Part | Lines | Decimal kB |
|---|---:|---:|
| Hand-written code and settings | 1,650 | 68 |
| Tests | 1,850 | 82 |
| Generated lockfile | 360 | 14 |
| Planning, operator docs and evidence index | 500 | 42 |
| Local mono font and license | binary plus license | 110 |
| Total | | 316 |

16 tasks in four groups. One changed capability, none new. Allow about 85,000 input tokens for one pre-ship review, including the plan, diff context and instructions. Review the pictures separately, outside the Git diff. The five candidate PR 132 files total 2,032 lines before removing obsolete behavior. Budget 950 product lines for adapted forms and 700 for session, routing and shell. Allow 950 form test lines, 500 session and shell test lines and 400 for browser proof. A 5% overrun gives 3,675 hand-written lines including tests. Stop and report at 50% growth or before exceeding 20 tasks, about 4,000 hand-written lines with tests, eight groups, three new specs, 1 MB or about 250,000 review tokens. Split rather than assume a waiver.

## Decision Making

DECISION_MAKING: important
- **Source:** setting. The owner approved the four-PR scope and confirmed the screen references on 2026-12-22. On the same day the owner approved the design, every proposed sentence including the list denial, and the build. The owner has not yet accepted how the undrawn states look or any visible difference from the drawings. Task 4.5 covers that.

### S1: Optional sign-in before enforcement

- **Choice:** Add the two pages, email, role, reload and sign-out for the local pilot. Retain anonymous local reads.
- **Rejected:** Gating lists now would break the existing demo and clients. No operator actions, people or session screens, display name, profile or onboarding wizard.
- **Reversal cost:** medium
- **Important:** yes, affects existing callers and what people see.
- **Chosen by:** user

### S2: Keep the pilot boundary

- **Choice:** Use the shipped admission and session calls. Defend against uninvited network callers, excess privileges, removed people, SQL injection and caller-selected disk writes without granting any new access.
- **Rejected:** Passwords, open registration, custom pools or SQL builder, secret watcher, installation ID, sign-out retries and a process per message. Server, database, config or secret access, a second install at the same address, live secret replacement and extreme load are outside the pilot. Audit waits for M4b, restore for its own change, load tests and remote access for M10.
- **Reversal cost:** low for this client work
- **Important:** yes, binds the access boundary.
- **Chosen by:** user
