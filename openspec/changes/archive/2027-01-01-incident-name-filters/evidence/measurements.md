# Measurements

Measured on 2027-01-01 on the server code of group 4 (`3b3c8c51`). No server file changed afterwards. All timings are local and informative only. No test checks them. Everything here ran before WSL moved to another disk later that day. Nothing was measured again on the new, slower disk.

## Load test

**Result: passed in both comparisons, without a repeat.** Every control met both time conditions in all three rounds, so case 1 of `design.md` applies. Only the two time conditions decide: no ordinary list goes 30 seconds without an answer, and each of the other five lists gets its first answer within ten seconds.

Each row shows the worst value of the three rounds, control / name filter.

| Case | Slowest name filter | Longest gap of an ordinary list | Slowest first answer of the other five | Result |
|---|---|---|---|---|
| Admin, no text | large source | 4.8 s / 7.4 s | 0.9 s / 2.6 s | pass |
| Admin, `db` | large source | 10.8 s / 12.0 s | 3.5 s / 5.2 s | pass |

With `db` the five other lists search in the control too, so that row shows only what the name filter and the menus add. Only the rounds with a name filter had menu requests.

## Menus under load

**Most menu requests were refused.** Five readers asked for source names three times a minute, 45 requests per comparison.

| Case | Returned names | By round | Busy | Empty, late or skipped | Time of an answer with names |
|---|---:|---|---:|---:|---|
| Admin, no text | 10 of 45 | 4, 5, 1 | 35 | 0 | 193 to 308 ms |
| Admin, `db` | 6 of 45 | 1, 2, 3 | 39 | 0 | 186 to 265 ms |

Both are under the 23 that `design.md` sets for a question to the owner. It does not affect the result of the lists. The server reads two incident calls at a time, and a menu request that finds both places taken gets the busy answer. The menu then shows the first choices and "Try again", and it does not repeat the call by itself.

The owner was asked on 2027-01-01: "under very heavy load a name menu often says "busy" and you press Try again. Is that fine for now?" The answer was: "Yes, and improve it before 1.0". `openspec/roadmap.md` has this in the security step before 1.0.

After a failed call the next planned one started as a new visit to the menu: 7, 7 and 10 times without text, and 9, 8 and 8 times with `db`. No call was added.

## What readers lose

Answers in one minute, the middle one of three rounds. This decides nothing on a pass.

| Case | Lists | Control | Name filter | Lost |
|---|---|---:|---:|---|
| Admin, no text | 25 ordinary | 1,207 | 1,037 | 170 (14.1%) |
| Admin, no text | other 5 | 238 | 202 | 36 (15%) |
| Admin, `db` | 25 ordinary | 676 | 713 | none (37 more) |
| Admin, `db` | other 5 | 168 | 150 | 18 (11%) |

The worst single list without text had 29 answers instead of 51 (43% fewer, round 1). The worst with `db` had 21 instead of 37 (43% fewer, round 3, an ordinary list).

No read failed, in the control or with a name filter, and no other error appeared. The Alerts lists gave 5,875 answers in the control and 5,890 with a name filter without text, and 5,891 in both with `db`.

## Choice of the slowest name filter

The written rule ranks the admin's name filters by the median of ten snapshots, then by the greatest time. The large source was the slowest for both text settings. The choice was made before any live run.

## Single calls

Milliseconds from sending the request until the client has decoded the answer, ten calls per case after a warm-up. No call failed or was refused, and the slowest took 0.43 s. The limit for stopping was two seconds.

