## ADDED Requirements

### Requirement: Return grouping facts only for the readable open window

Both incident list calls SHALL accept optional grouping and return evidence for it in the same committed view as the window. Give the full matching open count for each represented identity. Supply team key and name only for returned assigned open incidents under team grouping. Grouping SHALL NOT change access, rank, matching, section totals, activity, independent updates, cursor or budget. A grouped console SHALL reject an incompatible answer before applying any part of it.

#### Scenario: SG7-G Quiet or concurrent changes
- **WHEN** a team is renamed, a person acknowledges an incident or a match beyond place 500 changes a count during a read, then the viewer receives another snapshot or an empty activity page
- **THEN** each window uses one committed view. The next view reflects the new facts even at equal incident version. For grouped requests `groupCounts` maps exactly the returned open decimal incident numbers to full positive counts, equal within each identity. Assigned team rows carry `teamKey` and `teamName` together only in the grouped window for team
- **AND** compared at the same cursor and view without grouping, IDs, reasons, stamp, threshold counts, totals, entries, updates, more, heldBack and next cursor agree. Grouping facts never attach to independent updates

#### Scenario: SG8-G Invisible competitors
- **WHEN** a viewer varies grouping and search while inaccessible incidents, namesakes, owners, rules, members, peers and high ranks change, then loses access or reads under deny-all
- **THEN** at fixed readable facts no label, disambiguating key, count, order, omission, match reason or error changes. Hidden names never appear in failures. An omitted-only group gives no label or key. Deny-all returns no rows or grouping facts and zero counts. A cursor confers no rights
- **AND** newly granted readers and admins see only what their current scope admits. Anonymous, removed and locally refused callers get no business data

#### Scenario: SG9-G Wire choices
- **WHEN** a previous client omits grouping or an admitted caller sends team, rule, owner, an unknown enum or a wrong type to either call
- **THEN** absence or null keeps the ordinary answer without grouping fields. The three named choices keep the same matches. Invalid values fail without business data or a fallback query

#### Scenario: SG10-G Mixed responses
- **WHEN** a grouped snapshot or feed returns both totals and search evidence but no grouping map, or gives missing IDs, inconsistent counts or an incomplete team pair
- **THEN** after checking generation and access, reject the entire response, even for empty or Ended only results without the map. Show Error with only an earlier accepted same-query view as stale. No cursor, ledger, source, panel, speech or badge update comes from the rejected page. Retry only the same criteria
- **AND** an empty map succeeds for no open rows. SG10 still applies independently to text and bounds. An obsolete refusal or error does not affect a newer view

#### Scenario: SG11-G Quiet and busy grouped reads
- **WHEN** a grouped list stays off tab without events, two reads occupy both slots and a third arrives, then a deadline expires
- **THEN** the ten-second check reads the applied criteria. The third read gets `console_read_busy` without queuing. Expiry gives `console_read_failed` without partial results. The next admitted read can reuse the released slot. SR1 through SR5 apply without a new poller
