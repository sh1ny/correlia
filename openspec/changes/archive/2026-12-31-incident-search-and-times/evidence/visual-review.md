# Visual review

I compared the built console with the approved drawing on 2026-12-31, in headless Chromium 161. A preview page supplied the incidents, people and alerts of the drawing. No server or real data was involved. The pictures stay outside the repository.

## Files

| Path | SHA-256 |
|---|---|
| Drawing, `/mnt/f/Dev/study/correlia-search-grouping/shots.sha256` | `ab254833192865642ec3c83d0eb5415d0962fb0d587a784a764523b96f0270ba` |
| Pairs, `/mnt/f/Dev/study/correlia-search-times-build/pictures.sha256` | `ce0c88fdd49c2b9d6431ff70873dc3ae1d2bdd42a1c7671cb00f167deeeba6da` |
| Overview, `/mnt/f/Dev/study/correlia-search-times-build/overview.png` | `04110b0417b468a85df919153071bb5c62072ba514d8104a52f160cf077d15ce` |
| List of differences, `/mnt/f/Dev/study/correlia-search-times-build/differences.md` | `9aebb3de1f8c43e6325ca0ab90dabbce3b0f4cb7aa31ef34e0f7e36122938836` |

All 448 pictures of the drawing match their hashes, and so do the files that `design.md` lists. No drawing changed.

## Pairs

`drawing-and-build` holds the 288 pairs that `design.md` binds to this change: 62 as drawn and 226 without the grouping parts. In each pair the window size and the sample data are the same, drawing left and build right. The pairs cover both themes, the widths on both sides of each fold from 320 to 1440 px, 200% text, and windows of 390 and 420 px height. Each picture has the size of its drawn window. The four `held-kept` pairs have no extra heading. The other 160 pictures show grouping, today's `main` or a rejected proposal.

`draft-with-changes` holds four pictures of typed text while changes wait in the list. No drawing shows this combination, so they are not pairs.

## Alignment

I compared every pair in blocks of 6 px against the drawing without its grouping parts, and looked at the overview and the pairs with the largest deviations at full size. At normal text size, every patch of 20 or more blocks that differs is a line that breaks earlier, a date that stays together or a slightly narrower letter. Controls, status line, boxes, headings and rows sit where the drawing has them, apart from the differences below. The navigation matches in all 116 pairs that show it at normal text size.

## Contrast

The change adds no colour. Text needs 4.5:1 and lines need 3:1.

| Text or line | Ground | Needed | Light | Dark |
|---|---|---|---|---|
| ink (typed text, note) | surface | 4.5 | 15.76 | 13.98 |
| muted (hint, zone, help) | surface | 4.5 | 6.67 | 7.88 |
| critical (error text and border) | surface | 4.5 | 7.12 | 7.56 |
| actionInk (Search and Apply while typed text waits) | action | 4.5 | 6.93 | 8.58 |
| lineStrong (field border) | surface | 3 | 3.36 | 4.27 |
| link (focus ring) | surface | 3 | 6.93 | 8.92 |

## Focus

A focused field has a ring of 2 px in the link colour. The ring of Search and Apply lies outside the button with a gap, as drawn. After Enter the focus is on Search, or on the time button after Apply. After an error it stays in the wrong field, and on a short phone the page scrolls until the error shows. `browser.md` has the names and the Tab order.

## Differences fixed

- The focus ring around Search and Apply was missing.
- A second click in the search field took the keyboard away.
- An error below a time field could lie outside a short window.
- Width of the digits, space inside the phone buttons, height of rows with a match reason, and the colour of a search error.

## Differences left

`differences.md`, beside the pictures, describes each one.

The owner was asked on 2026-12-31: "may the five small differences from the drawing stay in search and opening times?" The answer was: "Accept all five". It covers these five only.

1. Some lines break one word earlier, because letters are about 1% wider or narrower. At 320 px the filter text takes four lines instead of three.
2. "25 Oct 02:30" stays on one line on a phone.
3. A text longer than its field shows its end, with the cursor. This applies to the search field and to From and Before. The text the owner read says: "Long text: while you type a text longer than the field, you see its end with the cursor. The drawing shows the start."
4. The round buttons have no grey fill in the dark theme.
5. After "Show all incidents" on a broken link, the focus goes to Status, or to Filters on a phone, and not to the search field.

The owner had already accepted two others for the console: text at 200% enlarges only the text, and letters are finer, with some rows up to 1 px higher. The grouping parts are missing on purpose. The owner approved that split: "Two: Search and times first, then grouping".
