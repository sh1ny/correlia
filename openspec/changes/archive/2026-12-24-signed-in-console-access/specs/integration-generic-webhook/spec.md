# Spec Delta

## MODIFIED Requirements

### Requirement: Mapping preview

A read-only method for operators and admins under the console access policy SHALL map a sample (1 MiB, 100 alerts) with the active or a draft
mapping and return events and decode failures, labelled as computed with preview metadata, and diagnostics ordered
by alert (body first), path bytes, code: at most 100 entries and 64 KiB, kept bounded while collected, with an
overflow count. It writes nothing and gives no row-budget estimate.

#### Scenario: Preview with a draft mapping
- **WHEN** the method is called in development mode from loopback with a sample of two alerts and a draft mapping
- **THEN** it returns two events with their fingerprints and event ids, the unmapped field paths, and no raw row, event, output intent or snapshot is created

#### Scenario: Preview of a sample with several errors
- **WHEN** a sample holds one valid alert and two alerts each with a different field error
- **THEN** the result holds the valid alert's event, both field errors with their pointers, and states that the row would fail

#### Scenario: Preview reaches the serialized decode budget
- **WHEN** preview builds alerts until their serialized bytes would exceed 16 MiB
- **THEN** it keeps the successfully decoded prefix, reports the body-level `decode_bound` diagnostic and indicates that the row would fail; delivery commits no events

#### Scenario: Diagnostics over the cap
- **WHEN** a sample's unmapped keys hold control characters, so 60 diagnostics serialize to more than 64 KiB
- **THEN** the result holds the diagnostics that fit, ordered by alert then path bytes, and an overflow count of the rest

#### Scenario: Several errors in one alert
- **WHEN** one alert has an unlisted status value and an identity value that is a number
- **THEN** both field errors are returned for that alert, ordered by their path bytes

#### Scenario: Dense unmapped subtree
- **WHEN** one alert of a sample holds 200000 unmapped scalar leaves and a body-level field sits beside the `items` array
- **THEN** the result lists the body-level field first, then the first 99 alert paths in order, with an overflow count of 199901, and the collector never holds more than 100 entries

#### Scenario: Results computed with preview metadata
- **WHEN** a sample whose one event serializes exactly at the per-event byte limit under the preview's own metadata is previewed, and the same sample and mapping are decoded in production twice, once with receipt metadata a few bytes shorter and once a few bytes longer
- **THEN** the preview result matches a decode under its stated metadata and is labelled as computed with preview metadata, it carries no row-budget estimate, the shorter production context accepts the event and the longer one fails with `event_too_large`

#### Scenario: Preview of an invalid draft
- **WHEN** the draft mapping declares no source time pointer
- **THEN** the method returns the same validation error activation would, and no event

#### Scenario: Preview outside the console access policy
- **WHEN** the method is called from a client the console access policy does not admit
- **THEN** the call is refused and no sample is decoded

#### Scenario: AC9 Preview is not ingestion
- **WHEN** a viewer or a caller with only a source credential submits an invalid sample or draft
- **THEN** the call refuses access without reporting sample or mapping errors
