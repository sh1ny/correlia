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
- **WHEN** a signed-in operator requests status on a ready local production server with a connected consumer
- **THEN** the method reports the connected source without secrets and the state change still appears in the log
#### Scenario: AC8 No status for viewers
- **WHEN** a viewer requests a known or unknown source
- **THEN** access is refused without revealing whether that source exists
### Requirement: Event Streams setup documentation
Setup docs SHALL state the API grants and CA setup, one Icinga instance per stream source, all-role upgrade
before first publication, no older processes afterward, and status access for local operators and admins including production.
The docs SHALL cover rollback boundaries and warn that an ambiguous object-query 404 fails the sync even for a genuinely empty collection.
#### Scenario: Setup items present
- **WHEN** an operator follows the setup steps and checks the configured stream on a local production server
- **THEN** the signed-in operator can read status without database access, while a viewer cannot
