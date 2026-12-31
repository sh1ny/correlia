# Visual review

I compared the built console with the approved drawing, Revision 2, on 2026-12-30 and 31. The pictures show commit `15803b82`, taken in headless Chromium 161. The first pre-ship round changed only the Tab order and one wait after an outage. I took eight pictures again after it, and all are identical. The second round changed the shadow of the open menus. I took all 34 pairs with an open menu again and replaced them. A preview page supplied the incidents, people and alerts of the drawing. No server or real data was involved. The pictures stay outside the repository.

## Files

| Path | SHA-256 |
|---|---|
| Drawing, `/mnt/f/Dev/study/correlia-list-controls/shots.sha256` | `3b1cc1c003f63ede99f441120a920103eee3d70fc7205d14ea533634f94695d8` |
| Pairs, `/mnt/f/Dev/study/correlia-list-controls-build/pictures.sha256` | `10d59090b28cb6cb737d50da2e09e1b8adb9b97c841cacb994b8a6b02362f62d` |
| Overview, `/mnt/f/Dev/study/correlia-list-controls-build/overview.png` | `4db871214b90dd7cf3b7a4edf5e28a198a6b44e056141458516ffe2c677b99bc` |
| List of differences, `/mnt/f/Dev/study/correlia-list-controls-build/differences.md` | `12b33961fdbf7e6f4919e9f736fe5937da802d4ac62583c0f179aa65a6fc9283` |

All 337 pictures of the drawing match their hashes, and so do the files that `design.md` lists. No drawing changed.

## Pairs

`drawing-and-build` holds 333 pairs, drawing left and build right. Each pair has the same window size and the same sample data. The pairs cover every state of the drawing at 1440 and 390 px in both themes, the widths on both sides of each fold, 200% text, the menus and the ends of long lists. The four remaining pictures of the drawing show today's `main` and have no pair.

## Differences fixed

- Fill and border of a button whose menu is open, and the check mark in the menu.
- The shadow of an open menu. It was too light in dark, and the outline stood out more than drawn. Both now use the values of the drawing.
- Colour and line break of "Last update".
- Space inside the phone buttons, and around an empty list on a phone.
- The note about peak severity beside "Resolved and closed".
- Shift+Tab from the list had one more stop, without a focus ring. No picture shows this.

## Differences left

`differences.md`, beside the pictures, describes each one. The owner accepted these five on 2026-12-31. The question and the answer, word for word: "Correlia filters: accept the five small differences from the drawing?" "Accept all five".

1. While loading, grey bars under the number columns sit on the right. On a phone one short bar is missing.
2. A link to an incident outside the list says "(not in this list)".
3. With 1,000 or more open incidents, the count in the navigation takes a second line.
4. Rows below an open incident, and the Critical label in two-line rows, sit 1 px higher.
5. With 200% text at 1440 px, "Last update" stands below a long limit notice.

The owner accepted four other differences with the plan, on 2026-12-30: Connecting after changed rights or a broken link, the notice for waiting changes of more than one kind, missing ended incidents named without a filter, and direct controls at 200% text from 1360 px.
