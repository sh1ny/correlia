## ADDED Requirements

### Requirement: Spread live reads

On the first wake-up for a connected, valid incident view, Incidents SHALL choose a random wait from zero through 1,000 ms. Later signals SHALL share that deadline. Expiry requests one serialized read of the current view. User choices, recovery and scheduled checks SHALL NOT wait for a wake timer. Alerts SHALL keep reading immediately on wake-up. A stopped view SHALL start no more reads.

#### Scenario: SR1 Signals keep coming
- **WHEN** Incidents receives a burst and then a steady stream, including during a read
- **THEN** at both zero and 1,000 ms the first deadline stands. If it expires during a read, one follow-up uses the returned position. If the read finishes first, the deadline still requests one read. No calls overlap

#### Scenario: SR2 Earlier work wins
- **WHEN** sign-in starts Incidents, Try now requests a read or a ten-second check falls inside an incident wake wait
- **THEN** the incident read is due immediately, consumes any wake wait and leaves the safety schedule unchanged

#### Scenario: SR3 A view ends or loses contact
- **WHEN** sign-out, denial, a changed access stamp, disposal or disconnection interrupts a pending incident wake or retry
- **THEN** cancelled work and obsolete replies cannot restart the view. New authorized lists start immediately. Recovery adds no delay to the normal identity check or read
- **AND** if the Alerts stream breaks after a wake queued a follow-up, the old Alerts reply starts no read while offline

#### Scenario: SR4 Another choice
- **WHEN** an incident filter or sort changes during a wake or busy wait, goes invalid or changes again offline
- **THEN** cancel old incident work, leave Alerts alone and request only the latest valid snapshot as soon as connected and checked, behind any running call

#### Scenario: SR5 Busy is not a new wake
- **WHEN** an incident list, member or refresh read returns busy and more signals or safety checks arrive
- **THEN** retain the view and queued work. Retry once after a fresh draw from the same range. Signals add at most one due list read and cannot cancel, postpone or duplicate the retry
