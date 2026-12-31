# Browser checks

Run on 2026-12-31 with Playwright 1.66.1, headless, against a production image built from this branch. Each run used its own random project, made-up people and made-up secrets.

## Sign-in flow

`tool/evaluation/test/console_sign_in.mjs` passed in all three browsers.

| Browser | Version | Result |
|---|---|---|
| Chromium | 161.0.8219.4 | passed |
| Firefox | 162.0.1 | passed |
| WebKit | 27.2 | passed |

The earlier steps stayed. For search and opening times the flow now also checks:

- A second click in the search field keeps the keyboard. Typing sends no request and adds no step to the history. Enter applies the text as one step.
- With the clock fixed at 2026-12-30 14:20 UTC and the zone Europe/Berlin, `2026-03-29 02:30` is refused, because the clocks skipped it. The keyboard stays in the field. The correction `14:05` gives `from=2026-12-30T13:05:00Z` in the address.
- Back removes the time and Forward brings it back. A reload keeps the text and the time.
- The same link shows `08:05` in America/New_York, `13:05` in UTC and `00:05` in Australia/Lord_Howe, and keeps its address.
- Tab goes from the search field through each control to the first row. Shift+Tab visits the same stops backwards.
- A search made while the server is stopped applies after the reconnect, once the server has confirmed the person.
- The reader loses a team while a new search is typed. The incident of that team and the typed text go, and the address keeps the applied search.
- After sign-out the search field is gone.

A broken link still logs 8 decoding errors, as before this change. No other error appeared.

## Defect found here and fixed

A second click in the search field took the keyboard away. The browser sent the click to an invisible speech layer over the page. A widget test covers it now.

## Names and speech

Read from the page in Chromium.

- The search field is "Search incidents". Its description says that the text stays in browser history and shared links.
- The buttons are "Search", "Clear search", "Opening time: any" and "Opening time: from 14:05". The last two say whether they are expanded.
- The time fields are "From, UTC+1" and "Before, UTC+1", in a group "Opening time". The zone follows the time in the field.
- A wrong time is marked invalid, and its description is the error: "The clocks skipped 02:30 on 29 March 2026. Enter a time before 02:00 or from 03:00."

Flutter gives the browser the text of a field only while the field has the keyboard. Until then, a screen reader finds the field empty. This applies to every field of the console, also on `main`. The applied search also stands in the address, and the line above the list says that the list is filtered.

No screen reader was run for this change.

## Other journeys

`browser.mjs`, `https_browser.mjs` and the demo test open `/incidents` with the default choices. I searched them for the names of the changed controls and found none. I did not run them here. CI runs them.
