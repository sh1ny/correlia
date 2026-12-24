# Spec Delta

## ADDED Requirements

### Requirement: Show who acted in incident rows and details

The console SHALL show the person's current email wherever the incident already names that actor. It SHALL use only the corresponding removal flag to add `Person removed` beneath the row address and ` (since removed from Correlia)` immediately after the full address in the accessible name, expanded Acknowledged by and Status. It SHALL preserve incident links, times and counts.

#### Scenario: AE8 A long address owns an incident
- **WHEN** a reader sees long addresses on desktop or phone
- **THEN** the row keeps its one-line end ellipsis at normal scale even when two addresses look alike, and enlarged text wraps
- **AND** a removed owner's second line can wrap and stays visible, with the existing person icon aligned to the address where present
- **AND** opening the row reveals the full address, for example `marta.kowalska@example.test at 14:21:08` or `piotr.lindqvist@example.test (since removed from Correlia) at 12:47:30`
- **AND** the row name uses the full address once, never the cut text or second line: `Incident 1047, Open. Severity critical. 4 of 4 firing. Rule service-latency, service = checkout-api, env = prod. Acknowledged by marta.kowalska@example.test. Opened 14:19, last change 14:30.`
- **AND** for a removed owner the corresponding phrase is `Acknowledged by piotr.lindqvist@example.test (since removed from Correlia).`

#### Scenario: AE9 The incident ended by hand
- **WHEN** the reader expands a manual close and the source of a merge
- **THEN** Status identifies the closer or merger independently of ownership, as in `Closed by marta.kowalska@example.test at 13:26:04. 2 alerts were still firing. They stay here, and new alerts do not join it.` and `Merged into incident 1038 by network-operations-east@example.test at 13:44:19. The 2 alerts that were firing moved there.`
- **AND** examples after removal are `Closed by piotr.lindqvist@example.test (since removed from Correlia) at 10:48:57. No alert was firing.` and `Merged into incident 1038 by piotr.lindqvist@example.test (since removed from Correlia) at 13:44:19. The 2 alerts that were firing moved there.`

#### Scenario: AE10 A split changes state
- **WHEN** a reader expands an open split child and then sees it end
- **THEN** open Status follows `Open. Split off from incident 1038 by marta.kowalska@example.test at 14:24:50. New alerts do not join it automatically.` or `Open. Split off from incident 1038 by piotr.lindqvist@example.test (since removed from Correlia) at 14:24:50. New alerts do not join it automatically.`
- **AND** the ended explanation takes precedence and Related does not acquire an actor

#### Scenario: AE11 The owner changes while reading
- **WHEN** another operator takes over and is then removed while an incident remains expanded
- **THEN** the row, accessible name and details follow the new owner and then indicate removal on the next successful current read, even at the same incident version with no new activity
- **AND** a new second line can increase row height without reordering or closing the panel, and sign-out clears the labels with the lists

#### Scenario: AE12 Not every reference is an email
- **WHEN** an incident shows a former machine, an unmatched ID or no recorded actor
- **THEN** machine names and unmatched IDs stay readable without a removal notice, including on old replies without flags
- **AND** `Not acknowledged`, `Nobody yet`, `Nobody` and `Closed by hand at …` stay as they are, with no invented actor

#### Scenario: AE13 The reader compares the screens
- **WHEN** the owner compares the changed states with the approved drawings at matching desktop and phone sizes in light and dark themes
- **THEN** layout, placement, spacing, sizes, colors, type, icons, marks, elements and wording match except for font rasterization and differences the owner accepts individually
