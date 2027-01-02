# Visual review

I compared the built console with the approved drawing on 2027-01-02, in headless Chromium 161. A preview page supplied the incidents, people, teams and views of the drawing. No server or real data was involved. The pictures stay outside the repository.

## Files

| Path | SHA-256 |
|---|---|
| Drawing, `/mnt/f/Dev/study/correlia-personal-views/shots.sha256` | `580357297c2be60ad3ef9db9b5d14ac65ea4bdf4388242a6dd927f1e003487a3` |
| Pairs, `/mnt/f/Dev/study/correlia-personal-views-build/pictures.sha256` | `63c798586e0bd00c12f09bb5fc964ac46d059bf7689e563601058aa2fd7a3dc1` |
| Overview, `/mnt/f/Dev/study/correlia-personal-views-build/overview.png` | `2408c69214aa926a1d82a8b59e261b29251c49481bf3f7e560f705d8bd103fc3` |
| List of differences, `/mnt/f/Dev/study/correlia-personal-views-build/differences.md` | `faf4358c8406d59a3f8afffaa62c911fc9581529acaae4b38b272761c8a3f4e1` |

Every file that `design.md` pins matches its hash. No drawing changed.

## Pairs

`drawing-and-build` holds the 54 pairs that `design.md` names, drawing left and build right. In each pair the window size, the theme, the text size, the scroll position and the sample data are the same. Each half has the size of its window, and nothing is stretched. The pairs cover widths from 320 to 1440 px, 200% text at 1440, 844, 390 and 320 px, dark for four states at two widths, and low windows of 568, 420 and 390 px. Four pairs show the scrolled end of a low box.

## Alignment

I looked at all pairs. At readable size I looked at those with 200% text, the scrolled ends, the long name, the removal list, the unreadable view and the failed list, font weight and size included. In 28 pairs a comparison by small squares finds none or at most three that differ. The view button, "Save as view", the boxes, rows, ticks, notes and buttons sit where the drawing has them.

The views add no line to the controls. The sample list has at most six incidents, and its visible rows match the drawing in every pair. The drawing keeps the row counts that `design.md` gives for the name filters, so the build does too.

## Contrast

The change adds no colour. Text needs 4.5:1, lines and rings need 3:1. The colours for text, lines and rings are those measured for the name filters, and the lowest text there has 5.36:1. Two fills are new in this place:

| Text | Ground | Light | Dark |
|---|---|---:|---:|
| Remove view | red fill | 7.12 | 5.55 |
| Save view | action fill | 6.93 | 8.58 |

## Focus

The ring shows around the chosen row, the field and the buttons as drawn, with its gap outside the buttons. In a low window Tab scrolls the last button into view with its whole ring. `browser.md` has the keys and the Tab order.

## Differences

`differences.md`, beside the pictures, uses the same numbers as `overview.png`. One is new:

1. A word in a view name that is longer than a whole line starts right after the word before. The drawing starts it on a new line. The box is then one line shorter, and the whole name stays readable.

The owner was asked on 2027-01-02: "Correlia personal views: very long words in a view name break one line earlier than drawn. Keep it?" The answer was: "Keep it".

The owner had already accepted these for the console, and they appear here too: text at 200% enlarges only the text, a narrow search field shows "Search incidents", letters are finer, and some lines break at another word.

## Limits

The build was captured again after the code review. All 54 pictures came out byte for byte the same.

No screen reader and no real phone was used. `measurements.md` has the final size.
