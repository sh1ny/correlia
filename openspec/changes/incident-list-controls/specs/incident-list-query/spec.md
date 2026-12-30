## Purpose

Let readers find and share a subset of the incidents they may read, including matches outside the ordinary first 500.

## ADDED Requirements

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

At `/incidents` and its `/` alias the console SHALL accept only `st=all|open|ended`, `severity=critical|error|warning` and `sort=sev|new|chg`. Omission means all, any severity and severity order respectively. Emit `/incidents` with nondefaults in that key order. Accept each name at most once after URL decoding. Reject the entire query for malformed syntax, an empty term or value, an unknown name or an unknown value. Never silently drop a criterion.

#### Scenario: IQ5 Canonical address
- **WHEN** the reader opens `/?sort=new&severity=error&st=open`, `/incidents?sort=sev&st=all`, or a bare list path
- **THEN** the first represents `/incidents?st=open&severity=error&sort=new` and the others represent `/incidents`, without a new history step for normalization
- **AND** `sort=chg` means latest visible change and `st=ended&sort=new` retains the open order for a later return to all

#### Scenario: IQ6 No partial parse
- **WHEN** a link includes `st`, `st=`, `st=Open`, `st=open&st=open`, `st=open&%73t=ended`, `severity=any`, `sort=`, `sort=chg&&st=open`, `st=%ZZ`, `st=open&team=storage` or `q=text`
- **THEN** no incident read starts for it. No controls, previous results, incident badge or reflected input appear. The address remains available to correct. Focus "This link does not work" and offer "Show all incidents" to open the default list
