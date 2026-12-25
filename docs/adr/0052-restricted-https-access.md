# 0052. Another machine reaches Correlia only through one restricted HTTPS site

- Status: accepted (2026-12-25)
- Supersedes: four parts of earlier decisions, listed below. The rest of each stays in force.
- Extends: [ADR 0046](0046-people-roles-and-code-sign-in.md), [ADR 0048](0048-signed-in-console-access.md), [ADR 0049](0049-local-production-listeners.md) and [ADR 0051](0051-production-compose-stack.md).
- Chosen by: user (change `https-access`: S1 to S3, D1, D3 and D4). D2 and D5 are agent choices.

## Context

Production listens on loopback only. ADR 0049 names what has to come before access from another machine:
HTTPS, Secure cookies and the sign-in limit in [#148](https://github.com/sh1ny/correlia/issues/148). Twelve
code requests at once filled the database pool and held up an alert for 14.9 seconds. The reply to a code
request also waited for the mail, so its delay told a caller whether the address was invited.

## Decision

### Four sign-in calls at a time (D1)

Each API process works on at most four sign-in calls. The ordinary code request, sign-in, the first-admin
request and the claim share the four places. A call keeps its place until its work and cleanup end, even
if the caller has left. Nothing waits for a place. When all four are taken:

- an ordinary code request gets its normal empty answer, and no mail follows,
- the first-admin request gets a general refusal that does not blame the token,
- sign-in and the claim get their usual refusal.

A refused call opens no sign-in transaction, looks up no person and spends no code or attempt.

Serverpod reads a session that comes with the call before the method runs. This takes one connection for a
short time and returns it before Correlia counts the call. We accept that instead of wrapping Serverpod's
authentication. Look at it again if that lookup ever holds its connection while the method runs.

### An ordinary code request is answered before the lookup (D2)

The server answers, then looks up the person and sends the mail. The answer proves neither delivery nor
that a code exists. If the server stops in between, the request is lost and nothing repeats it. The person
asks again. The owner accepted this instead of a stored mail queue.

### One HTTPS name on the operator's network (S2, D4)

Stock nginx serves one name on port 443, either the operator's own nginx or the optional service in the
bundle. It admits only the client network that the operator lists, by the address of the connection.
Forwarding headers decide nothing. It allows each client address ten sign-in calls a minute and five more
at once. The access log keeps the client address, method, safe path, statuses and duration. It never
keeps a query, a webhook token, a code or a cookie. nginx writes no error log for requests, because those
messages repeat the full URL.

The operator supplies and renews the certificate. Do not put this site on the public Internet.

Correlia's own listeners do not change (C4). Never publish ports 18080 and 18082 themselves.

### HTTPS is a separate file, chosen once (S3, D3)

`compose.https.yaml` requires the public origin and turns Secure cookies on. A Compose profile alone cannot
change the settings of another service. The profile `https` adds the packaged nginx. The operator saves the
files and the profile once in the installation's `.env` as `COMPOSE_FILE` and `COMPOSE_PROFILES`, so every
start, stop and update uses the same choice. The base file alone needs no `.env`.

## What this replaces

- In 0046: the accepted pool stall, and the statement that the limits hold only for a local install.
- In 0048: the statement that the console and its calls answer only on the computer that runs the server.
- In 0049: the statement that the console opens on the server itself and nowhere else.
- In 0051: the rule that no service except Correlia publishes a port. The packaged nginx may publish 443.

The private listeners, the list of calls, the roles, the source credentials and the manual start after a
crash or reboot stay.

## Limits the owner accepted

- **Shared addresses (C3).** People behind one NAT address share its sign-in allowance. One address can send
  six calls at once and take all four places for a moment. No place is reserved for anyone.
- **Codes of a known address (C3).** Anyone on the listed network who knows an invited address can replace
  its code or use up its five requests an hour.
- **A wrong code can show an invitation (C6).** The server checks a slow hash only for an invited address
  with a code, so that refusal can take longer.
- **The fourth place can show an invitation (C6).** A caller who knows three invited addresses can occupy
  three places, ask for a code for another address, and tell from the first-admin refusal whether that
  request took the fourth.

The last two need a caller on the listed network. Neither changes the answer to the ordinary request.

## Consequences

- Automation must wait for the mail and not for the answer to its request.
- The page shows its normal next step when the server was busy. The person may notice only that no mail came.
- Cookies are not tied to a port. Another HTTPS service on the same name receives the session cookie. The
  warning in ADR 0049 about plain HTTP on `127.0.0.1` still holds for a local install.
- With HTTPS selected, the local page is no longer an allowed browser origin. Tools without an Origin still
  work on the server itself.
- Changing the origin ends no session. Sign out before switching.

Reversal cost: high. Clients rely on the early answer, and operators rely on the network limit.
