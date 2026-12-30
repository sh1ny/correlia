# Measurements

Measured on 2026-12-30.

## SQL statements per read

Counted in a database test on the branch, then again with the three reader files of `main` at `24797274`. The fixture had 60 alerts in one incident. Transaction limits are not counted.

| Read | `main` | Branch, no source | Branch, 64 named sources |
|---|---|---|---|
| Alerts snapshot | 4 | 4 | 4 |
| Alerts feed, 61 changes | 5 | 5 | 5 |
| Alerts feed, no changes | 5 | 5 | 5 |
| Incident snapshot | 6 | 6 | 6 |
| Incident feed, with changes | 8 | 8 | 8 |
| Incident feed, no changes | 8 | 8 | 8 |
| Member page | 6 | 6 | 6 |
| Member refresh | 5 | 5 | 5 |

The change adds no statement, so no timing comparison was needed.

## Contrast

The change adds no colour. A name uses the ink colour and an ID the muted colour. Text needs 4.5:1. The focus ring and controls need 3:1 and use the action colour.

| Colour | Ground | Light | Dark |
|---|---|---|---|
| Name | list | 15.76 | 13.98 |
| Name | open incident | 14.86 | 12.60 |
| Name | row under the pointer | 13.74 | 11.37 |
| Name | open row | 13.06 | 9.51 |
| ID | list | 6.67 | 7.88 |
| ID | open incident | 6.29 | 7.11 |
| ID | row under the pointer | 5.82 | 6.42 |
| ID | open row | 5.53 | 5.36 |
| Show full, focus ring | list | 6.93 | 8.92 |
| Show full, focus ring | open incident | 6.53 | 8.05 |

These values come from the measurements of `incident-list-in-new-frame`. The colours have not changed since.

## Width, clipping and targets

The run covered 280 views: 20 window widths from 320 to 1440 px, seven states with every kind of source, and text at 100% and 200%. It checked 2,914 controls and every text. No page scrolled sideways, and nothing reached outside the window. No page reported an error.

In windows below 700 px each control is at least 44 px high. The run read less for three texts whose tap area is larger. The filter has a box of 44 px. "Also in" and "Moved to" are 44 px high, and widget tests tap both edges of each.

## Alignment

Widget tests check the baselines of the one-line rows and that the first visible row stays in place when a name changes its height. The pairs in `visual-review.md` show the rest.
