# Browser checks

Run on 2027-01-01 with Playwright 1.66.1, headless, against a production image built from this branch. Each run used its own random project, made-up people and made-up secrets.

## Sign-in flow

`tool/evaluation/test/console_sign_in.mjs` passed in all three browsers.

| Browser | Version | Result |
|---|---|---|
| Chromium | 161.0.8219.4 | passed |
| Firefox | 162.0.1 | passed |
| WebKit | 27.2 | passed |

The earlier steps stayed. For grouping the flow now also checks:

- Tab stops at "Group: Not grouped" between the opening time and the status. Shift+Tab visits the same stops backwards.
- Enter opens the menu at the current choice, Arrow Down and Enter choose "By team", and the focus is back on "Group: By team". The address becomes `/incidents?severity=critical&group=team`.
- Back removes the heading "No team, 1 open" and Forward brings it back. A reload keeps the choice and the heading.
- Tab goes from the order to the first row and skips the heading. The row speaks "Group team No team." before its number.
- The incident of a team stands under "Team Storage, 1 open". When the reader loses that team, the row and the heading go, and the address keeps the search and the grouping.
- A search with `group=team` made while the server is stopped applies after the reconnect.
- The steps for pasted times, other time zones, a broken link, the restart and sign-out passed unchanged.

Selectors for rows no longer demand that the name starts with "Incident", because a grouped row starts with its group. They still need the number, the status and the alert.

A broken link still logs 8 decoding errors, as before this change. No other error appeared.

In the first run, all three browsers stopped at the step with the team, because the new check looked for "Storage, 1 open" and the heading says "Team Storage, 1 open", as designed. I corrected the check and ran the whole flow again.

## Many headings

Checked once in Chromium with 500 open incidents in 280 teams and "No team", so 281 headings, at 1280 x 900 and 390 x 844. A preview page supplied the made-up incidents.

- Scrolling to the end with the wheel took a median of 17 ms per frame and at most 50 ms. The page logged no error.
- Tab went to the first row. 120 times Arrow Down visited 120 different rows, each fully inside the window, and never a heading.
- End went to the last row and Home to the first. Enter opened a row and kept the focus on it. Shift+Tab went back to the controls.

## Other journeys

I searched `browser.mjs`, `https_browser.mjs` and the demo test for the names of the changed controls and did not run them here. CI runs them.

No screen reader was run for this change.
