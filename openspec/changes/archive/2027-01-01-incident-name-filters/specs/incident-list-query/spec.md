## MODIFIED Requirements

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

## ADDED Requirements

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
