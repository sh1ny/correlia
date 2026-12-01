# Private NATS server trust

## ADDED Requirements

### Requirement: Optional private NATS trust root

The output plugin SHALL accept `tls_ca_pem`, an optional bundle of public PEM CA certificates for a `tls://` server. On connect and reconnect it SHALL verify the server name and chain against only that bundle. The bundle SHALL NOT be logged.

#### Scenario: An operator uses a private CA
- **WHEN** the server presents a valid TLS certificate for the configured address that chains to `tls_ca_pem`
- **THEN** the plugin configures and publishes through the authenticated connection

#### Scenario: The trust configuration is invalid
- **WHEN** the field is not a string, is empty, contains malformed or non-CA material apart from whitespace, or is supplied with a non-TLS URL
- **THEN** configuration is rejected for `tls_ca_pem` without opening a connection or falling back to system trust

#### Scenario: The certificate does not match the endpoint or trusted CA
- **WHEN** a private bundle is configured and the server presents a certificate with the wrong name or a chain trusted only by the system roots
- **THEN** the plugin cannot configure or publish through that server

#### Scenario: A reconnect reaches an untrusted broker
- **WHEN** the configured connection drops and a broker on that address presents an untrusted certificate
- **THEN** the plugin does not publish to it or acknowledge delivery through it

#### Scenario: An alternate broker endpoint is advertised
- **WHEN** a broker advertises a different endpoint and `tls_ca_pem` is configured
- **THEN** initial configuration and reconnect dial only the configured URL, even if the alternate endpoint uses the same CA

#### Scenario: The trust root is omitted
- **WHEN** `tls_ca_pem` is absent
- **THEN** the existing TLS or non-TLS connection and credentials handling is unchanged
