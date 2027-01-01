# incident-list-query Specification

## Purpose
Let readers find and share a subset of the incidents they may read, including matches outside the ordinary first 500.

## Requirements

### Requirement: Match crossed incidents before limiting

The server SHALL intersect status and severity over readable crossed incidents in the default tenant. All includes open and ended. Ended includes resolved and closed, including merged. A severity filter SHALL use current severity for open and peak for ended, even after manual close with firing members. It SHALL NOT change either displayed value.

#### Scenario: IQ1 Every threshold and status
- **WHEN** a caller combines each status with any severity, critical only, error and above or warning and above
- **THEN** any accepts all severities including absent, critical accepts only critical, error adds error and warning adds warning. Unknown, info and absent match none of the three thresholds
- **AND** an open warning with a critical peak misses error, but after close it matches critical even if its remaining members are warnings

#### Scenario: IQ2 A match beyond the default window
- **WHEN** 501 matching ended incidents follow 600 open incidents and there are also uncrossed groups, another tenant and an unreadable incident
- **THEN** ended only returns the first 500 matching ended rows, zero matching open, 501 matching ended and one omission. The other tenant, uncrossed and inaccessible rows use no places

### Requirement: Order open matches and fill with ended matches

Open matches SHALL precede ended matches. Order open by critical, error, warning, unknown, info, none then newest opening by default, or by newest opening alone or latest visible change alone. Compare opening seconds then nanoseconds descending. Order ended only by latest visible change. Compare changes descending with missing times last. Break all remaining ties by ascending numeric incident number. Limit the combined result to 500.

#### Scenario: IQ3 Three orders with ties
- **WHEN** open 9 and 10 are critical with identical opening and change times, 11 is a warning opened one nanosecond later and 12 is info with the oldest opening and latest change, with 11 unchanged since before 9
- **THEN** severity gives 9, 10, 11, 12, newest gives 11, 9, 10, 12 and latest change gives 12, 9, 10, 11
- **AND** a later private note or unclassified event does not change the order

#### Scenario: IQ4 Ended fill and null times
- **WHEN** 499 open and three ended incidents match, two ended tie for latest change and the third has no visible time
- **THEN** each order gives the last place to the smaller tied number and omits two ended. Ended only shows both tied rows in numeric order before the undated one. With 500 open matches no ended row fits

### Requirement: Share the incident criteria without widening them

At `/incidents` and `/` accept only `st=all|open|ended`, `severity=critical|error|warning`, `sort=sev|new|chg`, `q`, `from`, `until`, `group=none|team|rule|owner`, `team`, `owner`, `rule`, `source`. Default to all, severity order, no other choices. Keep entry and history URIs. The console SHALL write nondefaults in that order on choices and valid list links. Reject decoding errors, duplicate decoded names and unknown or empty terms. Bad bounds alone use SG14. Never widen.

#### Scenario: IQ5 Canonical address
- **WHEN** the reader opens `/?sort=new&severity=error&st=open`, `/incidents?sort=sev&st=all`, or a bare list path
- **THEN** the first means open incidents, error and worse, newest first. The others mean defaults. The address stays as received. Back leaves in one step and Forward restores it. Following the first list link writes `/incidents?st=open&severity=error&sort=new`. Changing a choice also writes canonical form
- **AND** `sort=chg` means latest visible change and `st=ended&sort=new` retains the open order for a later return to all

#### Scenario: IQ6 No partial parse
- **WHEN** a link includes `st`, `st=`, `=open`, `st=Open`, `st=open&st=open`, `st=open&%73t=ended`, `severity=any`, `sort=`, `st=%ZZ`, `st=%FF`, `st=open&team=storage`, `q=`, `group=`, `group=Team` or `q=a&%71=b`
- **THEN** no incident read starts for it. No controls, previous results, incident badge or reflected input appear. The header follows the Alerts connection. Focus "This link does not work" and offer "Show all incidents" to open the default list
- **AND** keep the received address available for correction. After Alerts, the Incidents link restores a decodable bad link but opens `/incidents` for undecodable bytes like `%FF`. Back still reaches the error and does not trap the reader. Flutter may log a decoding error for such an address
- **AND** this page is not promised when an address with bytes that are not UTF-8, like `st=%FF`, is opened or reloaded directly. The web server answers it with a plain "Bad Request" (400) before the console loads

