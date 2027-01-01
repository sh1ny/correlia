## ADDED Requirements

### Requirement: Count readable open groups and label returned teams

Both list calls SHALL accept optional grouping. Count each represented group over all matching opens in the window's committed view. Only under team grouping, supply team key and name for every returned assigned incident, including ended rows and updates. Grouping SHALL NOT change rights, rank, matching, totals, activity, update membership, cursor or budget. A grouped console SHALL reject a response without the count map before applying any part of it.

#### Scenario: SG7-G Quiet or concurrent changes
- **WHEN** a team is renamed, a person acknowledges an incident or a match beyond place 500 changes a count during a read, then the viewer receives another snapshot or an empty activity page
- **THEN** each window uses one committed view. The next view reflects the new facts even at equal incident version. For grouped requests `groupCounts` maps exactly the returned open decimal incident numbers to full positive counts, equal within each identity. Under team grouping every returned incident with a team carries `teamKey` and `teamName`, also in `updates`
- **AND** compared at the same cursor and view without grouping, IDs, reasons, stamp, threshold counts, totals, entries, more, heldBack and next cursor agree. `groupCounts` covers only the open rows of the window. Apart from the two team fields, `updates` is the same with and without grouping

#### Scenario: SG8-G Invisible competitors
- **WHEN** a viewer varies grouping and search while inaccessible incidents, namesakes, owners, rules, members, peers and high ranks change, then loses access or reads under deny-all
- **THEN** at fixed readable facts no label, disambiguating key, count, order, omission, match reason or error changes. Hidden names never appear in failures. A group absent from the open window contributes no heading or map entry, even if a readable update names its team. Deny-all returns no rows, an empty grouping map and zero counts. A cursor confers no rights
- **AND** newly granted readers and admins see only what their current scope admits. Anonymous, removed and locally refused callers get no business data

#### Scenario: SG9-G Wire choices
- **WHEN** a previous client omits grouping or an admitted caller sends team, rule, owner, an unknown enum or a wrong type to either call
- **THEN** absence or null keeps the ordinary answer without grouping fields. The three named choices keep the same matches. Invalid values fail without business data or a fallback query

#### Scenario: SG10-G Mixed responses
- **WHEN** a grouped snapshot or feed returns both totals and search evidence but no grouping map
- **THEN** after checking generation and access, reject the entire response, even for empty or Ended only results. Show Error with only an earlier accepted same-query view as stale. No cursor, ledger, source, panel, speech or badge update comes from the rejected page. Retry only the same criteria
- **AND** an empty map succeeds for no open rows. A heading whose incident has no count in the map shows no number. SG10 still applies independently to text and bounds. An obsolete refusal or error does not affect a newer view

#### Scenario: SG11-G Quiet and busy grouped reads
- **WHEN** a grouped list stays off tab without events, two reads occupy both slots and a third arrives, then a deadline expires
- **THEN** the ten-second check reads the applied criteria. The third read gets `console_read_busy` without queuing. Expiry gives `console_read_failed` without partial results. The next admitted read can reuse the released slot. SR1 through SR5 apply without a new poller
