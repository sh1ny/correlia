# Measurements

Measured on 2027-01-01 on the code of group 4 (`49d11d73`). All timings are local and informative only. No test checks them.

## Load test

**Result: passed in all four comparisons, without a repeat.** Every control met both time conditions in all three rounds, so case 1 of `design.md` applies. Only the two time conditions decide: no ordinary list goes 30 seconds without an answer, and each of the other five lists gets its first answer within ten seconds. The comparison with three quarters of the control's answers and the count of failed reads do not decide here.

Each row shows the worst value of the three rounds, control / grouped.

| Case | Slowest grouping | Longest gap of an ordinary list | Slowest first answer of the other five | Result |
|---|---|---|---|---|
| Admin, no text | owner | 5.4 s / 9.2 s | 2.2 s / 1.6 s | pass |
| Admin, `db` | team | 11.1 s / 12.3 s | 8.5 s / 4.3 s | pass |
| Viewer, no text | rule | 5.2 s / 5.8 s | 2.2 s / 2.7 s | pass |
| Viewer, `db` | owner | 11.6 s / 10.9 s | 4.8 s / 3.9 s | pass |

With `db` the five other lists search in the control too, so these numbers show only what grouping adds.

## What readers lose

Answers of the 25 ordinary lists in one minute, the middle one of three rounds. This decides nothing on a pass.

| Case | Control | Grouped | Lost | Worst single list |
|---|---:|---:|---|---|
| Admin, no text | 1,167 | 1,148 | 19 (1.6%) | 10 of 45 answers (22%), round 1 |
| Admin, `db` | 686 | 691 | none (5 more) | 11 of 26 answers (42%), round 1 |
| Viewer, no text | 1,187 | 1,210 | none (23 more) | 12 of 51 answers (24%), round 3, one of the other five |
| Viewer, `db` | 794 | 816 | none (22 more) | 9 of 39 answers (23%), round 1 |

The middle round does not show that in the first round the grouped case gave fewer answers in every comparison: 11% less for the admin in both, 10% for the viewer without text and 3% for the viewer with `db`. In the two later rounds grouped lists sometimes gave more and sometimes fewer. The other five lists lost 11, 0, 9 and 9 answers in the middle round, in the order of the table.

One grouped search of the admin ended in `console_read_failed`. The controls had no failed read. No other error appeared.

## Choice of the slowest grouping

The written rule ranks by the median of ten snapshots, then by the greatest time. The choice was made before any live run: rule for the viewer without text, owner for the viewer with `db`, owner for the admin without text, team for the admin with `db`.

The viewer comparisons run only if a grouped viewer snapshot takes more than 110% of the ungrouped one. That happened: with `db`, by owner took 116%. So both viewer comparisons ran.

## Single calls

Milliseconds from sending the request until the client has decoded the answer, ten calls per case after a warm-up. No call failed or was refused. The feed was measured only for the slowest grouping of each setting, as planned.

| Reader | Text | Grouping | Snapshot median / 95th / max | Against no grouping | Bytes | More bytes | Feed median / 95th / max |
|---|---|---|---|---:|---:|---:|---|
| viewer | none | off | 54.2 / 81 / 92 |  | 265,594 |  |  |
| viewer | none | team | 53.8 / 81 / 91 | -0.4 ms | 286,370 | +20,776 |  |
| viewer | none | rule | 54.5 / 62 / 63 | +0.4 ms | 271,358 | +5,764 | 56.7 / 71 / 76 |
| viewer | none | owner | 54.3 / 60 / 60 | +0.1 ms | 271,066 | +5,472 |  |
| viewer | `db` | off | 285.6 / 293 / 294 |  | 272,020 |  |  |
| viewer | `db` | team | 292.3 / 305 / 309 | +6.6 ms | 292,796 | +20,776 |  |
| viewer | `db` | rule | 312.2 / 348 / 349 | +26.5 ms | 277,784 | +5,764 |  |
| viewer | `db` | owner | 332.5 / 379 / 383 | +46.9 ms | 277,492 | +5,472 | 299.6 / 502 / 638 |
| admin | none | off | 52.9 / 58 / 58 |  | 266,644 |  |  |
| admin | none | team | 54.8 / 60 / 61 | +1.9 ms | 290,654 | +24,010 |  |
| admin | none | rule | 56.0 / 60 / 60 | +3.1 ms | 272,460 | +5,816 |  |
| admin | none | owner | 61.5 / 67 / 68 | +8.6 ms | 272,292 | +5,648 | 80.5 / 94 / 96 |
| admin | `db` | off | 427.0 / 508 / 519 |  | 272,622 |  |  |
| admin | `db` | team | 433.0 / 449 / 451 | +6.0 ms | 296,632 | +24,010 | 402.2 / 415 / 416 |
| admin | `db` | rule | 386.8 / 430 / 435 | -40.2 ms | 278,438 | +5,816 |  |
| admin | `db` | owner | 414.5 / 486 / 503 | -12.5 ms | 278,270 | +5,648 |  |

