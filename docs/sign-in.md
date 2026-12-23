# People and sign-in

Correlia is invite only. A person signs in with a six-digit code sent to their email. There are no passwords and nobody can register.

This release adds the calls below. It has no sign-in page yet, and existing lists, live updates and machine calls work as before without signing in. Every call on this page answers only on this computer, on a server that has finished starting, with the `api` or `all` role.

## Mail settings

Correlia sends codes through your mail server. Set all five variables:

| Variable | Value |
|---|---|
| `CORRELIA_SMTP_HOST` | Host name or address of the mail server. Its certificate must be valid for this name. |
| `CORRELIA_SMTP_PORT` | 465 for TLS from the start. Every other port, such as 587, must offer `STARTTLS`. |
| `CORRELIA_SMTP_SENDER` | Address the mail comes from |
| `CORRELIA_SMTP_USERNAME` | Login name, in plain ASCII |
| `CORRELIA_SMTP_PASSWORD_FILE` | Path of a file with the password on one line, in plain ASCII |

The user that runs Correlia must own the password file, and nobody else may read it (`chmod 600`). It must be a regular file of at most 4096 bytes, not a link. Correlia reads the settings and the file only at startup, so restart it after a change.

Correlia checks the certificate before it logs in and logs in with LOGIN or PLAIN before it sends mail. It does not support TLS from the start on ports other than 465.

With only the port and sender set, Correlia connects to `127.0.0.1` without a login. It accepts plain local mail and uses STARTTLS if offered. The certificate must then be trusted and valid for `127.0.0.1`.

Setting any of the other three variables, even to an empty value, asks for a remote server. If a setting is then missing or unusable, Correlia never falls back to the catcher. It logs one line at startup with the name of the setting, sends no codes and runs everything else as usual.

Correlia waits up to 15 seconds for the mail server to accept a message. After that the request fails, but the message can still arrive. Its code does not work, and trying it can use up one of the five tries of a newer code. Ask for a new code. The old message can arrive after the new one, so if the code in the newest message is refused, try the one from the message before it.

A failed delivery is logged as `Could not send a sign-in code:` with the reason. The caller still gets the ordinary answer. The log never contains the address, the code or the mail server's reply. `the mail server refused the message` can also mean that the server offers neither LOGIN nor PLAIN.

The evaluation bundle includes a mailbox for trying this out. Its private network cannot reach a mail server outside. See [its instructions](../tool/evaluation/bundle/README.md#sign-in).

## Private values

The `passwords.yaml` section of each run mode needs `emailSecretHashPepper` and `serverSideSessionKeyHashPepper`. The server does not start without them. `mise run setup` creates both in a new file. The [README](../README.md#local-ingest-setup) explains how to add them to an older one.

Keep them when you upgrade or move the server. A new session value signs everyone out. A new email value invalidates the codes that are still waiting.

Correlia hashes codes and sessions with a native library. The health checks do not test that library. After you build or change a server image, sign in once to check it.

## Browser settings

A browser session is a cookie that page scripts cannot read. The server refuses a sign-in from a page that does not ask for the cookie with the header `x-serverpod-auth-mode: cookie`. The server configuration needs `authCookie` and `allowedOrigins`. Browsers can sign in and open live updates only from the listed origins.

`secure: false` is acceptable only while the console and the server are both on this computer over plain HTTP.

`correlia_server/config/development.yaml` lists the server's own console on port 8082 and `flutter run` on port 8083. To use another port, set `SERVERPOD_ALLOWED_ORIGINS` to a comma-separated list, which replaces the one in the file.

## Become the first admin

Until the first admin exists, every start prints a new line in the server log:

```text
[correlia] First admin setup token: <token>
```

Only the token from the latest start works.

1. Call `firstAdmin.requestCode` with the token and your email. A wrong token is refused and sends nothing.
2. Read the code from your mailbox.
3. Call `firstAdmin.claim` with the same token, email and code. You are now signed in as an admin.

Asking again with another address cancels the earlier code. After the claim, nobody can use these two calls again and the token no longer works. Later you sign in with your email like everyone else.

## Sign in

`codeSignIn.requestCode` takes an email and always gives the same answer, whether or not the address was invited. `codeSignIn.signIn` takes the email and the code. It gives one refusal for every kind of failure.

- A code works once, for ten minutes, with at most five tries.
- A new code replaces the previous one.
- An address can ask five times in an hour. Later requests get the same answer but no mail. Signing in resets the count.
- The limit counts per address, not per caller. Anyone who can reach the server and knows an invited address can use up its requests or replace its code.
- A session ends after 12 hours without a call, or after seven days. The time of the last call is saved at most once a minute.
- If two calls for one address arrive at once, one of them may be refused or send no mail. Try again.
- If about ten different people ask for a code or sign in at the same moment, every call can wait 15 seconds and then send no mail or be refused. Alerts that arrive in that time are accepted late. Try again. This is a known limit while Correlia answers only on this computer.

`me.get` returns your ID, email and current role. `serverpod_auth_core.status.signOutDevice` signs this browser out. The other calls of the sign-in module are turned off.

## Manage people

Only an admin can use these calls.

| Call | Effect |
|---|---|
| `people.invite(email, role)` | Lets the address sign in as `viewer`, `incidentOperator` or `admin`. It sends no mail. |
| `people.changeRole(email, role)` | Applies from the person's next call. They stay signed in. |
| `people.remove(email)` | Ends every session and cancels an unused code. |

To let a removed person back in, invite them again with the role they should have now. They need a new code.

The last admin cannot be removed or given another role. Make someone else an admin first.

A refused call returns a `PeopleException` with one of these reasons: `notAdmin`, `invalidEmail`, `alreadyInvited`, `notFound` or `lastAdmin`.
