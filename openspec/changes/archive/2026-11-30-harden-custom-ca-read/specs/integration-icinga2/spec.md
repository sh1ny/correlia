# Spec Delta

## MODIFIED Requirements

### Requirement: Sender transport and diagnostics

The sender SHALL run with an empty environment and take every input from its arguments, SHALL require an explicit
`https` URL, or `http` only to a literal loopback address, connect
directly, never follow redirects, trust only the configured CA file or the fixed distribution CA bundle whatever
the environment says, count only HTTP 202 as delivered, and write to Icinga 2 only the status or error class.
The sender SHALL check type, mode and size on the open `--ca-file` it reads.

#### Scenario: Rejected delivery leaves no secret in Icinga 2 logs
- **WHEN** the shipped command running in a real Icinga 2 is rejected with 401, and Correlia's response body contains a marker text
- **THEN** Icinga 2's log holds the status and the command line with its texts and credential file paths, and neither the marker, the token, the HMAC key nor the signature

#### Scenario: Hostile inherited environment
- **WHEN** the Icinga 2 process runs with `http_proxy`, `ALL_PROXY`, `OPENSSL_CONF`, `SSL_CERT_FILE`, `SSL_CERT_DIR`, `CURL_CA_BUNDLE` and `SSLKEYLOGFILE` set, the proxies pointing at a recording listener and the CA settings naming a CA that signed an `https://` endpoint the configured trust does not include
- **AND** it sends notifications through the shipped command to a loopback `http://` URL and to that `https://` endpoint
- **THEN** the loopback delivery reaches Correlia directly, the recording listener receives nothing, the `https://` endpoint is refused before any request bytes are sent, and no key log file exists

#### Scenario: Configured CA is the only trust
- **WHEN** `--ca-file` names a private CA, and the sender sends once to an endpoint whose certificate that CA signed and once to one trusted only by the distribution bundle
- **THEN** the first is delivered and the second fails with exit status 3

#### Scenario: URL without a scheme or with a loopback name
- **WHEN** `--base-url` is `correlia.example:8080`, or `http://localhost:8080`
- **THEN** the sender exits with status 2 before reading any credential, and no connection is opened

#### Scenario: Plain HTTP to a remote host
- **WHEN** the configured base URL is `http://correlia.example:8080`
- **THEN** the sender exits with status 2 without opening a connection

#### Scenario: Non-regular credential file
- **WHEN** the `--hmac-key-file` argument names a FIFO
- **THEN** the sender exits with status 2 without opening it

#### Scenario: Credential file larger than its check
- **WHEN** the token file passes the type and size check but reading the opened file yields more than 4 KiB (an injected file that grows after the check)
- **THEN** the sender exits with status 2 naming only `--token-file`, having read at most 4 KiB and one byte, and opens no connection

#### Scenario: Blocking file after the check
- **WHEN** the sender has not received `--ca-file` bytes or an error before its 10-second deadline, measured by a monotonic clock
- **THEN** the sender exits with status 3 and the line `deadline`. A late success or error cannot replace that result or start a connection, even if the timer callback has not run.

#### Scenario: Credential file readable by others
- **WHEN** `--token-file` is a regular file with mode 0644
- **THEN** the sender exits with status 2 and `credential_mode --token-file` before connecting

#### Scenario: Peer never answers
- **WHEN** the endpoint accepts the connection and never sends response headers
- **THEN** the sender exits with status 3 and the line `deadline` within 10 s

#### Scenario: Only 202 counts as delivered
- **WHEN** the configured URL is answered with 200 and an HTML page by a reverse proxy
- **THEN** the sender exits with status 1 and logs only the status

#### Scenario: Redirect is not followed
- **WHEN** the configured URL answers with a redirect to another host
- **THEN** the sender exits with status 1 and sends no second request

#### Scenario: Concurrent signed notifications beyond the cap
- **WHEN** three HMAC notifications for one source overlap in time
- **THEN** the third is answered 503, the command exits non-zero and Icinga 2 logs the status, and the setup documentation names the cap and the loss

## ADDED Requirements

### Requirement: Configured CA validation and deadline

The sender SHALL reject a `--ca-file` that is not a regular file, is writable by group or others, or exceeds 1 MiB.
The configured CA file diagnostics apply only to an outcome received before the monotonic deadline.
At or after expiry the sender SHALL report exit status 3 and `deadline` instead.

#### Scenario: Symbolic link to a configured CA
- **WHEN** `--ca-file` is a symbolic link to a regular private CA with acceptable permissions and size
- **THEN** the sender uses that CA and delivers to an endpoint whose certificate it signed

#### Scenario: Configured CA parsing reaches the deadline
- **WHEN** the sender starts parsing `--ca-file` before the deadline but parsing fails at or after expiry
- **THEN** the sender reports status 3 and `deadline`, not `invalid_ca`, and does not connect

#### Scenario: Non-regular configured CA
- **WHEN** the sender opens a `--ca-file` that is a directory or FIFO
- **THEN** the sender exits with status 2 and `not_regular --ca-file` without reading CA bytes or connecting

#### Scenario: Configured CA cannot be opened
- **WHEN** the sender cannot open `--ca-file`
- **THEN** the sender exits with status 2 and `unreadable --ca-file`, without another pathname lookup or connection

#### Scenario: Oversized configured CA
- **WHEN** `--ca-file` passes the type and mode checks, but the reported size exceeds 1 MiB
- **THEN** the sender reads zero CA bytes, exits with status 2 and `too_large --ca-file`, and does not connect

#### Scenario: Configured CA read reaches the size limit
- **WHEN** `--ca-file` passes the metadata checks, but the bytes read exceed 1 MiB
- **THEN** the sender reads at most 1 MiB and one byte, exits with status 2 and `too_large --ca-file`, and does not connect

#### Scenario: Configured CA writable by others
- **WHEN** the sender opens a regular `--ca-file` with mode 0666
- **THEN** the sender exits with status 2 and `ca_mode --ca-file` without reading CA bytes or connecting

