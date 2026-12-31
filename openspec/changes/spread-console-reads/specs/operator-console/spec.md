<!-- Item 782, 2026-12-31: "Correlia: how long may a console wait, at most, before it reads after a change? -> Up to one second (recommended)" -->
<!-- Draft for D2 option A. If the owner chooses B, keep Live alert list unchanged and limit the wake wait to Incidents. -->

## MODIFIED Requirements

### Requirement: Live alert list

The console SHALL show the firing alerts with:
- severity;
- summary;
- source instance;
- time since firing began;
- last observed time.

It loads a snapshot, follows the change feed on coalesced wake-ups and checks every 10 seconds even without one. A firing alert SHALL appear without a reload, and a resolved one SHALL leave the list.

#### Scenario: New alert appears live
- **WHEN** the console is open and a webhook makes a new alert fire
- **THEN** the alert appears in the list without a page reload

#### Scenario: Resolved alert leaves the list
- **WHEN** a listed alert is resolved by a newer observation
- **THEN** it is removed from the list without a page reload

#### Scenario: Wake-up stream silent
- **WHEN** an alert fires while the console's wake-up stream delivers nothing but stays connected
- **THEN** the alert appears within one 10 second safety pull

## ADDED Requirements

### Requirement: Spread live reads

Each connected list SHALL independently choose a random wait from zero through 1,000 ms on its first wake-up. Later signals SHALL share that deadline. Expiry requests one serialized read of the current view. User choices, recovery and scheduled checks SHALL NOT wait for a wake timer. A stopped view SHALL start no more reads.

#### Scenario: SR1 Signals keep coming
- **WHEN** either list receives a burst and then a steady stream, including during a read
- **THEN** even at either end of the range the first deadline stands, each wait requests one read and an expiry during a read leaves one follow-up using the returned position, never a parallel call

#### Scenario: SR2 Earlier work wins
- **WHEN** sign-in starts both lists, Try now requests a read or a ten-second check falls inside a wait
- **THEN** the read is due immediately, consumes any wake wait and preserves the safety schedule, including full Alert replacements

#### Scenario: SR3 A view ends or loses contact
- **WHEN** a wait overlaps sign-out, denial, a changed access stamp, disposal or a broken connection
- **THEN** neither the cancelled callback nor an obsolete reply can restart that view. New authorized lists start immediately. On reconnect the normal identity check and recovery read take no extra wait

#### Scenario: SR4 Another choice
- **WHEN** a filter or sort changes during a wake or busy wait, goes invalid or changes again offline
- **THEN** cancel old incident work, leave Alerts alone and request only the latest valid snapshot as soon as connected and checked, behind any running call

#### Scenario: SR5 Busy is not a new wake
- **WHEN** a list, member or refresh read returns busy and more signals or safety checks arrive
- **THEN** retain the view and queued work. Retry once after a fresh draw from the same range. Signals add at most one due list read and cannot cancel, postpone or duplicate the retry