The greatest extra time is 47 ms. Two grouped searches of the admin were faster than the ungrouped one, so differences of this size are partly chance. The greatest answer is 297 kB. By team costs the most bytes, because each row carries its team.

In every case the grouped answer had the same incidents in the same order and the same totals as the ungrouped one. The viewer matched 1,349 open incidents, the admin 22,728. Both lists held 500, so 849 and 22,228 stayed behind the limit, and their groups were still counted in full. The largest group held 16,668 incidents (admin, by owner, without an owner).

## Query plans

`EXPLAIN (ANALYZE, BUFFERS)` of one call per case, in ms, for the statement that finds the matches. JIT was not used.

| Reader | Text | No grouping | Team | Rule | Owner |
|---|---|---:|---:|---:|---:|
| admin | none | 7 | 14 | 13 | 21 |
| admin | `db` | 397 | 414 | 396 | 505 |
| viewer | none | 6 | 6 | 6 | 10 |
| viewer | `db` | 279 | 274 | 275 | 290 |

A grouped list counts in the same statement, after the rights and before the limit. It adds a sort and a `WindowAgg` over the matches and no statement of its own. The sort stays in memory without text, at 2.2 MB for the admin. An admin search writes about 14 MB to temporary files, with or without grouping.

## All live rounds

| Case | Grouping of the five | Round | Lists | Attempts | Busy | Answers | Slowest first answer | Longest gap | Failed |
|---|---|---:|---|---:|---:|---:|---:|---:|---:|
| admin, no text | off | 1 | 25 ordinary | 1,829 | 37% | 1,147 | 2.3 s | 4.7 s | 0 |
| admin, no text | off | 1 | other 5 | 359 | 37% | 227 | 0.9 s | 4.6 s | 0 |
| admin, no text | owner | 1 | 25 ordinary | 1,968 | 48% | 1,017 | 2.1 s | 9.2 s | 0 |
| admin, no text | owner | 1 | other 5 | 384 | 46% | 206 | 1.6 s | 6.4 s | 0 |
| admin, no text | off | 2 | 25 ordinary | 1,810 | 36% | 1,167 | 2.1 s | 5.0 s | 0 |
| admin, no text | off | 2 | other 5 | 370 | 37% | 232 | 2.2 s | 3.4 s | 0 |
| admin, no text | owner | 2 | 25 ordinary | 1,805 | 33% | 1,215 | 1.8 s | 5.2 s | 0 |
| admin, no text | owner | 2 | other 5 | 353 | 31% | 244 | 0.9 s | 3.4 s | 0 |
| admin, no text | off | 3 | 25 ordinary | 1,799 | 34% | 1,192 | 2.8 s | 5.4 s | 0 |
| admin, no text | off | 3 | other 5 | 361 | 35% | 235 | 0.9 s | 3.8 s | 0 |
| admin, no text | owner | 3 | 25 ordinary | 1,865 | 38% | 1,148 | 1.9 s | 4.9 s | 0 |
| admin, no text | owner | 3 | other 5 | 356 | 38% | 221 | 1.1 s | 4.4 s | 0 |
| admin, `db` | off | 1 | 25 ordinary | 2,281 | 72% | 641 | 5.3 s | 11.1 s | 0 |
| admin, `db` | off | 1 | other 5 | 427 | 65% | 149 | 5.0 s | 9.8 s | 0 |
| admin, `db` | team | 1 | 25 ordinary | 2,298 | 75% | 571 | 6.3 s | 11.9 s | 0 |
| admin, `db` | team | 1 | other 5 | 439 | 72% | 121 | 2.1 s | 11.2 s | 1 |
| admin, `db` | off | 2 | 25 ordinary | 2,215 | 69% | 686 | 7.0 s | 9.4 s | 0 |
| admin, `db` | off | 2 | other 5 | 401 | 65% | 138 | 8.5 s | 8.5 s | 0 |
| admin, `db` | team | 2 | 25 ordinary | 2,230 | 69% | 698 | 3.8 s | 12.3 s | 0 |
| admin, `db` | team | 2 | other 5 | 424 | 66% | 143 | 3.6 s | 6.2 s | 0 |
| admin, `db` | off | 3 | 25 ordinary | 2,161 | 67% | 719 | 3.7 s | 9.4 s | 0 |
| admin, `db` | off | 3 | other 5 | 412 | 65% | 143 | 2.5 s | 7.1 s | 0 |
| admin, `db` | team | 3 | 25 ordinary | 2,206 | 69% | 691 | 3.7 s | 11.8 s | 0 |
| admin, `db` | team | 3 | other 5 | 424 | 65% | 146 | 4.3 s | 6.7 s | 0 |
| viewer, no text | off | 1 | 25 ordinary | 1,817 | 35% | 1,187 | 2.0 s | 4.1 s | 0 |
| viewer, no text | off | 1 | other 5 | 350 | 32% | 239 | 0.9 s | 3.4 s | 0 |
| viewer, no text | rule | 1 | 25 ordinary | 1,910 | 44% | 1,071 | 2.5 s | 5.8 s | 0 |
| viewer, no text | rule | 1 | other 5 | 379 | 47% | 200 | 2.7 s | 4.8 s | 0 |
| viewer, no text | off | 2 | 25 ordinary | 1,809 | 35% | 1,178 | 3.0 s | 5.1 s | 0 |
| viewer, no text | off | 2 | other 5 | 353 | 31% | 244 | 1.6 s | 3.7 s | 0 |
| viewer, no text | rule | 2 | 25 ordinary | 1,822 | 33% | 1,223 | 1.6 s | 4.8 s | 0 |
| viewer, no text | rule | 2 | other 5 | 353 | 35% | 230 | 0.9 s | 3.9 s | 0 |
| viewer, no text | off | 3 | 25 ordinary | 1,775 | 33% | 1,188 | 1.9 s | 5.2 s | 0 |
| viewer, no text | off | 3 | other 5 | 350 | 32% | 239 | 2.2 s | 3.8 s | 0 |
| viewer, no text | rule | 3 | 25 ordinary | 1,799 | 33% | 1,210 | 2.2 s | 5.1 s | 0 |
| viewer, no text | rule | 3 | other 5 | 360 | 35% | 234 | 1.6 s | 3.6 s | 0 |
| viewer, `db` | off | 1 | 25 ordinary | 2,130 | 61% | 838 | 2.5 s | 7.9 s | 0 |
| viewer, `db` | off | 1 | other 5 | 407 | 58% | 169 | 4.8 s | 7.3 s | 0 |
| viewer, `db` | owner | 1 | 25 ordinary | 2,138 | 62% | 816 | 4.6 s | 10.7 s | 0 |
| viewer, `db` | owner | 1 | other 5 | 424 | 61% | 166 | 2.9 s | 6.8 s | 0 |
| viewer, `db` | off | 2 | 25 ordinary | 2,182 | 66% | 752 | 3.0 s | 11.6 s | 0 |
| viewer, `db` | off | 2 | other 5 | 402 | 56% | 175 | 4.1 s | 6.6 s | 0 |
| viewer, `db` | owner | 2 | 25 ordinary | 2,102 | 61% | 829 | 3.1 s | 9.1 s | 0 |
| viewer, `db` | owner | 2 | other 5 | 414 | 62% | 157 | 3.2 s | 9.3 s | 0 |
| viewer, `db` | off | 3 | 25 ordinary | 2,137 | 63% | 794 | 4.6 s | 8.4 s | 0 |
| viewer, `db` | off | 3 | other 5 | 396 | 55% | 179 | 1.8 s | 4.6 s | 0 |
| viewer, `db` | owner | 3 | 25 ordinary | 2,163 | 63% | 804 | 2.4 s | 10.9 s | 0 |
| viewer, `db` | owner | 3 | other 5 | 389 | 54% | 178 | 3.9 s | 8.6 s | 0 |

