# Visual review

I compared the built console with the approved drawing, Revision 2, on 2026-12-30 and 31. The pictures show commit `15803b82`, taken in headless Chromium 161. A preview page supplied the incidents, people and alerts of the drawing. No server or real data was involved. The pictures stay outside the repository.

## Files

| Path | SHA-256 |
|---|---|
| Drawing, `/mnt/f/Dev/study/correlia-list-controls/shots.sha256` | `3b1cc1c003f63ede99f441120a920103eee3d70fc7205d14ea533634f94695d8` |
| Pairs, `/mnt/f/Dev/study/correlia-list-controls-build/pictures.sha256` | `fa3c9ae917f49c7fe7f5702cb3fd90e0560d67bdd079406928e44cd5056431dd` |
| Overview, `/mnt/f/Dev/study/correlia-list-controls-build/overview.png` | `42d78135484f4d78167fbe0ce5a64ee85c75144482a71ebcca31e57fc3691426` |
| List of differences, `/mnt/f/Dev/study/correlia-list-controls-build/differences.md` | `1bdf2499aa5a1fdf4d05aa2f6a1996875d94eb6285c5c138ccbb81cabd4d67f6` |

All 337 pictures of the drawing match their hashes, and so do the files that `design.md` lists. No drawing changed.

## Pairs

`drawing-and-build` holds 333 pairs, drawing left and build right. Each pair has the same window size and the same sample data. The pairs cover every state of the drawing at 1440 and 390 px in both themes, the widths on both sides of each fold, 200% text, the menus and the ends of long lists. The four remaining pictures of the drawing show today's `main` and have no pair.

## Differences fixed

- Fill and border of a button whose menu is open, the shadow of the menu and its check mark.
- Colour and line break of "Last update".
- Space inside the phone buttons, and around an empty list on a phone.
- The note about peak severity beside "Resolved and closed".

## Differences left

`differences.md`, beside the pictures, describes each one. The owner has not decided on these six yet:

1. While loading, grey bars under the number columns sit on the right. On a phone one short bar is missing.
2. A link to an incident outside the list says "(not in this list)".
3. With 1,000 or more open incidents, the count in the navigation takes a second line.
4. Rows below an open incident, and the Critical label in two-line rows, sit 1 px higher.
5. With 200% text at 1440 px, "Last update" stands below a long limit notice.
6. Shift+Tab from the list has one more stop without a focus ring.

The owner accepted four differences with the plan: Connecting after changed rights or a broken link, the notice for waiting changes of more than one kind, missing ended incidents named without a filter, and direct controls at 200% text from 1360 px.
