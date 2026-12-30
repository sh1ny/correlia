# Measurements

Measured on 2026-12-30 and 31. All timings are local and informative only. No test checks them.

## Fit at 680 px

Before any other work I measured the longest combination of labels in Flutter's own fonts, with buttons, icons, gaps and margins. It needs 632.3 px of the 648 px available. 15.7 px are spare. The fold stays at 680 px.

## Width, clipping and targets

The built page was checked in headless Chrome at 25 window widths from 320 to 1440 px, in six states, with text at 100% and 200%. The widths include both sides of every fold. The states were a filtered list, open phone filters, the severity menu, the order menu, a limit notice and no match. That gave 277 views and 2,816 controls. The other 23 combinations do not exist, because those windows have no Filters button.

- No page scrolled sideways. No control or menu item reached outside the window. No page reported an error.
- In lists below 700 px every control in the list area is at least 44 px high. At 901 px the navigation keeps its desktop height of 34 px, and Sign out 24 px, as on `main`.

I also looked at six short windows: 420 px high at 1440 and 390 px, at 100% and 200% text, and 390 px high at 844 px. Open menus move up when there is no room below, so every item and the explanation stay inside. The page scrolls when the phone filters are taller than the window.

## Alignment

In the 333 pairs of drawing and build, the controls, status line and headings sit where the drawing has them. `visual-review.md` lists the exceptions.

## Contrast

The change adds no colour. Text needs 4.5:1 and lines need 3:1.

| Text or line | Ground | Needed | Light | Dark |
|---|---|---|---|---|
| ink | held (a set button) | 4.5 | 13.06 | 9.51 |
| ink | hover | 4.5 | 13.74 | 11.37 |
| muted | surface | 4.5 | 6.67 | 7.88 |
| link | surface | 4.5 | 6.93 | 8.92 |
| warnInk | warnGround | 4.5 | 9.91 | 9.83 |
| lineStrong (button border) | surface | 3 | 3.36 | 4.27 |
| link (set border, focus ring) | surface | 3 | 6.93 | 8.92 |
| link (set border, focus ring) | held | 3 | 5.74 | 6.07 |

## Reading the list

### Setup

6 CPUs, embedded PostgreSQL 16.13, 4 MB work memory. JIT was on, but no listed plan used it. The data followed the design: 25,000 incidents, 120,000 alerts, 100,000 activities, 100,196 placements and 100,045 grants, all made up.

Each sample is a full HTTP call. Each case had one warm-up and 30 samples, and the cases took turns. "All rows" is an admin. "Teams" is a viewer with 50 teams. "Reads" is the number of SQL statements for one call. "SQL" is the execution time of the counts and ID statements in one `EXPLAIN ANALYZE` with the values the server binds. The design measured in another setup, so compare rows inside this table only.

### Calls

Times are milliseconds: median / 95th percentile / smallest to largest.

