# Proposal

## Why

The local catcher cannot deliver sign-in codes to an operator's mailbox. M10 foundations, packaging PR 2 of 7, adds that step for the Compose and systemd installs. The owner checks both at milestone close because this change ships neither install.

## What Changes

- Send sign-in and first-admin codes directly to the configured mail server. Require TLS from connection or through STARTTLS, check the certificate and host name, then require a successful login before sending mail.
- Read the password from a private file. Never fall back to plaintext or to the catcher when remote settings or delivery fail.
- Keep the existing unauthenticated `127.0.0.1` catcher for development and evaluation. Keep the ordinary request reply and the limits on codes.
- Stop waiting for remote mail after 15 seconds. The mail may still arrive. A timeout rolls back the new code request.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `code-sign-in`: specify authenticated delivery, the local exception, private settings and failure handling.

## Impact

`correlia_server/lib/server.dart` loads the settings for `people/sign_in_mail.dart`. Both request paths already share that sender. Keep `mailer` 7.3.1, the existing private file reader and the current database transactions. No API, schema, client or deployment changes.

`console-code-sign-in` owns the screens. The likely shared file is `docs/sign-in.md`. Change only its mail instructions. Preserve the screen instructions whichever change lands first. The console tests may use `correlia_server/test/support/smtp_receiver.dart` and `sign_in_process.dart`. Keep the catcher API and defaults intact. No shared production code change is expected.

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
