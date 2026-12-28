# Spec Delta

## ADDED Requirements

### Requirement: An alert stores the final applicable team label

For each applied or repaired observation the alert writer SHALL replace the stored key with the final enriched `team` string, or null for absence or embedded NUL. Keep unknown strings exactly. No other outcome SHALL change the key. A change of key alone SHALL NOT change identity, displayed state, version or activity.

#### Scenario: AS11 Insert and recovery
- **WHEN** an accepted patch overwrites the source team on the first firing or the first resolution, including with no correlation rules
- **THEN** the sole inserted alert carries the final value, its severity remains the source severity and the event retains the enriched labels and origins

#### Scenario: AS12 Replace and clear
- **WHEN** successive winning observations of one fingerprint change only its team, omit it, resolve under a different key and refire with an unknown key
- **THEN** the stored key changes, clears, changes and changes again, without an extra version or activity entry for assignment

#### Scenario: AS13 Losing evidence
- **WHEN** stale, duplicate, late, future-dated, soft or informational input carries a different team, including a duplicate that advances freshness
- **THEN** the stored key does not change and ineligible evidence cannot create an assigned alert

#### Scenario: AS14 Reconciliation
- **WHEN** sync confirms an alert under another label, silently tombstones an unknown recovered object, then repairs a missed firing or recovery
- **THEN** confirmation preserves the key, the new silent tombstone has null, and only the applied firing or repair takes its final label

#### Scenario: AS15 Exact text
- **WHEN** winning labels include empty text, spaces, different Unicode forms, punctuation, a literal backslash followed by u0000, an actual NUL and 1024 Unicode scalars
- **THEN** all except the NUL case round-trip exactly, NUL clears the key without altering the event and no value is trimmed, truncated or matched by prefix

#### Scenario: AS16 Bad label input
- **WHEN** a canonical label value is a number or has 1025 scalars, or an enrichment action cannot apply its patch
- **THEN** the invalid canonical input cannot change state, and a rejected patch contributes nothing to the key taken from an otherwise valid winning event

#### Scenario: AS17 Ordered fold
- **WHEN** one batch lists multiple observations of a fingerprint out of order with a trailing duplicate, or a concurrent writer changes the forecast
- **THEN** the committed row carries the last applied or repaired label in locked order, including an explicit clear, with no losing forecast leaking into it

## MODIFIED Requirements

### Requirement: Applied observations update state in place

An applied observation SHALL set the alert's status, severity and display fields to the observation's values and advance its fence. When status, severity or a display field changes, the version SHALL increase by exactly one. An applied observation that changes none of them SHALL advance the fence and `last_observed_at` and refresh the team key without activity. A silent reconcile confirm follows "Reconcile observations confirm or repair" and leaves display fields unchanged.

#### Scenario: ID-7c severity changes in place
- **WHEN** a source excludes severity from identity and a newer firing observation of the same alert changes severity from warning to critical
- **THEN** one alert exists, its severity is critical and its version increased by one

#### Scenario: ID-7b severity-labelled alerts are separate
- **WHEN** warning and critical observations of one condition fire under default identity, and then the critical one resolves
- **THEN** two alerts exist; the critical one is resolved and the warning one stays firing with its version unchanged

#### Scenario: Newer repeat with no visible change
- **WHEN** a newer firing observation arrives with the same status, severity and display fields as the alert
- **THEN** the fence advances, the version is unchanged and no activity entry is written
