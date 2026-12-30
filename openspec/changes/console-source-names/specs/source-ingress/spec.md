## ADDED Requirements

### Requirement: Publish an optional source name

Bootstrap SHALL accept an optional `name` on each source in formats 1, 2 and 3. It SHALL preserve spelling, require 1 to 64 ASCII letters, digits or hyphens and reject duplicate names ignoring case across the file. Only a supplied name SHALL enter that source's public snapshot. The UUID remains the identity.

#### Scenario: SN1 Old inputs and named sources
- **WHEN** the installer restarts with each previously valid format without names, then publishes names for webhook and stream sources, including a disabled source
- **THEN** the old canonical bytes and snapshot IDs match exactly and the same revision restarts. Names of one and 64 characters, mixed case, digits, hyphens, a UUID and an eight-digit ending keep their spelling
- **AND** a name equal to another source's ID neither identifies that source nor changes routing, credentials, grouping, namespaces or fingerprints

#### Scenario: SN2 Reject the field without printing the input
- **WHEN** a name is null, not a string, empty, longer than 64 characters, or includes whitespace, a newline, punctuation other than a hyphen or a non-ASCII letter
- **THEN** bootstrap fails at `sources[i].name` with a bounded explanation of the allowed characters and length, without echoing the value
- **AND** the second of `AM-Prod` and `am-prod` fails at its original file index with an explanation that another source uses that name, even if disabled. Neither failure replaces the active configuration

#### Scenario: SN3 Rename or remove through publication
- **WHEN** the installer changes only the spelling, removes a name or omits a source
- **THEN** a conflicting equal or lower revision or a wrong supplied expectation fails. A new higher revision under the existing publication rules changes the snapshot ID and replaces the active configuration atomically
- **AND** prior snapshots and pinned work keep their bytes. No stored alert, incident, activity, output or identity changes because of the name
