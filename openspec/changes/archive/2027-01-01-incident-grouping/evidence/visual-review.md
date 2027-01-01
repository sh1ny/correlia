# Visual review

I compared the built console with the approved drawings on 2027-01-01, in headless Chromium 161. A preview page supplied the incidents, people and teams of the drawings. No server or real data was involved. The pictures stay outside the repository.

## Files

| Path | SHA-256 |
|---|---|
| Drawing, `/mnt/f/Dev/study/correlia-search-grouping/shots.sha256` | `ab254833192865642ec3c83d0eb5415d0962fb0d587a784a764523b96f0270ba` |
| Added states, `/mnt/f/Dev/study/correlia-incident-grouping/shots.sha256` | `ee06962be91782655e4a1e8fe81afad632b6e21eee8f0943dca873de4cb819ae` |
| Pairs, `/mnt/f/Dev/study/correlia-incident-grouping-build/pictures.sha256` | `4ab75e544499e59865ba665c1f97eab10949a20b36353d66809db89b54812d4b` |
| Overview, `/mnt/f/Dev/study/correlia-incident-grouping-build/overview.png` | `c26f85e044782082ce2e29a29674fdadb01d5c25eaf046cf04ce00b152a1e465` |
| List of differences, `/mnt/f/Dev/study/correlia-incident-grouping-build/differences.md` | `5522760f346965c775ff0916cbe4c7665164b9fe660e570f654501aa2781fa16` |

Every picture of both drawings matches its hash, and so do the files that `design.md` pins. No drawing changed.

## Pairs

`drawing-and-build` holds the 259 pairs that `design.md` names: 212 of the first drawing and 47 added ones. The owner approved the added pictures on 2026-12-31 with "As drawn". States 3 and 6 are for reference and have no pair. In each pair the window size and the sample data are the same, drawing left and build right. Each picture has the size of its drawn window. The pairs cover both themes, widths from 320 to 1440 px, short windows, 200% text and both ends of the long lists.

## Alignment

I compared every pair in small blocks and looked at the overview and at the pairs with the largest deviations at full size, font weight and size included. Headings, counts, controls, rows, held rows and the last line sit where the drawing has them. What remains is listed below.

## Contrast

The change adds no colour. Text needs 4.5:1. Lines, icons and focus rings need 3:1.

| Text or line | Ground | Needed | Light | Dark |
|---|---|---|---:|---:|
| ink (name of the group, person icon) | panel | 4.5 | 14.86 | 12.60 |
| muted (count, key) | panel | 4.5 | 6.29 | 7.11 |
| ink (menu, control) | surface | 4.5 | 15.76 | 13.98 |
| muted (explanation in the menu) | surface | 4.5 | 6.67 | 7.88 |
| lineStrong (border of a control) | surface | 3 | 3.36 | 4.27 |
| link (focus ring) | surface | 3 | 6.93 | 8.92 |

The line under a heading only decorates. The ground of the heading and its text separate the groups.

## Keyboard, focus and speech

A heading takes no focus. The focus ring is 2 px wide and goes around the row, also directly under a heading. `browser.md` has the Tab order, the keys and the many-headings check. A heading speaks as "Team Storage, 2 open", and a row starts with "Group team Storage." before its number. Widget tests check these texts, the key of a team with a doubled name, the fold at 200% text and the size of the targets on a phone. The pairs show the short windows. The change adds no motion. No screen reader was run.

## Differences

`differences.md`, beside the pictures, describes each one. Four are new:

1. On a phone, a long owner name in a row ends in dots. The drawing breaks it over two lines. "Person removed" stands under the name instead of under the icon, on a computer too.
2. Wide rows with "Person removed" are about 2 px less high.
3. A long owner name in a heading breaks after a hyphen, not before "@" or a dot.
4. The role is called "Admin". The drawing says "Administrator".

Differences 1, 2 and 4 already exist on `main`.

The owner was asked on 2027-01-01: "May the four small differences from the drawing stay in grouping?" The answer was: "Accept all four". It covers these four only.

The owner had already accepted these for the console, and they appear here too: some lines break at another word, a long text shows its end while someone edits it, text at 200% enlarges only the text, letters are finer, some rows are up to 1 px higher, and after a broken link the focus goes to Status or Filters.
