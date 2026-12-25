# https-access Specification

## Purpose
Let operators admit their network to one HTTPS name for Correlia without publishing its own listeners or granting a caller new permissions.

## Requirements

### Requirement: One name on one network
The supplied site SHALL serve one operator-selected HTTPS name on port 443 and only the listed client network. It SHALL use the actual peer address, not forwarding headers. Only the operator supplies and renews the certificate and key. The site SHALL NOT expose health probes or a second HTTP listener.

#### Scenario: H1 Trusted name
- **WHEN** a client on the listed network opens a console link by the configured name with the issuer trusted
- **THEN** TLS verifies, the console loads and its configuration names exactly `https://<name>/rpc/` with no loopback URL

#### Scenario: H2 Wrong network or name
- **WHEN** an unlisted peer asks for a page, the configuration, an RPC, the live connection or a hook, even with forwarding headers naming an admitted address
- **THEN** each request gets 403, with no upstream action or configuration body
- **AND** the access log shows the denied client's address and status, and on an otherwise valid TLS connection a wrong HTTP host gets 421, not the console

#### Scenario: H3 Local probes only
- **WHEN** an admitted client requests `/livez`, `/readyz` or `/startupz`, including the trailing slash forms, or tries a GET through `/rpc/`
- **THEN** no health result is returned, while the local probes still answer

### Requirement: One browser origin
The site SHALL serve the built console, POST calls under `/rpc/` and live updates at `/v1/websocket` from the same origin. The matching production settings SHALL replace the local browser origin and set Secure on the host-only HttpOnly session cookie. Neither scripts nor the sign-in response body SHALL receive a usable bearer.

#### Scenario: H4 Claim, sign in and follow alerts
- **WHEN** the installer claims the first admin through the site, signs out and signs in by email, then reloads the console and an alert arrives
- **THEN** the browser retains the signed-in person on reload, opens a secure WebSocket and shows the new alert without another reload
- **AND** the session cookie has Secure, HttpOnly, SameSite=Lax, Path=/ and no Domain, and a lifetime of at most seven days

#### Scenario: H5 Origin and cookie scope
- **WHEN** the browser uses the HTTPS session and checks cookie eligibility for the numeric loopback address, plain HTTP on the DNS name and another HTTPS port on that name
- **THEN** neither of the first two receives that cookie, but the other HTTPS port on the same name is in scope
- **AND** the former local page and a foreign origin cannot request an ordinary code, use a cookie for a protected read or open the live stream, while a native POST without Origin can still sign in

### Requirement: Limit each sign-in sender
The site SHALL share one sustained rate of ten requests per minute per client IP across both sign-in endpoints, including method selection in the URL or body. It SHALL admit a burst of five excess requests without delaying them and return 429 for excess beyond the burst. Other RPCs, streams and hooks SHALL NOT spend this allowance.

#### Scenario: H6 Two clients
- **WHEN** an admitted sender reaches its limit across setup, code requests and exchanges and another client address makes its first request
- **THEN** the site returns 429 to the first sender without starting more sign-in work and forwards the second request independently
- **AND** changing a forwarding header cannot buy a new allowance, and unrelated reads and hooks can still reach Correlia

#### Scenario: H7 Wrong method
- **WHEN** a client sends GET or HEAD to a sign-in RPC instead of POST
- **THEN** it cannot request mail or exchange a code and a previously valid code remains usable

### Requirement: Preserve webhook delivery
The site SHALL preserve webhook paths, queries, credentials, signing headers, body bytes, response status and retry advice. Access logs SHALL show client address, time, method, safe path, response and upstream status and duration. Site logs SHALL NOT expose path credentials, query arguments, message bodies, codes, cookies or authorization headers.

#### Scenario: H8 Authorized delivery
- **WHEN** an admitted source submits a bearer-authenticated alert and a separate valid signed delivery with an idempotency key and nontrivial body bytes
- **THEN** both are accepted, a repeated delivery with the same key and bytes has no second effect, and a person can see the resulting alerts

#### Scenario: H9 Refused delivery
- **WHEN** a caller supplies only a person session, a wrong source secret or changed signed bytes, or an upstream returns 503 with `Retry-After`
- **THEN** the unauthenticated deliveries fail without a new receipt or alert, and the 503 response retains its status and `Retry-After` value
- **AND** the log shows both statuses for proxied calls, and private test values stay out of site and application logs, including on an upstream failure
