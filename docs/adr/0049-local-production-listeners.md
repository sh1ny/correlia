# 0049. Production runs on one machine and listens on loopback

- Status: accepted (2026-12-24)
- Supersedes: the limit to run modes `development` and `test` in [ADR 0048](0048-signed-in-console-access.md). The list of calls, the minimum roles and the rest of 0048 stay in force.
- Extends: [ADR 0046](0046-people-roles-and-code-sign-in.md) and [ADR 0048](0048-signed-in-console-access.md).
- Superseded in part by: [ADR 0052](0052-restricted-https-access.md), for the limit to local callers.
- Chosen by: user (change `local-production-mode`: S1, D1, D3 and D4). D2 is an agent choice.

## Context

ADR 0048 put every call behind a session and a role, but left production closed. An installation needs
production mode. Serverpod listens on every network address and has no setting for it, and sign-in still
has two weaknesses that ADR 0046 accepts only for local use: anyone who can reach the server can use up
an invited address's code requests, and many requests at once can delay alerts.

## Decision

### Listen on `127.0.0.1` (S1, D1, C1)

In production every role listens on `127.0.0.1`. `CORRELIA_LISTEN_ADDRESS` accepts that address or
`0.0.0.0`, and any other value stops the start before a socket or the database opens.

`0.0.0.0` is only for a container whose private network publishes its ports on the host's loopback
address. **Never set it on a server that runs directly on a host.** Access from another machine first
needs HTTPS, Secure cookies and the sign-in limit in
[#148](https://github.com/sh1ny/correlia/issues/148).

### Change only the address of the socket (D2)

Correlia starts Serverpod inside a Dart `IOOverrides` zone that replaces the address of wildcard binds.
Outgoing connections and other run modes do not change. An HTTP server that is not built on
`dart:io` ignores the zone, so check the sockets of the compiled server again before a new Serverpod
version or HTTP adapter ships.

### Production uses the same sign-in (D3)

The first admin, the emailed codes, the cookies and the roles work as ADRs 0046 and 0048 describe.
Workers and `staging` still refuse every call. The peer address, the Host header and forwarding headers
do not decide access in production. The listener limits who can connect, and the session decides the rest.

### Codes need POST, and a page needs the right origin (D4)

`codeSignIn.requestCode` and `codeSignIn.signIn` accept only POST, in every run mode. A browser sends no
Origin on a simple GET, so a GET from any web page would look like a native client.

In production, a call to either method that has an Origin must have exactly one, and it must be in
Serverpod's `allowedOrigins`. A native client may leave it out.

## Consequences

- The console opens at `http://127.0.0.1:18082` on the server itself and nowhere else.
- The cookie has no `Secure` attribute while the console uses plain HTTP on that machine. Anyone who
  controls the machine can read it. We trust that machine, its database and its private files.
- Cookies are not tied to a port. A hostile process on this server can get a signed-in person to open its own port on `127.0.0.1`. The browser then sends that process the session cookie. The owner accepts this risk until HTTPS because we do not defend against anyone with access to the server.
- A client that sent the code calls by GET must switch to POST. No client in this repository did.

Reversal cost: medium. Later installs use the setting and the two addresses.
