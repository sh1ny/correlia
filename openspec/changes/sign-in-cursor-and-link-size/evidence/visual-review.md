# Picture comparison: incident links and source ID

Captured on 2026-12-25 in headless Chromium 161. The owner accepted all eleven differences on 2026-12-25 (item 657).

Left is `main` at `8f8eba97`. Right is this build with the console source of the commit that adds this file. Both are release builds of the real incident screen, at the same width, with the same made-up incidents served from memory. No database or server was involved.

The pictures stay outside Git in `/mnt/f/Dev/study/correlia-cursor-links-pairs/`: nine files in `pairs/`, `overview.png` for a phone and `differences.md`.

## Differences

"Links" means the incident numbers in Status, Related, Also in, Moved to and To. "Source ID" means the ID at the end of the first sentence. Sizes are logical pixels, main → build.

| # | Difference | Where | Reason |
|---|---|---|---|
| 1 | Links are as big as the sentence around them. On main they grew twice | every width, enlarged text | The fix |
| 2 | The source ID is as big as its sentence. On main it grew twice | every width, enlarged text | The fix |
| 3 | The whole source ID is visible. Main cuts off its last characters | 390 at 200% | Follows from 2 |
| 4 | Lines break at other words, and some sentences take fewer lines. "Incident 1049" no longer splits over two lines, and "1045, 1049" fits on one | mostly 390 and 820 | Follows from 1 and 2 |
| 5 | Lines with a link or the source ID are lower, and everything below moves up. The list ends 65 px higher at 390 and 820 with 130%, 56 at 1440 with 130%, 919 at 390 with 200% and 402 at 820 with 200% | enlarged text | Follows from 1, 2 and 4 |
| 6 | The tap area of each link is smaller. At 130% "Incident 1049" goes from 164×34 to 126×26 and "1049" from 64×34 to 49×26. At 200% they go from 387×80 to 194×40 and from 152×80 to 76×40 | enlarged text | Follows from 1. The owner chose no padding (item 657) |
| 7 | The number in "Moved to 1051" goes from 15 to 14 px, like the words beside it. The tap area goes from 38×20 to 35×19 and everything below moves up 1 px | normal text, below 700 px | The fix. Named in item 657 |
| 8 | The number in "To 1051" goes from 15 to 14 px in the same way | normal text, 700 to 1000 px | The fix. Named in item 657 |

Colours, underlines, weights, fonts, wording and order are the same. At normal text size nothing changes above 1000 px.

At 200% no link box reaches 44 px in height any more: 80 became 40, or 38 for Moved to and To. At 390 "Incident 1049" was 160 high because it wrapped. A line with a single link is itself a tap area in the phone layout. At 200% those lines are now under 44 px too when they fit on one line, which is the case for Also in, Moved to, and Related at 820.

## Sizes without a picture

Text sizes, boxes and paragraph heights were also measured at 390, 699, 700, 820, 1000, 1001 and 1440 with 100, 130 and 200% text, on main and on the build. The texts and their order are the same everywhere, and only the differences above appear.

| Paragraph, height at 130% / 200% | 390 | 820 | 1440 |
|---|---|---|---|
| Source ID sentence | 172→156 / 560→320 | 94→78 / 240→160 | 34→26 / 200→80 |
| Status | 112→104 / 400→240 | 60→52 / 160→120 | 34→26 / 120→80 |
| Related, each | 60→52 / 240→120 | 34→26 / 120→40 | 34→26 / 80→40 |
| Also in, one link | 34→26 / 80→40 | 34→26 / 80→40 | 34→26 / 80→40 |
| Also in, two links | 34→26 / 160→40 | 34→26 / 80→40 | 34→26 / 80→40 |
| Moved to or To | 34→25 / 117→38 | 34→25 / 80→38 | 60→52 / 154→75 |

Some heights differ from the table in `design.md` because the made-up sentences are longer here. The link boxes agree.

## Against the approved drawing

`removed.html` at 820 px in the dark theme is compared with the build and with main. This change adds one thing there, the 14 px number of difference 8. Main has every difference below as well, as the main and build pair shows. They are listed so that nothing visible is left out.

9\. Shipped behaviour that the drawing leaves out:

- The first sentence of 1038 adds "except those merged in" and "and come from source" with the source ID.
- The Status sentence says until when new alerts join.
- 1038 has a Related part with incidents 1041 and 1051.
- The moved alert has a "To 1051, 14:24" line under its joined time, which makes that row taller.
- The joined time of the moved alert is as bright as the others. The drawing has it in grey.

10\. Letter shapes:

- Long addresses in the list are cut one letter earlier, and some texts are a pixel wider or narrower.

11\. Made-up data and scrolling:

- The drawing has more incidents, and it is scrolled so that the top bar, the summary line and the "Open" heading are out of view. "Resolved and closed" counts 4 there and 1 in the build.
- 1051 is above 1038 in the drawing and below it in the build.
- 1041 shows an address in the drawing and "Not acknowledged" in the build.

## Keyboard and tap

- **Build:** each of the seven links opened the right incident by Tab and Enter and by a tap, at 390, 820 and 1440 with 130 and 200% text, and at 390 and 820 with normal text. In the phone layout a tap at the end of a line with a single link opened it as well.
- **Tooltip:** a widget test checks at 1440 and 130% that the pop-up with the full source ID still has enlarged text.
- The browser emulated the taps. No real phone and no real screen reader was used.

Found and left alone, because main does the same: with 200% text in a window 1000 px high, Tab skips Status and Related links that are below the visible part. At 390 all three are skipped, at 820 the two in Related. In a taller window Tab reaches every link, which is how the 200% keyboard check was done.

## Owner answers

Both are on item 657, 2026-12-25.

| Question | Answer |
|---|---|
| "Do you accept all eleven differences, 1 to 8 from before and the three new ones?" | "Accept all eleven" |
| "What should happen with the Tab key skipping links at 200% text?" | "File it for later" |

The first answer ticks task 2.3. The second keeps the Tab key out of this change.
