## ADDED Requirements

### Requirement: Return search evidence only for the selected window

Both incident list calls SHALL accept optional text, opening bounds and grouping inside the existing query. Validate after admission and before list work. Return summary-only reasons, full counts for represented open groups and their team labels in the same view as the rows. A console requesting any of these choices SHALL reject an answer without evidence that the server supports them. Do not change the ledger, rights or read budget.

#### Scenario: SG7 A scoped window without an event
- **WHEN** a viewer reads a snapshot and then a feed with an empty activity page after a summary or team name changes, including while a concurrent write commits
- **THEN** each answer agrees with one committed view, even at the same incident version. `summaryMatches` maps only returned summary-only incident numbers to true for current or false for past. It is present even when empty. Grouped open numbers carry their full count in `groupCounts`. Only team grouping adds the assigned key and current name to assigned open window rows
- **AND** unfiltered totals, stamp, rules and threshold counts keep their scope. With the same cursor and data, entries, off-window updates, `more`, watermark, `heldBack` and next cursor match an ordinary read. No match metadata attaches to independent updates

#### Scenario: SG8 No hidden influence
- **WHEN** an outsider varies the search while only another team's incidents, peers, owners, placements and higher ranks change, then loses the last grant or reads under deny-all
- **THEN** at fixed readable facts, numbers, order, omissions, reasons, names and group counts stay the same. A guessed hidden value behaves like an absent value. No hidden name appears in a failure or a missing-value group. Deny-all returns no rows, groups, matches or reasons
- **AND** admin and newly granted reads include only what their own view permits. An old cursor grants nothing. Anonymous, removed and locally refused callers receive no business validation or result

#### Scenario: SG9 ID-5 before list work
- **WHEN** an admitted caller sends either method an impossible date, missing or invalid offset, empty bound, excess precision, equal or reversed range or invalid text, including with both slots occupied
- **THEN** for a decoded query return HTTP 400 with a typed `IncidentConsoleException` code `invalid_q`, `invalid_from`, `invalid_until` or `until_not_after_from`, in that priority. Check the instants after offset conversion. Never start a list read, return a default result, expose a supplied value or retry as a server failure
- **AND** accept uppercase T, seconds, optional one to nine fractional digits and Z or signed HH:MM, with real calendar and UTC years 0001 to 9999, hours 00 to 23 and minutes and seconds 00 to 59. Reject unknown grouping and malformed wire types without data

#### Scenario: SG10 Mixed clients and servers
- **WHEN** a previous client omits the new fields, or a new client gets old answers with both match totals but no `summaryMatches` for text alone, either bound alone, grouping alone or a combined query
- **THEN** old requests keep their rows and totals. For any new choice, including an empty result or grouping with Ended only, the console applies neither a snapshot nor a feed answer lacking the map. Show Error, keep only an earlier accepted same-query view as stale, and never retry with fewer choices
- **AND** check current generation and rights first. A compatible response with an empty map succeeds. Existing choices alone still follow IQ8

#### Scenario: SG11 Quiet and saturated searches
- **WHEN** a connected search stays off tab without events, two admitted reads are held, a third arrives and one admitted read exhausts its budget
- **THEN** the ordinary ten-second check still reads the applied query. The third receives `console_read_busy` without waiting in a server queue. The expired read returns `console_read_failed` with no partial result. A released slot admits a new read. No extra poller starts