## Setup

The runs used the built server of this branch, its generated clients and an embedded PostgreSQL 16.13 on 6 CPUs, with made-up data and the long history only: 25,000 incidents, 20,000 people, 1,000 teams, 100,045 grants, 100,000 activities, 1,019,804 alerts and 1,000,000 placements. The viewer is in 50 teams. The database locale was `C.utf8`, and `lower('KÖLN')` gave `köln`.

Each round took one minute with 30 consoles, two wake-up subscriptions per console and one committed incident change every second. Control and grouped rounds alternated with the same seeds. Every wake-up and every busy answer drew its own wait, as the console does. No other heavy job ran, and nobody was playing a game. The whole run took 26 minutes.

The test program was a disposable copy outside the repository. Its server differed from the branch in one file, which could write down query plans. That was switched off while the consoles ran. The run dropped its database, and I stopped its PostgreSQL afterwards.

A first short trial stopped before measuring, because its database had the locale `C`. I created the database as `design.md` says and started again. A second trial with few samples then passed and is not part of these numbers.

## Size

Hand-written lines, additions plus deletions, without `openspec/`: 582 code, 2,022 test and 50 docs, together 2,654. The plan was 2,595, and the limit for stopping is 3,540. Generated lines: 417.

The guide now says what a grouped read adds. CI has no timing check.
