# process-roles

## MODIFIED Requirements

### Requirement: Local production listeners
In `production` every role SHALL bind Serverpod listeners to `127.0.0.1` unless `CORRELIA_LISTEN_ADDRESS` selects `0.0.0.0` for a private container network. Only these two literal values are valid. A direct local launch SHALL leave the override unset. The shipped Compose service SHALL set `0.0.0.0` only inside its network. The choice SHALL NOT change outgoing connections or other run modes.

#### Scenario: LP1 Compiled local start
- **WHEN** the compiled `all` server starts with the shipped production settings and private inputs without the listen override
- **THEN** its only TCP listeners are IPv4 `127.0.0.1:18080` for the API and `127.0.0.1:18082` for web, including hooks, with no wildcard, IPv6 or Insights socket
- **AND** readiness and the built console answer there, neither port accepts a connection on `127.0.0.2`, and the server can connect to PostgreSQL and send mail

#### Scenario: LP2 Explicit selection
- **WHEN** production starts with either permitted address
- **THEN** both listeners use that IPv4 address and keep their ports

#### Scenario: LP3 Invalid selection
- **WHEN** the production setting is empty or anything else, including a host name, whitespace or an IPv6 literal
- **THEN** startup exits with usage status 2 naming the setting before opening a listener or database connection

#### Scenario: LP4 Effective settings
- **WHEN** Serverpod loads the shipped production settings without overrides
- **THEN** both public addresses use HTTP with the LP1 hosts and ports, the database is `correlia` on local PostgreSQL 16 at `127.0.0.1:5432` as `postgres` without a data path, the RPC limit is 2,621,440 bytes, and neither persistent nor console session logging is enabled
- **AND** the only browser origin is `http://127.0.0.1:18082`

#### Scenario: PC2 Compiled Compose start
- **WHEN** the same compiled `all` image runs under the shipped Compose settings with `CORRELIA_LISTEN_ADDRESS=0.0.0.0`
- **THEN** the server process owns exactly two listening TCP sockets, IPv4 `0.0.0.0:18080` and `0.0.0.0:18082`, with no IPv6 or Insights listener
- **AND** both services answer from another container on the project bridge and on the two published host loopback ports, with the same public URLs as LP4 and, by default, its browser origin

#### Scenario: H20 HTTPS changes no listener
- **WHEN** the compiled production server starts with the production HTTPS origin and Secure cookies
- **THEN** it keeps the same API and web sockets, local public host settings and lack of an Insights socket as the corresponding local or Compose start
- **AND** the HTTPS origin replaces the default browser origin rather than adding a second one