#### Scenario: SG1 A link keeps its meaning
- **WHEN** a reader opens `/?q=%20Disk%25_%20&from=2026-12-30T14%3A10%3A00%2B01%3A00&sort=sev` and chooses Open only
- **THEN** the original stays untouched until the choice. The console writes `/incidents?st=open&q=Disk%25_&from=2026-12-30T13%3A10%3A00Z`. Back restores the original once and Forward restores the choice. Neither rewrites the address
- **AND** a literal plus needs %2B. A repeated bound, blank trimmed q, 129 characters or an unknown criterion alongside a bad time rejects the whole link under IQ6. An otherwise valid link with bad bounds, including an empty bound, gets field correction instead

#### Scenario: SG1-G Grouped links and bad choices
- **WHEN** a signed-out reader follows `/?group=team&q=full`, signs in, chooses newest, visits Alerts and returns, then uses Back, Forward and reload
- **THEN** keep the received spelling until the choice. Write `/incidents?sort=new&q=full&group=team` once. Preserve all applied criteria across navigation. Accept `group=none` as ungrouped but omit it on new writes. Not grouped removes only grouping
- **AND** `group`, `group=`, `group=other` and `group=rule&%67roup=owner` use IQ6 even alongside bad times. Switching between SG14 and IQ6 focuses the new error. Show all incidents drops all criteria and drafts and focuses Status or Filters

#### Scenario: NF1 Share exact identities
- **WHEN** a signed-out reader follows `/?team=key%3Astorage&group=rule&owner=free` and chooses Open only after confirmation
- **THEN** write `/incidents?st=open&group=rule&team=key%3Astorage&owner=free` once. Accept `team=mine` for actual memberships, `team=none` for no assignment, and `team=key%3Amine` or `team=key%3Anone` for those real keys. Preserve every key character after `key:` including spaces, case, colon and encoded plus
- **AND** accept `owner=free`, `owner=me` or a lowercase hyphenated person UUID, `source` as a lowercase hyphenated UUID and `rule` as an opening ID. Apply NF2 syntax. A repeated decoded name, empty key, raw untagged team key other than mine or none, malformed UUID or invalid rule uses IQ6 even alongside bad times. Valid unknown values stay set. Never include a prefix or resolved label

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

### Requirement: Group the selected open rows without changing the cut

The console SHALL partition only returned open matches by exact assigned team key, opening rule ID or displayed owner. Put groups in order of first appearance and keep global rank within each. Keep missing assignments distinct from real values. The server SHALL keep IQ3 and IQ4 order and membership. No group, including an unassigned group, gets priority at the cut.

#### Scenario: SG5 One assignment per incident
- **WHEN** global open rank gives teams B, A, B and unassigned, two teams share a name, and a member appears under two incidents
- **THEN** show both B rows together, then A, then No team. A rename does not change identity. Each incident appears once. Group across namespaces by the original rule ID even after removal. Group owners by exact displayed value, including removed people. Null owner means Not acknowledged
- **AND** with the search full, show Storage 1042 and 1040, Network 1041, then resolved 1038. Without text include unassigned 1039 and resolved 1037. Resolved and closed rows stay flat by latest visible change, even when an owner or rule matches an open group

#### Scenario: SG6 Groups across the cut
- **WHEN** 498 Storage, four Network and one Support open matches rank in that order ahead of twelve ended matches, then the last five open matches all belong to Network
- **THEN** both windows contain the same first 500 IDs as their ungrouped queries. The first includes two of four Network matches and no Support label. The second includes two of five Network matches. Both omit three open and twelve ended
- **AND** with 499 open matches and three ended, one ended row fits. With exactly 500 open and no ended matches nothing is missing. With 501 open matches on one team, every returned open row has the full count of 501. Changing the open order can change membership only as IQ3 permits

