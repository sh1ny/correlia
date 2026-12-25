# Protect sign-in and offer one HTTPS name

## Why

Twelve simultaneous code requests once held up an alert for 14.9 seconds. Waiting for mail can also tell a caller which addresses have invitations. [Issue #148 and its timing requirement](https://github.com/sh1ny/correlia/issues/148#issuecomment-7955061456) must be addressed before another machine can use sign-in. This is M10 foundations, change 2, packaging PR 5 of 7. The owner checks both installations and recovery at milestone close, after the systemd package and backup guide exist.

## What Changes

- **BREAKING** An ordinary code request returns before Correlia looks up the person or tries to send mail. A successful response does not mean a message was sent. Automation must wait for new mail. A crash can lose a request. Ask again if nothing arrives.
- Share four places per server process across the two code requests and two exchanges. Refuse excess work before a sign-in transaction. Serverpod may first look up a supplied session. Setup and both exchanges still wait for their result. Keep the existing proof, attempts and expiry rules.
- Leave the default installation local. Offer one production HTTPS name on the operator's network through stock nginx, either on the host or as an optional Compose service. Use it for the console, RPCs, live updates and authenticated webhooks. Operators supply and renew certificates.
- Save mail and HTTPS choices once in the installation's `.env`. Use plain Compose commands on every start, stop and update. The base file alone needs no `.env`.
- Limit sign-in requests by client IP at nginx. Log the peer and outcome without queries, webhook tokens or proof. Enable Secure cookies and replace the local browser origin for HTTPS. Keep the complete access list, session checks and source credentials.

## Capabilities

### New Capabilities

- `https-access`: one restricted site, request routing, sender limits and the browser session over TLS.

### Modified Capabilities

- `code-sign-in`: bound all four methods, reply early to ordinary requests and allow access through the production site.
- `call-access`: apply the existing list to HTTPS without granting proxy headers any authority.
- `evaluation-packaging`: keep the private bridge and local ports, with an optional nginx service as the only published exception.
- `process-roles`: distinguish the default browser origin from the HTTPS override without changing sockets.

## Impact

Server sign-in dispatch and the mail callers in tests and demos change. The bundle gains a site example and an optional service. Installation, sign-in instructions and architecture records change with them. No generated API, database migration, new Dart package or sign-in screen change. The coordinator runs the independent design review, at most two rounds. The build needs a separate owner decision.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Bound sign-in before enabling remote access

- **Choice:** Include #148, the early reply and the sender limit in this change. Accept loss of an unmailed request on a crash.
- **Rejected:** Exposing today's sign-in first would expose the pool stall and membership-dependent response time. A durable mail queue would keep state the owner does not require.
- **Reversal cost:** high, callers can no longer treat the reply as a delivery barrier.
- **Important:** yes, this changes what an RPC reply means.
- **Chosen by:** user, approved packaging plan and crash decision.

### S2: One optional site on the operator's network

- **Choice:** Offer stock nginx on the host or in Compose. Keep production empty on first install, use `compose.smtp.yaml` for real mail and start containers by hand after a reboot or crash.
- **Rejected:** A public site would expose invited addresses to unrestricted code replacement. Publishing Correlia directly would omit the sender limit. No custom proxy, relay, connector, automatic certificate service, Caddy package, releases, publication or systemd here. Leave [#165](https://github.com/sh1ny/correlia/issues/165) separate.
- **Reversal cost:** high, clients and operators rely on the network boundary.
- **Important:** yes, this decides who can connect and who manages TLS.
- **Chosen by:** user, approved seven-PR plan and installation decisions.

### S3: Select HTTPS separately from mail

- **Choice:** Add `compose.https.yaml` to require the public origin and turn Secure on. Save `COMPOSE_FILE` and `COMPOSE_PROFILES` in `.env`, including for mail alone. Only packaged nginx needs profile `https`.
- **Rejected:** A profile alone cannot change the app's settings. Repeating flags risks dropping the HTTPS settings on update or leaving nginx running after stop.
- **Reversal cost:** medium, changes the guide for every installation that adds a file.
- **Important:** yes, this changes the approved installation command.
- **Chosen by:** user, item 615: "Yes, a separate file" and "Yes, once in .env". These replace editing the base file and repeating the selection on the command line.
