# Spec Delta

## ADDED Requirements

### Requirement: Show who acted in incident rows and details

The console SHALL show the person's current email wherever the incident already names that actor. It SHALL distinguish a removed person, retain machine names and unmatched references, and never invent an actor. A shortened owner label SHALL remain available in full in the accessible row name and expanded facts. Existing status precedence and incident links SHALL remain intact.

#### Scenario: AE8 A long address owns an incident
- **WHEN** a reader opens an acknowledged incident with a long email on desktop or phone
- **THEN** the row identifies the owner and the accessible name and expanded Acknowledged by fact include the complete address and retain the recorded acknowledgement time where already shown

#### Scenario: AE9 The incident ended by hand
- **WHEN** the reader expands a manual close and the source of a merge
- **THEN** Status names the closer and merger respectively by email, independently of ownership, and still identifies the merge target and known times

#### Scenario: AE10 A split changes state
- **WHEN** a reader expands an open split child and then sees it end
- **THEN** its open Status names the splitter by email and identifies the origin, but the ended explanation takes precedence and Related does not acquire an actor

#### Scenario: AE11 The owner changes while reading
- **WHEN** another operator takes over and is then removed while an incident remains expanded
- **THEN** the row, accessible name and details follow the new owner and then indicate removal on the next successful current read, even at the same incident version with no new activity
- **AND** sign-out clears the labels with the lists

#### Scenario: AE12 Not every reference is an email
- **WHEN** an incident shows a former machine, an unmatched ID or no recorded actor
- **THEN** the console keeps the machine name or unmatched ID readable, keeps existing unowned and missing-history wording and never substitutes the reader's identity

#### Scenario: AE13 The reader compares the screens
- **WHEN** the owner compares the changed states with the approved drawings at matching desktop and phone sizes in light and dark themes
- **THEN** layout, placement, spacing, sizes, colors, type, icons, marks, elements and wording match except for font rasterization and differences the owner accepts individually
