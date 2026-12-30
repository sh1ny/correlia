# Browser checks

Run on 2026-12-30 with Playwright 1.66.1, headless, against a production image built from `ad5d62a8`. Every installation used its own random project, made-up people and made-up secrets, and was removed afterwards.

## Column width

`icinga-frankfurt-rack-monitoring-2` takes two lines in the 120 px member column, as drawn. The column was not widened.

## Names in a real installation

Chromium 161.0.8219.4. A viewer kept one page open through every publication. Each publication raised `revision` in `ingest.yaml` and restarted the server. The page reconnected by itself and was never reloaded.

| Step | Result |
|---|---|
| Source without a name | Alerts showed `Source ending 84362db1` |
| Name `icinga-fra` published | Alerts showed it about 21 s after the restart finished |
| Filter `ICINGA-FRA` | Found the alert |
| Tab from the filter, then Enter | Reached "Show full source IDs" and switched it. 20 presses each switched it once |
| Drag over the ID in Alerts and in the open incident, then copy | The clipboard held exactly `a63282a7-6aa6-4d61-97c3-66ff84362db1` both times |
| Renamed to `icinga-west` with the incident open | Folded row, sentence and alert showed the new name. The old name was gone |
| Old name still in the filter | "No alerts match" |
| `A63282A7-6AA6` in the filter | Found the named alert |
| Name removed, then set again | The ID came back after 19 s, the name after 22 s |
| Viewer made an operator | The name was shown after the lists started again |
| Person removed | No name, ID or alert text was left, also after the browser's Back |
| Admin signed out | Neither list showed a name or an ID |
| Name `secret_like_text` published | The server did not start. The log named `sources[0].name` and the rule, not the value |

The generated client of `main` at `24797274` also read one alert, one member and one incident that carry a name. It kept the source ID in all three and ignored the name. This was one manual run, not a test in the repository.

The first drag after opening an incident while "Show full" is already on selects nothing. The second drag works. An image built from `main` at `24797274` does the same with an ID, so this change does not cause it.

## Sign-in flow

`tool/evaluation/test/console_sign_in.mjs` passed in Chromium 161.0.8219.4, Firefox 162.0.1 and WebKit 27.2.

## Screen reader walk

Orca 46.1 in Chromium 161.0.8219.4, at about 1480 px, on the preview page with made-up data. Both ran in an unprivileged container with a virtual display. Real key presses drove the page, and I read what Orca said from its log. NVDA, JAWS and VoiceOver were not tested.

| Item | Orca said |
|---|---|
| Alerts row | "critical: Host db-07 is unreachable; source icinga-fra", in both modes |
| Alerts source, short | "Source am-prod", and "Source ending 11111111" without a name |
| Alerts source, whole ID | "Source icinga-fra, ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7" |
| Folded incident | "rack = fra2-r14, source icinga-fra. Not acknowledged." |
| Opening sentence, short | "… and come from source icinga-fra." |
| Opening sentence, whole ID | "… and come from source icinga-fra, ID 3f8c1d52-7a4e-4b09-9c61-2de84e5c91d7." |
| Alert in the open incident | "Source icinga-fra", with the ID after "Show full" |
| The button | "Show full source IDs push button", then "Show short source IDs" after Enter |

While the pointer rests on a name, the tooltip text is in the accessibility tree as plain text. It is not an alert or a live region, so nothing announces it.
