## MODIFIED Requirements

### Requirement: Share the incident criteria without widening them

At `/incidents` and `/` accept only `st=all|open|ended`, `severity=critical|error|warning`, `sort=sev|new|chg`, `q`, `from`, `until`, `group=none|team|rule|owner`. Defaults are all, any severity, severity order, no text, bounds or grouping. The console SHALL keep the received URI on entry and history. Only a choice or valid list link emits `/incidents` with nondefaults in that order. Reject decoding failures, empty or unknown names or values and repeated decoded names. Never widen a query.

#### Scenario: IQ5 Canonical address
- **WHEN** the reader opens `/?sort=new&severity=error&st=open`, `/incidents?sort=sev&st=all`, or a bare list path
- **THEN** the first means open incidents, error and worse, newest first. The others mean defaults. The address stays as received. Back leaves in one step and Forward restores it. Following the first list link writes `/incidents?st=open&severity=error&sort=new`. Changing a choice also writes canonical form
- **AND** `sort=chg` means latest visible change and `st=ended&sort=new` retains the open order for a later return to all

#### Scenario: IQ6 No partial parse
- **WHEN** a link includes `st`, `st=`, `=open`, `st=Open`, `st=open&st=open`, `st=open&%73t=ended`, `severity=any`, `sort=`, `st=%ZZ`, `st=%FF`, `st=open&team=storage` `q=`, `group=host` or `q=a&%71=b`
- **THEN** no incident read starts for it. No controls, previous results, incident badge or reflected input appear. The header follows the Alerts connection. Focus "This link does not work" and offer "Show all incidents" to open the default list
- **AND** keep the received address available for correction. After Alerts, the Incidents link restores a decodable bad link but opens `/incidents` for undecodable bytes like `%FF`. Back still reaches the error and does not trap the reader. Flutter may log a decoding error for such an address
- **AND** this page is not promised when an address with bytes that are not UTF-8, like `st=%FF`, is opened or reloaded directly. The web server answers it with a plain "Bad Request" (400) before the console loads

#### Scenario: SG1 A link keeps its meaning
- **WHEN** a reader opens `/?group=team&q=%20Disk%25_%20&from=2026-12-30T14%3A10%3A00%2B01%3A00&sort=sev` and chooses Open only
- **THEN** the original stays untouched until the choice. The console writes `/incidents?st=open&q=Disk%25_&from=2026-12-30T13%3A10%3A00Z&group=team`. Back restores the original once and Forward restores the choice. Neither rewrites the address
- **AND** omit explicit `group=none` on the next write. A literal plus needs %2B. A repeated bound, blank trimmed q, 129 characters, a bad group or an unknown criterion alongside a bad time rejects the whole link under IQ6. A single invalid time alone gets field correction instead

## ADDED Requirements

### Requirement: Find literal text and opening instants before the cut

The server SHALL intersect the existing filters with the opening range and one trimmed literal substring, ignoring case. Search the decimal number, opening rule ID, displayed shared values, displayed owner and available summaries of current or past members through that readable parent only. Include the lower bound and exclude the upper. Match each incident once before counting, ordering and limiting.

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
- **THEN** from 14:10:00+01:00 on that date includes the last two. Until that instant alone includes only the first. Adding an upper bound of 13:10:00.000000001Z to the first query leaves only the middle one
- **AND** reopening, crossing threshold and ending do not change the tested instant. An ended match still uses peak severity and the ended order

### Requirement: Group only the chosen open incidents

Grouping SHALL preserve the identity of the first 500 matches in IQ3 and IQ4. Partition just the chosen open rows by assigned team key, opening rule ID or displayed owner. Order groups by first appearance and rows within each by their original rank. Missing values form their own group. Each represented group counts all matching open incidents with that value, including those outside the window. Ended rows stay flat.

#### Scenario: SG5 One assignment per incident
- **WHEN** the sorted open teams are B, A, B and unassigned, two teams share a name and a member also belongs to an incident of A
- **THEN** group B has the first and third rows once each, then A, then No team. The other placement creates no assignment. Distinguish repeated names by exact key. A rename changes the name, not membership
- **AND** group identical opening rule IDs together across namespaces and removed rules. Group owners by exact displayed identity, never a hidden identifier. Separate Not acknowledged from a real value. Ended only has no group even if the address retains the choice

#### Scenario: SG6 A group spans or misses the cut
- **WHEN** 503 open and 12 ended match, with 498 A and two B among the first 500, followed by two B and one C
- **THEN** the only headers are A with 498 and B with four. Three open and 12 ended are omitted. Changing grouping changes no included number, rank within a group or omission total. No C label escapes the cut
- **AND** with 499 open matches the next place still goes to the first matching ended incident