| Status, severity, order | All rows | Teams | Rows for Teams | Reads, all / Teams | SQL, all / Teams |
|---|---|---|---:|---|---|
| Today (no choices sent) | 33.1 / 44.5 / 27.8 to 57.4 | 30.4 / 32.9 / 27.5 to 33.6 | 500 | 6 / 6 | 11.0 / 9.9 |
| Defaults | 33.6 / 48.1 / 28.2 to 61.9 | 30.8 / 33.8 / 28.1 to 34.0 | 500 | 6 / 6 | 11.1 / 9.6 |
| Open | 33.4 / 43.7 / 28.5 to 73.8 | 30.4 / 37.0 / 28.7 to 37.3 | 500 | 6 / 6 | 11.3 / 9.5 |
| Ended | 37.0 / 49.4 / 31.2 to 87.5 | 29.2 / 33.6 / 27.2 to 34.5 | 449 | 6 / 6 | 15.3 / 9.2 |
| All, critical | 32.7 / 42.5 / 27.2 to 46.6 | 38.5 / 43.6 / 35.1 to 44.3 | 267 | 6 / 7 | 10.4 / 12.8 |
| All, error | 34.2 / 53.3 / 28.1 to 53.6 | 35.3 / 39.4 / 32.7 to 40.5 | 500 | 6 / 7 | 11.3 / 13.4 |
| All, warning | 35.0 / 58.2 / 29.8 to 94.0 | 30.6 / 33.6 / 28.1 to 37.6 | 500 | 6 / 6 | 12.0 / 9.9 |
| All, any, newest | 31.6 / 45.9 / 27.2 to 54.4 | 29.6 / 34.3 / 27.8 to 34.5 | 500 | 6 / 6 | 11.2 / 9.1 |
| All, any, latest | 41.4 / 66.9 / 35.8 to 103.4 | 30.9 / 33.9 / 28.6 to 35.3 | 500 | 6 / 6 | 22.1 / 10.6 |
| Open, error, newest | 32.8 / 51.6 / 29.1 to 75.6 | 32.8 / 35.0 / 30.3 to 35.6 | 359 | 6 / 6 | 11.3 / 8.9 |
| All, critical, latest | 34.7 / 47.0 / 29.5 to 67.3 | 39.6 / 44.0 / 35.7 to 45.5 | 267 | 6 / 7 | 12.4 / 13.0 |

The row counts for Teams equal the ones in the design. The largest rise of a median against today is 8.3 ms for all rows (latest) and 9.2 ms for Teams (critical, latest).

### Other data

| Case | All rows, median / 95th | Teams, median / 95th |
|---|---|---|
| Nothing matches, critical | 12.0 / 13.3 | 11.5 / 14.2 |
| Nothing matches, critical, latest | 11.5 / 12.7 | 10.6 / 13.5 |
| Long history, today | 31.9 / 33.8 | 29.7 / 34.2 |
| Long history, defaults | 32.0 / 35.3 | 30.6 / 34.4 |
| Long history, ended | 35.9 / 38.4 | 29.6 / 32.2 |
| Long history, latest | 40.3 / 43.7 | 30.8 / 34.9 |
| Long history, critical, latest | 33.7 / 36.2 | 40.8 / 49.0 |

Long history adds 400,000 activities on 50 incidents. When nothing matches, the server needs no statement for IDs or rows. A viewer without a team saw 225 rows: today 36.1 / 40.4, critical (45 rows) 31.6 / 38.5, latest 36.1 / 41.5.

### Several readers at once

The server runs two list reads at a time and answers "busy" to the rest, as before. 20 rounds each:

| Readers at once | Answered | Median / 95th | Busy | Busy after |
|---:|---:|---|---:|---:|
| 1 | 20 | 39.3 | 0 | |
| 2 | 40 | 41.0 / 50.8 | 0 | |
| 3 | 40 | 37.5 / 51.2 | 20 | 5.8 |
| 5 | 40 | 43.8 / 54.1 | 60 | 10.4 |
| 10 | 40 | 45.2 / 64.0 | 160 | 18.1 |

Consoles that spread their reads over 10 seconds, two reads each, were never busy: 25 consoles took 31.1 / 38.4 and 100 consoles took 31.1 / 39.2. No run had any other error.

### Plans

- The counts are always one sequential scan of the incidents, 962 buffers. Teams adds an index-only scan of the team grants.
- Open IDs by severity or newest are a sort on top of a sequential scan.
- Latest and the ended IDs also look up the newest visible activity of each incident in the existing index `activity_incident_console_visible_idx`. This is the 8 ms above. It read 46,419 buffers for latest and 23,691 for ended.
- For Teams with critical, the statement that loads the rows took 13.6 ms for 267 rows, against about 5 ms for 500. PostgreSQL chose hash joins there, one of them over every person. The statement itself is unchanged.
- Without choices the server sends the statements of `main`, apart from table aliases, and it skips the read of open rows when there are none.

Nothing here calls for a new index or a database step.

### Cleanup

The test dropped its database. The temporary code for `EXPLAIN` is removed and was never committed.