| Reader | Text | Name filter | Snapshot median / 95th / max | Against no filter | Bytes | Matches | Behind the limit |
|---|---|---|---|---:|---:|---:|---:|
| admin | none | off | 51.8 / 68 / 72 |  | 266,644 | 22,728 | 22,228 |
| admin | none | team | 34.9 / 37 / 37 | -17.0 ms | 12,557 | 23 | 0 |
| admin | none | owner | 36.1 / 37 / 37 | -15.7 ms | 950 | 1 | 0 |
| admin | none | rule | 51.7 / 55 / 57 | -0.1 ms | 267,226 | 5,682 | 5,182 |
| admin | none | large source | 151.2 / 164 / 165 | +99.4 ms | 266,781 | 22,728 | 22,228 |
| admin | none | small source | 126.3 / 136 / 137 | +74.5 ms | 265,662 | 919 | 419 |
| admin | none | unknown source | 101.2 / 120 / 120 | +49.4 ms | 282 | 0 | 0 |
| admin | `db` | off | 380.9 / 404 / 410 |  | 272,622 | 22,728 | 22,228 |
| admin | `db` | team | 259.7 / 273 / 275 | -121.2 ms | 12,848 | 23 | 0 |
| admin | `db` | owner | 264.6 / 289 / 295 | -116.3 ms | 958 | 1 | 0 |
| admin | `db` | rule | 292.2 / 314 / 316 | -88.7 ms | 273,402 | 5,682 | 5,182 |
| admin | `db` | large source | 405.2 / 427 / 429 | +24.3 ms | 272,759 | 22,728 | 22,228 |
| admin | `db` | small source | 323.1 / 343 / 348 | -57.7 ms | 272,103 | 919 | 419 |
| admin | `db` | unknown source | 92.3 / 95 / 96 | -288.6 ms | 282 | 0 | 0 |
| viewer | none | off | 43.1 / 45 / 46 |  | 265,594 | 1,349 | 849 |
| viewer | none | large source | 60.4 / 63 / 63 | +17.3 ms | 265,731 | 1,349 | 849 |
| viewer | `db` | off | 265.4 / 275 / 277 |  | 272,020 | 1,349 | 849 |
| viewer | `db` | large source | 285.5 / 303 / 308 | +20.1 ms | 272,157 | 1,349 | 849 |

The large source has 90% of the alerts and matches every open incident here. The unknown source takes time too, because the server looks through the alerts before it knows that none matches.

The first page of each menu:

| Menu | Names | Admin median / 95th / max | Viewer median / 95th / max | Bytes, admin |
|---|---:|---|---|---:|
| Team | 50 | 5.5 / 6 / 6 | 5.1 / 6 / 6 | 4,240 |
| Owner | 50 | 25.1 / 28 / 29 | 31.8 / 33 / 34 | 6,604 |
| Rule | 4 | 14.9 / 16 / 17 | 15.3 / 16 / 16 | 409 |
| Source | 50 | 181.4 / 211 / 227 | 301.7 / 315 / 315 | 7,358 |

## Query plans

`EXPLAIN (ANALYZE, BUFFERS)` of one call per case, for its slowest statement. JIT was not used.

| Reader | Call | Time | Written to temporary files |
|---|---|---:|---:|
| admin | no text, no name filter | 18 ms | 0 |
| admin | no text, large source | 127 ms | 7 MB |
| admin | no text, small source | 73 ms | 4 MB |
| admin | `db`, no name filter | 376 ms | 14 MB |
| admin | `db`, large source | 479 ms | 14 MB |
| admin | `db`, small source | 324 ms | 10 MB |
| admin | Team / Owner / Rule menu | 1 / 22 / 10 ms | 0 |
| admin | Source menu | 224 ms | 87 MB |
| viewer | Team / Owner / Rule menu | 0 / 28 / 9 ms | 0 |
| viewer | Source menu | 362 ms | 50 MB |

The Source menu is the most expensive of the new calls. It reads the alerts of all readable incidents to find the distinct sources. `docs/console-feed.md` names this cost and the busy menus. An index or a cache would be a new decision.

## All live rounds

