# Spec Delta

## MODIFIED Requirements

### Requirement: Consumer status

Each stream source SHALL have a durable status without secrets: state, connection id, connected and last event
times, current and last sync with outcome and counts, unserved sync requests, consecutive sync timeouts, gap
count, oversize-line count, current lag and last error class. It SHALL be readable through a read-only API method for operators and admins under the console access policy, and every state
change SHALL be logged.

#### Scenario: Status read locally
- **WHEN** a signed-in operator calls the status method in development mode from loopback while a consumer is `connected`
- **THEN** it returns that source's status with no password, CA bytes or commitment

#### Scenario: Holder died with no replacement
- **WHEN** the only worker dies while its consumer is `connected`, and the `api` process keeps serving the status method
- **THEN** once the lease has expired by database time, the method and the documented status query report the source `stale`, not `connected`, without writing the status row

#### Scenario: Status method in production
- **WHEN** the status method is called in production mode
- **THEN** it is refused as the console access policy refuses it, and the consumer's state changes are in the log

#### Scenario: AC8 No status for viewers
- **WHEN** a viewer requests a known or unknown source
- **THEN** access is refused without revealing whether that source exists