### Requirement: Match exact choices before ranking

The server SHALL intersect at most one value of each kind with all existing restrictions over readable crossed incidents in the default tenant. Compare exact identities before both match totals, group counts, rank and limit. Keep each incident once. Omission means unrestricted. A valid but inaccessible or unknown value matches nothing.

#### Scenario: NF2 Validate decoded requests
- **WHEN** an admitted reader supplies invalid fields on snapshot or feed even with both slots full
- **THEN** after SG9 validation reject the first bad team, owner, rule or source in that order with typed HTTP 400 `invalid_team`, `invalid_owner`, `invalid_rule` or `invalid_source` before list work. Never echo input. Team keys are nonblank, at most 128 Unicode scalars, without C0, DEL or C1. Rule IDs start with an ASCII alphanumeric and continue with up to 63 ASCII alphanumerics, dots, underscores or hyphens. Apply NF1 forms on both calls. Wrong types fail decoding without business data

#### Scenario: NF3 Assignments and shortcuts
- **WHEN** an admin belongs only to Storage, an operator belongs to Network and an incident has no team
- **THEN** mine follows each caller's memberships only, never unassigned rows. None matches only a null team on a readable incident, never a team named No team or keyed none. With No team and Not acknowledged, opening time, text and grouping still restrict and arrange only those readable matches. A specific key follows assignment despite a rename, namesake or alert team. Me compares the caller's own person reference. Free means null only. A removed person's UUID still matches their resolved acknowledgement. A bare machine UUID, malformed or unresolved reference cannot match a person or Free. A shared shortcut means the recipient's own rights

#### Scenario: NF4 Rule and member identity
- **WHEN** a removed opening rule has a longer namesake and a shared namespace contains alerts from two monitors, including several past placements on one, one missing record and an unrelated summary hit
- **THEN** match only the exact original rule and any available member of that source, even departed, never a namespace, label or peer. A removed monitor still matches its UUID. A summary on a different member can satisfy text. Match once without changing the text reason. A missing record contributes no source

#### Scenario: NF5 Both paths and the cut
- **WHEN** all four restrictions combine with status, severity, bounds, order and grouping, with and without text, including 501 matching opens on one team behind higher nonmatches
- **THEN** IQ1 to IQ4 and SG6 apply to the intersection. Return 500 of 501, count 501 for the group and omit one. With 499 open and two ended matches include only the first ended. Ended only returns both in the fixed order. Scope totals and threshold numbers never shrink with a restriction

### Requirement: Look up names without downloading a directory

`incidentConsole.choices` SHALL accept a kind and a literal prefix. Return the first 50 eligible identities and whether another exists. Match the start of the displayed name after database lowercasing, or of the key for a team and the ID for a source. An empty prefix matches all. Put an exact key or ID first, then order by folded name and exact ID in byte order. Do not apply current list criteria or the 500 cut.

#### Scenario: NF6 Beyond the first fifty
- **WHEN** a fixture has 2,000 teams, 20,000 people, 51 eligible Support namesakes, duplicate placements and prefixes including `%`, `_`, `!`, leading spaces and different case
- **THEN** only eligible distinct names participate. Empty gives the first 50. Support gives 50 names and says that more exist. support-51 then gives that one team first. Exactly 50 says nothing more exists. The last eligible person can be reached by email, a named or unnamed source by UUID and a rule by its exact ID. Prefer exact spelling before folded ties so keys differing only in case remain reachable

#### Scenario: NF7 Bound the request
- **WHEN** a viewer requests a prefix containing a control or more than 254 scalars
- **THEN** reject before a read slot with a typed HTTP 400 `invalid_choices`, no echo or partial result. Accept zero and 254 valid scalars. Unknown kinds and wrong types fail decoding without data