| Case | Name filter of the five | Round | Lists | Attempts | Busy | Answers | Slowest first answer | Longest gap | Failed |
|---|---|---:|---|---:|---:|---:|---:|---:|---:|
| no text | off | 1 | 25 ordinary | 1,764 | 32% | 1,207 | 1.6 s | 4.8 s | 0 |
| no text | off | 1 | other 5 | 370 | 38% | 229 | 0.7 s | 5.6 s | 0 |
| no text | large source | 1 | 25 ordinary | 2,006 | 52% | 957 | 3.2 s | 7.4 s | 0 |
| no text | large source | 1 | other 5 | 389 | 51% | 189 | 1.7 s | 4.9 s | 0 |
| no text | off | 2 | 25 ordinary | 1,821 | 34% | 1,205 | 2.4 s | 4.3 s | 0 |
| no text | off | 2 | other 5 | 361 | 34% | 238 | 0.9 s | 4.5 s | 0 |
| no text | large source | 2 | 25 ordinary | 1,921 | 44% | 1,072 | 1.3 s | 6.3 s | 0 |
| no text | large source | 2 | other 5 | 382 | 47% | 203 | 2.6 s | 4.6 s | 0 |
| no text | off | 3 | 25 ordinary | 1,768 | 31% | 1,214 | 2.8 s | 4.5 s | 0 |
| no text | off | 3 | other 5 | 351 | 30% | 244 | 0.9 s | 3.3 s | 0 |
| no text | large source | 3 | 25 ordinary | 1,935 | 46% | 1,037 | 3.8 s | 5.6 s | 0 |
| no text | large source | 3 | other 5 | 381 | 47% | 202 | 1.1 s | 6.0 s | 0 |
| `db` | off | 1 | 25 ordinary | 2,309 | 73% | 621 | 10.6 s | 10.8 s | 0 |
| `db` | off | 1 | other 5 | 434 | 63% | 159 | 3.5 s | 6.4 s | 0 |
| `db` | large source | 1 | 25 ordinary | 2,228 | 68% | 713 | 3.5 s | 8.6 s | 0 |
| `db` | large source | 1 | other 5 | 411 | 64% | 150 | 4.6 s | 6.5 s | 0 |
| `db` | off | 2 | 25 ordinary | 2,211 | 69% | 676 | 4.7 s | 10.2 s | 0 |
| `db` | off | 2 | other 5 | 417 | 60% | 168 | 2.5 s | 5.8 s | 0 |
| `db` | large source | 2 | 25 ordinary | 2,206 | 66% | 750 | 4.1 s | 10.8 s | 0 |
| `db` | large source | 2 | other 5 | 425 | 68% | 137 | 5.2 s | 10.2 s | 0 |
| `db` | off | 3 | 25 ordinary | 2,219 | 67% | 730 | 5.5 s | 8.4 s | 0 |
| `db` | off | 3 | other 5 | 418 | 60% | 168 | 3.1 s | 5.8 s | 0 |
| `db` | large source | 3 | 25 ordinary | 2,263 | 70% | 682 | 6.6 s | 12.0 s | 0 |
| `db` | large source | 3 | other 5 | 415 | 63% | 153 | 2.6 s | 6.8 s | 0 |

One ordinary list of the `db` control in round 1 got its first answer after 10.6 s. The ten-second condition covers only the other five lists.

## Setup

The runs used the built server of this branch, its generated clients and an embedded PostgreSQL 16.13, with made-up data and the long history only: 25,000 incidents, 20,001 people, 1,000 teams, 100,045 grants, 100,000 activities, 1,019,804 alerts and 1,000,000 placements. The viewer is in 50 teams. The alerts come from 100 sources, and one of them has 917,824 (90%). Half of the sources have a name. The database locale was `C.utf8`. The single team, owner and rule came from the lowest eligible incident, number 3.

Each round took one minute with 30 consoles, two wake-up subscriptions per console and one committed incident change every second. Control and filtered rounds alternated with the same seeds. In a filtered round each of the five readers opened the Source menu at second 5 and typed two short texts, sent at seconds 25 and 45. No other heavy job ran, and nobody was playing a game. The whole run took 14.5 minutes of the 25 allowed.

The test program was a disposable copy outside the repository. Changes to the copied driver:

- 100 sources with fixed IDs, and names for half of them
- a new database with the locale `C.utf8`
- the cases, the rule for stopping, the choice of the slowest filter, the menu requests and the verdict by the two cases of `design.md`
- one repeat of a failed comparison, which was not needed
- a switch that writes down query plans, off while the consoles ran

I stopped the copy's PostgreSQL afterwards.

## Size

Hand-written lines before the code review, additions plus deletions, without `openspec/`: 1,975 code, 2,667 test and 98 docs, together 4,740. The plan was 1,435, 1,815 and 70, together 3,320. The owner raised the limit for stopping from 4,000 to 4,500 and then to 5,000. `review.md` has the answers.
