## ADDED Requirements

### Requirement: Return evidence for exact filters

Both incident list calls SHALL return `selectedNames` in the window whenever any name restriction applies, even if empty. Resolve only eligible specific choices, independent of other filters, in the same view. A choice result SHALL carry the same `accessStamp` as a list under the same rights. Preserve existing incident read admission, deadline and ledger behavior.

#### Scenario: NF11 Quiet and empty windows
- **WHEN** a team or monitor changes name, a person leaves or an assignment changes at equal incident version, then a snapshot and a feed with no activity match no rows
- **THEN** refresh each still eligible selection even on an empty intersection, drop unavailable labels and preserve the criterion. Shortcuts alone give an empty collection. Without name filters omit the field. At the same cursor and data keep entries, updates, watermark, heldBack, more and next cursor identical to the same query without names. No selection data attaches to independent updates

#### Scenario: NF12 Two places and one deadline
- **WHEN** two incident reads occupy the budget, a viewer asks for a menu, or a held menu takes the last place and a list arrives, then an admitted menu exhausts the injected deadline
- **THEN** the third request gets `console_read_busy` without database work. The expired request returns `console_read_failed` without partial results, retains its place until the driver settles and allows a later read. No input, actor address or returned choices enter diagnostics

#### Scenario: NF13 Mixed server answers
- **WHEN** a filtered snapshot or feed from an older process includes totals, search evidence and group counts but lacks selectedNames, even with no matches, only a shortcut or Ended only
- **THEN** check generation and rights first. Reject the entire answer as Error, retain only previously accepted same-query data marked stale and retry the same criteria by snapshot. No cursor, panel, speech, badge or update advances. Accept an empty collection. Keep the existing checks for other options

#### Scenario: NF14 Old calls and new admission
- **WHEN** older clients omit every new field and callers try the new unary method through the generated protocol and raw dispatch
- **THEN** old requests retain their results and shape. Apply AC1 to AC4 and AC16 to the method, refuse anonymous or removed callers without business data, and keep teams.search admin-only. Invalid business inputs confer no access
