# icinga2-event-streams

## MODIFIED Requirements

### Requirement: Consumer status

Each stream source SHALL have a durable status without secrets: state, connection id, connected and last event
times, current and last sync with outcome and counts, unserved sync requests, consecutive sync timeouts, gap
count, oversize-line count, current lag and last error class. It SHALL be readable through a read-only API method that needs a signed-in person with at least the viewer role, and every state
change SHALL be logged.

#### Scenario: Status read locally
- **WHEN** a signed-in viewer calls the status method from loopback while a consumer is `connected`
- **THEN** it returns that source's status with no password, CA bytes or commitment

#### Scenario: Holder died with no replacement
- **WHEN** the only worker dies while its consumer is `connected`, and the `api` process keeps serving the status method
- **THEN** once the lease has expired by database time, the method and the documented status query report the source `stale`, not `connected`, without writing the status row

#### Scenario: Status method in production
- **WHEN** the status method is called without a session, in production mode or any other run mode
- **THEN** it is answered as signed out and returns no status, and the consumer's state changes are in the log

### Requirement: Event Streams setup documentation

Setup docs SHALL state the API grants and CA setup, one Icinga instance per stream source, all-role upgrade
before first publication, no older processes afterward, and that the status method needs a signed-in viewer.
The docs SHALL warn that an ambiguous object-query 404 fails the sync even for a genuinely empty collection.

#### Scenario: Setup items present
- **WHEN** the pre-review sweep reads the setup section
- **THEN** it finds the API grants, CA setup, one-instance rule, upgrade and rollback boundaries, status access note and warning that an ambiguous 404 fails even for an empty collection

#### Scenario: IS1 no claim of open status access
- **WHEN** the pre-review sweep reads the setup section and every other doc that names the status method
- **THEN** none says the method is open without a session in development or test mode, and any such sentence found fails the sweep until it is removed
