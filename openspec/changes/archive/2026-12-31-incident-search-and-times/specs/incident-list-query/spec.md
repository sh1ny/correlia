## MODIFIED Requirements

### Requirement: Share the incident criteria without widening them

At `/incidents` and `/` the console SHALL accept only `st=all|open|ended`, `severity=critical|error|warning`, `sort=sev|new|chg`, `q`, `from` and `until`. Defaults are all, any severity, severity order and no text or bounds. Keep the received URI on entry and history. Only a choice or valid list link emits `/incidents` with nondefaults in that order. Reject decoding failures, duplicate decoded names and unknown or empty keys or values. Invalid bounds alone use SG14. Never widen a query.

#### Scenario: IQ5 Canonical address
- **WHEN** the reader opens `/?sort=new&severity=error&st=open`, `/incidents?sort=sev&st=all`, or a bare list path
- **THEN** the first means open incidents, error and worse, newest first. The others mean defaults. The address stays as received. Back leaves in one step and Forward restores it. Following the first list link writes `/incidents?st=open&severity=error&sort=new`. Changing a choice also writes canonical form
- **AND** `sort=chg` means latest visible change and `st=ended&sort=new` retains the open order for a later return to all

#### Scenario: IQ6 No partial parse
- **WHEN** a link includes `st`, `st=`, `=open`, `st=Open`, `st=open&st=open`, `st=open&%73t=ended`, `severity=any`, `sort=`, `st=%ZZ`, `st=%FF`, `st=open&team=storage`, `q=`, `group=`, `group=team` or `q=a&%71=b`
- **THEN** no incident read starts for it. No controls, previous results, incident badge or reflected input appear. The header follows the Alerts connection. Focus "This link does not work" and offer "Show all incidents" to open the default list
- **AND** keep the received address available for correction. After Alerts, the Incidents link restores a decodable bad link but opens `/incidents` for undecodable bytes like `%FF`. Back still reaches the error and does not trap the reader. Flutter may log a decoding error for such an address
- **AND** this page is not promised when an address with bytes that are not UTF-8, like `st=%FF`, is opened or reloaded directly. The web server answers it with a plain "Bad Request" (400) before the console loads

#### Scenario: SG1 A link keeps its meaning
- **WHEN** a reader opens `/?q=%20Disk%25_%20&from=2026-12-30T14%3A10%3A00%2B01%3A00&sort=sev` and chooses Open only
- **THEN** the original stays untouched until the choice. The console writes `/incidents?st=open&q=Disk%25_&from=2026-12-30T13%3A10%3A00Z`. Back restores the original once and Forward restores the choice. Neither rewrites the address
- **AND** a literal plus needs %2B. A repeated bound, blank trimmed q, 129 characters or an unknown criterion alongside a bad time rejects the whole link under IQ6. An otherwise valid link with bad bounds, including an empty bound, gets field correction instead

## ADDED Requirements

### Requirement: Find literal text and opening instants before the cut

The server SHALL intersect the existing filters with the opening range and one trimmed literal substring after lowercasing both sides in the database locale. Search the decimal number, opening rule ID, displayed shared values, displayed owner and available summaries of current or past members through that readable parent only. Include the lower bound and exclude the upper. Match each incident once before counting, ordering and limiting.

#### Scenario: SG2 Literal text and departed alerts
- **WHEN** incident 1042 opened under disk-pressure with host web-30, owner alex@example.test and an alert that left whose current summary is "Disk 95%_full"
- **THEN** "04", " PRESSURE ", "WEB-30", "alex@", "sk" and "%_" each find it. "%_" does not match "95XXfull". Multiple matching members give one row and one match
- **AND** a summary alone can bring a match from beyond place 500 or beyond the loaded member pages. Prefer a direct hit, then a current summary, then a departed one. Return the reason for a summary-only hit without naming a peer

#### Scenario: SG3 A field is not a document
- **WHEN** a term occurs only in a note, payload, selector, JSON key, hidden peer, source name, team, unshown suffix, historical summary revision or a person's undisplayed reference
- **THEN** it adds no match, reason or count. Do not join adjacent fields to make a match. A readable parent still admits its own member summary even if the alert is absent from Alerts
- **AND** accept one through 128 Unicode scalar values after trimming, including 128 supplementary letters. An empty form submission removes the restriction. Reject present blank API text, controls and overlength text, never truncate

#### Scenario: SG4 Exact opening bounds
- **WHEN** three otherwise matching incidents opened one nanosecond before, at and one nanosecond after 2026-12-30T13:10:00Z
- **THEN** from 14:10:00+01:00 on that date includes the last two. Before that instant alone includes only the first. Adding an upper bound of 13:10:00.000000001Z to the first query leaves only the middle one
- **AND** reopening, crossing threshold and ending do not change the tested instant. An ended match still uses peak severity and the ended order
