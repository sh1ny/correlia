# Proposal

## Why

The local catcher cannot deliver sign-in codes to an operator's mailbox. M10 foundations, packaging PR 2 of 7, adds that step for the Compose and systemd installs. The owner checks both at milestone close because this change ships neither install.

## What Changes

- Send sign-in and first-admin codes directly to the configured remote server. Verify TLS and the host name before login. Require a successful login before sending mail.
- Read the password from a private file. Document the plain ASCII requirement for both credentials. Never fall back to plaintext or to the catcher when remote settings or delivery fail.
- Keep the unauthenticated `127.0.0.1` catcher for development and evaluation. Allow plain local mail and let the library use STARTTLS when offered. Keep the ordinary request reply and code limits.
- Give local and remote mail one 15-second wait. A timeout rolls back the new code request but does not stop delivery.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `code-sign-in`: specify authenticated delivery, the local exception, private settings and failure handling.

## Impact

`correlia_server/lib/server.dart` loads the settings for `people/sign_in_mail.dart`. Both request paths already share that sender. Keep `mailer` 7.3.1, the existing private file reader and the current database transactions. No API, schema, client or deployment changes.

`console-code-sign-in` owns the screens. The only shared file identified in round one is `docs/sign-in.md`. Change only the mail instructions and preserve the screen instructions whichever change lands first.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Deliver mail directly

- **Choice:** Support both encrypted submission modes and keep local mail working without a login.
- **Rejected:** A relay or a new SMTP client would duplicate the library and add another place to handle passwords.
- **Reversal cost:** medium
- **Important:** yes, operators choose the mail server and trust it with codes.
- **Chosen by:** user, in the approved packaging plan.

### S2: Change only outgoing mail

- **Choice:** Leave production mode, Compose, nginx, the sign-in limit and early reply in #148, and all visible sign-in work to their own changes.
- **Rejected:** Combining them would change access rules before the sign-in work lands. The evaluation network still cannot reach an outside mailbox.
- **Reversal cost:** medium
- **Important:** yes, this sets the boundary between the two work streams.
- **Chosen by:** user, in the seven-PR split.
