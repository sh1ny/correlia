# Visual review

I compared the built console with the approved drawing on 2027-01-01, in headless Chromium 161. A preview page supplied the incidents, people and teams of the drawing. No server or real data was involved. The pictures stay outside the repository.

## Files

| Path | SHA-256 |
|---|---|
| Drawing, `/mnt/f/Dev/study/correlia-name-filters/shots.sha256` | `021c00218b21751b67e84bd0a640ffc48f3b6886cea35c92af6bf392e9c68cc4` |
| Pairs, `/mnt/f/Dev/study/correlia-name-filters-build/pictures.sha256` | `d6585c8cb34d38bf2e51dd27b2a7f3eb89c5b498be8cf8de83fd75d2fdb9a07b` |
| Overview, `/mnt/f/Dev/study/correlia-name-filters-build/overview.png` | `79ee8ac5b2379722ff1a95d1f5b7ca3bfa9c5c2583433716bec2fb474009bc6b` |
| List of differences, `/mnt/f/Dev/study/correlia-name-filters-build/differences.md` | `a0eaa8029a6dbc028e444602d39761d8277684fc416de5b0586871674ae2d0ec` |

All 157 pictures of the drawing match their hashes, and so do the seven files that `design.md` pins. No drawing changed.

The drawing's folder has no picture for seven of the states to compare. I captured them from its `console.html`, as `design.md` says. They are the left side of their pairs. Their hashes:

| Captured reference | SHA-256 |
|---|---|
| `names-all-1400-light-text200.png` | `54d033cbe7ead64b889489347108b62b10c95c1f964403b423794b124493ed39` |
| `names-all-1217-light-text200.png` | `5fc6019eeff7def2cb9c61e5936f116f57918b0d3bb75a797ec2207f0d64565b` |
| `names-all-901-light-text200.png` | `18c1695072ad94bc06dc49f697e81159bdf6dd113efdbc2792c4c5faeeeac347` |
| `names-all-760-light-text200.png` | `813265fb2ce6c45a589057b4156bf04a3467fdb3835a4b913ff2f34052cb6cd2` |
| `names-all-680-light-text200.png` | `ee07b1a49f22d907c487401d317c5e0945cc3d3cd0622eeaa402c51c2f3efb50` |
| `names-all-320-light-text200.png` | `ce53909f0bbae15ce7b7d969cf4d5713b073df67a045fda2168f0b520b3ffae0` |
| `team-open-390x420-light.png` | `ea61c353ee18acb236b6034b3a8e1eacf1e4a1f75143d426b41218af666e657e` |

## Pairs

`drawing-and-build` holds the 78 pairs that `design.md` names, drawing left and build right. In each pair the window size, the theme, the text size and the sample data are the same. Each half has the size of its window, and nothing is stretched. The pairs cover widths from 320 to 1440 px, 200% text, both themes for the cases that the design lists, all four menus and three low windows.

## Alignment

I looked at all pairs, and at those with the largest deviations at full size, font weight and size included. The second and third line of controls, the filters on a phone, the menus, their side and height, the ticks, notes and rows sit where the drawing has them. The remaining differences are listed below.

The visible rows match the drawing: 15 at 1440 x 900 and three at 390 x 844 with closed Filters. At 1217 and 760 px the third line of controls costs one row, as planned.

## Contrast

The change adds no colour. Text needs 4.5:1. Lines, icons and focus rings need 3:1.

| Text or line | Ground | Needed | Light | Dark |
|---|---|---|---:|---:|
| ink (name, control, message) | surface | 4.5 | 15.76 | 13.98 |
| muted (key, hint, note) | surface | 4.5 | 6.67 | 7.88 |
| ink (name under the pointer) | hover | 4.5 | 13.74 | 11.37 |
| muted (key under the pointer) | hover | 4.5 | 5.82 | 6.42 |
| ink (a set button) | held | 4.5 | 13.06 | 9.51 |
| muted (key on a set button) | held | 4.5 | 5.53 | 5.36 |
| critical (error text and border) | surface | 4.5 | 7.12 | 7.56 |
| lineStrong (border of a button or field) | surface | 3 | 3.36 | 4.27 |
| link (set border, focus ring) | surface | 3 | 6.93 | 8.92 |
| link (focus ring) | held | 3 | 5.74 | 6.07 |

The lines inside a menu only decorate.

## Keyboard, focus and speech

`browser.md` has the keys, the Tab order and the focus in three browsers. On a computer a menu opens with the focus in its text field. In the phone layout the chosen name has the focus, so that the software keyboard stays closed. A button speaks as "Team: Any team". A team speaks with its key, for example "Disks, key storage", unless the key only repeats the name. A menu speaks its state at once, also while that line is out of view. Widget tests check the speech, the 44 px targets on a phone and the focus when the layout changes. The change adds no motion. No screen reader was run.

## Scrolling and 200% text

The text field stays in place. Only the names scroll while at least two lines of them fit. In a lower menu everything below the field scrolls. At 200% text no name is cut and the page does not scroll sideways at any of the eight widths.

## Differences

`differences.md`, beside the pictures, describes each one with the same numbers as `overview.png`. Three are new:

1. Without a connection the chosen name has the focus ring. The drawing shows no focus.
2. A menu that only just misses the room below its button is up to 10 px taller when it opens above.
3. At 200% text in a window of 390 x 664, the two notes stay in view and only the names scroll. In the drawing the notes scroll too.

The owner was asked on 2027-01-01: "may the three small differences from the drawing stay?" The answer was: "Accept all three". It covers these three only.

Two texts that were in the console before this change also differ from the drawing:

4. In a search field that is too narrow for its hint, as at 680 px, the console shows "Search incidents". The drawing cuts the longer hint.
5. An incident with one alert says "grouped this alert by". The drawing uses the sentence for several alerts.

The owner was asked on 2027-01-01: "may these two older texts stay as they are in the console today?" The answer was: "Keep both".

The message for a text without a match is `Nothing starts with "zz".` in all four menus. The owner chose it on 2027-01-01 over the text in the pictures.

The owner had already accepted these for the console, and they appear here too: a long text shows its end while someone edits it, text at 200% enlarges only the text, letters are finer, and some lines break at another word.

## For the walk

Open a name menu once on a real phone. A headless browser has no software keyboard. Check that the names are in view when the menu opens, that a tap on the text field brings up the keyboard, and that names stay reachable above it.
