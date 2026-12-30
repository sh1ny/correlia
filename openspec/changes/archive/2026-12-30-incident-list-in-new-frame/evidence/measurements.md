# Measurements

Measured on 2026-12-29 on the preview page in headless Chrome 159. Timings are local and informative only.

## Contrast

Text needs 4.5:1 and lines need 3:1. Hover is the row under the pointer. Held is an open row and the bar for held changes. No value is below its limit.

| Text or line | Ground | Needed | Light | Dark |
|---|---|---|---|---|
| ink | surface | 4.5 | 15.76 | 13.98 |
| muted | surface | 4.5 | 6.67 | 7.88 |
| link | surface | 4.5 | 6.93 | 8.92 |
| sev critical | surface | 4.5 | 7.12 | 7.56 |
| sev error | surface | 4.5 | 6.13 | 8.47 |
| sev warning | surface | 4.5 | 6.71 | 9.66 |
| sev info | surface | 4.5 | 6.99 | 8.58 |
| sev unknown | surface | 4.5 | 6.16 | 8.29 |
| ink | panel | 4.5 | 14.86 | 12.60 |
| muted | panel | 4.5 | 6.29 | 7.11 |
| link | panel | 4.5 | 6.53 | 8.05 |
| sev critical | panel | 4.5 | 6.72 | 6.81 |
| sev error | panel | 4.5 | 5.78 | 7.64 |
| sev warning | panel | 4.5 | 6.33 | 8.71 |
| sev info | panel | 4.5 | 6.59 | 7.73 |
| sev unknown | panel | 4.5 | 5.80 | 7.48 |
| ink | hover | 4.5 | 13.74 | 11.37 |
| muted | hover | 4.5 | 5.82 | 6.42 |
| link | hover | 4.5 | 6.04 | 7.26 |
| sev critical | hover | 4.5 | 6.21 | 6.15 |
| sev error | hover | 4.5 | 5.35 | 6.89 |
| sev warning | hover | 4.5 | 5.85 | 7.86 |
| sev info | hover | 4.5 | 6.10 | 6.98 |
| sev unknown | hover | 4.5 | 5.37 | 6.75 |
| ink | held | 4.5 | 13.06 | 9.51 |
| muted | held | 4.5 | 5.53 | 5.36 |
| link | held | 4.5 | 5.74 | 6.07 |
| sev critical | held | 4.5 | 5.90 | 5.14 |
| sev error | held | 4.5 | 5.08 | 5.76 |
| sev warning | held | 4.5 | 5.56 | 6.57 |
| sev info | held | 4.5 | 5.79 | 5.83 |
| sev unknown | held | 4.5 | 5.10 | 5.64 |
| shellInk | shell | 4.5 | 11.46 | 13.61 |
| shellMuted | shell | 4.5 | 7.38 | 7.94 |
| shellInk | shellActive | 4.5 | 8.09 | 9.42 |
| shellMuted | shellActive | 4.5 | 5.21 | 5.50 |
| actionInk | action | 4.5 | 6.93 | 8.58 |
| actionInk | actionHover | 4.5 | 9.23 | 10.31 |
| white | criticalFill | 4.5 | 7.12 | 5.55 |
| warnInk | warnGround | 4.5 | 9.91 | 9.83 |
| badInk | badGround | 4.5 | 8.98 | 9.80 |
| action | surface | 3 | 6.93 | 8.92 |
| action | panel | 3 | 6.53 | 8.05 |
| action | hover | 3 | 6.04 | 7.26 |
| action | held | 3 | 5.74 | 6.07 |
| shellInk | shell | 3 | 11.46 | 13.61 |
| shellInk | shellActive | 3 | 8.09 | 9.42 |
| lineStrong | surface | 3 | 3.36 | 4.27 |
| lineStrong | panel | 3 | 3.17 | 3.85 |

The focus ring uses the action colour on the list and the light ink on the navigation. It is 2 px wide.

## Width, clipping and targets

The run covered 168 views: 21 window widths from 320 to 1440 px, four states, and text at 100% and 200%. It checked 2,215 controls. No page scrolled sideways, and no control reached outside the window.

In lists below 700 px every target is at least 44 px high. The sample had no "Moved to" and no "Also in" links. The first pre-ship review found that these two were only as high as their text. Since that fix they are 44 px high too, and widget tests tap both edges of each. Two readings below that are not targets of their own: rows cut by the lower window edge, and the text part of the filter, whose box is 44 px high. From 700 px the desktop sizes apply, as on `main`.

Widget tests check the 2 px ring and the shared baselines of the one-line rows.

## Requests and subscriptions

Each list reads one snapshot and opens one subscription. Both counts stay at one after moving between the lists and after resizing across the menu width. Widget tests in `console_shell_test.dart` check this.

## Page switch

Changing the list took 82 ms in the median and 124 ms at most, measured until the new page was painted.
