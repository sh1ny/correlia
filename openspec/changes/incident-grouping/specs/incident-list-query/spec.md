## MODIFIED Requirements

### Requirement: Share the incident criteria without widening them

At `/incidents` and `/` the console SHALL accept only `st=all|open|ended`, `severity=critical|error|warning`, `sort=sev|new|chg`, `q`, `from`, `until` and `group=none|team|rule|owner`. Defaults: all, any severity, severity order, no text, bounds or grouping. Keep entry and history URIs. Choices and valid list links write `/incidents` with nondefaults in that order. Reject decoding errors, duplicate decoded names and unknown or empty terms. Bad bounds alone use SG14. Never widen.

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

## ADDED Requirements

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
