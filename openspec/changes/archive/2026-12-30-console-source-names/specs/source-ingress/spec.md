## ADDED Requirements

### Requirement: Publish an optional source name

Bootstrap SHALL accept an optional `name` on each source in formats 1, 2 and 3. It SHALL preserve spelling, require 1 to 64 ASCII letters, digits or hyphens and reject duplicate names ignoring case across the file. It SHALL refuse exactly eight hex digits or a full 8-4-4-4-12 hex UUID, regardless of case. Only a supplied name SHALL enter that source's public snapshot. The UUID remains the identity.

#### Scenario: SN1 Old inputs and named sources
- **WHEN** the installer restarts with each previously valid format without names, then publishes names for webhook and stream sources, including a disabled source
- **THEN** the old canonical bytes and snapshot IDs match exactly and the same revision restarts. Valid names keep their spelling, including one and 64 characters, mixed case, digits and hyphens
- **AND** `abcdef0`, `abcdef012`, `abcdef0g`, `am-deadbeef`, `12345678-1234-1234-1234-123456789ab`, `12345678-1234-1234-1234-123456789abcd` and `12345678-1234-1234-1234-123456789abg` are valid. A name changes neither routing, credentials, grouping, namespaces nor fingerprints

#### Scenario: SN2 Reject the field without printing the input
- **WHEN** a name is null, not a string, empty, longer than 64 characters, or includes whitespace, a newline, punctuation other than a hyphen or a non-ASCII letter
- **THEN** bootstrap fails at `sources[i].name` with a bounded explanation of the allowed characters and length, without echoing the value
- **AND** `11111111`, `deadbeef`, `DEADBEEF`, `4e5C91D7` and `abcdef01-2345-6789-abcd-ef0123456789` in lower, upper or mixed case fail at the same field with `Choose a different name. This looks like a source ID.` No matching source has to exist. The error never echoes the value
- **AND** the second of `AM-Prod` and `am-prod` fails at its original file index with an explanation that another source uses that name, even if disabled. No failure replaces the active configuration

#### Scenario: SN3 Rename or remove through publication
- **WHEN** the installer changes only the spelling, removes a name or omits a source
- **THEN** a conflicting equal or lower revision or a wrong supplied expectation fails. A new higher revision under the existing publication rules changes the snapshot ID and replaces the active configuration atomically
- **AND** prior snapshots and pinned work keep their bytes. No stored alert, incident, activity, output or identity changes because of the name
