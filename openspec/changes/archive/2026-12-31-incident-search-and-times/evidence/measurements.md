# Measurements

Measured on 2026-12-31. All timings are local and informative only. No test checks them.

## Load test

**Result: passed, after one repeat of the long history.** The rule in `design.md` first looks at the control. Every control met both time conditions, so the search case has to meet the same two. No ordinary list may go 30 seconds without an answer, and each of the five search lists needs its first answer within ten seconds. The comparison with three quarters of the control's answers and the condition about `console_read_failed` apply only when a control misses a time condition. The earlier probe in `design.md` was judged in the same way.

| Case | Run | Longest gap of an ordinary list, control / search | Slowest first answer of the other five, control / search | Result |
|---|---|---|---|---|
| Short, viewer | first | 5.2 s / 5.3 s | 1.7 s / 2.2 s | pass |
| Short, admin | first | 4.8 s / 8.0 s | 2.0 s / 3.8 s | pass |
| Long, viewer | first | 6.7 s / 14.6 s | 2.6 s / 3.8 s | pass |
| Long, viewer | repeat | 9.9 s / 14.9 s | 1.9 s / 5.1 s | pass |
| Long, admin | first | 9.7 s / 15.6 s | 1.9 s / 11.8 s | **fail** |
| Long, admin | repeat | 8.2 s / 16.9 s | 4.3 s / 7.8 s | pass |

In the first run with the long history, one search list of the admin waited 11.8 seconds for its first answer. The protocol allows one repeat, so I ran the whole long history again with the same code and the same seeds.

## What readers lose

Searches take answers from the other lists. This table is a comparison and decides nothing. It counts the answers of the 25 ordinary lists in one minute, the middle one of three rounds.

| Case | Run | Control | Five searches | Share |
|---|---|---:|---:|---:|
| Short, viewer | first | 1,308 | 1,191 | 91.1% |
| Short, admin | first | 1,182 | 943 | 79.8% |
| Long, viewer | first | 1,019 | 646 | 63.4% |
| Long, viewer | repeat | 932 | 608 | 65.2% |
| Long, admin | first | 1,038 | 591 | 56.9% |
| Long, admin | repeat | 975 | 559 | 57.3% |

With the long history the loss is larger than in the earlier probe A2, where the long admin case kept 74.2%. Readers notice it. An ordinary list gets a new answer every 2.4 to 2.7 seconds on average, instead of every 1.4 to 1.6. The controls are also faster than in A2, because consoles now wait for a random time before they read.

In the repeat, one search of the admin ended in `console_read_failed` at the usual level.

Other comparison runs, long history and admin, one round each:

| Case | Run | Ordinary answers | Longest gap of an ordinary list | Failed reads, ordinary / search |
|---|---|---:|---|---|
| Usual level, no search | first / repeat | 1,084 / 1,092 | 5.0 s / 6.4 s | 0 / none |
| Usual level, one search | first / repeat | 930 / 847 | 7.4 s / 10.4 s | 0 / 0 |
| Usual level, ten searches, 20 ordinary lists | first / repeat | 287 / 271 | 19.7 s / 22.2 s | 0 / 0 |
| 120,000 firing alerts, no search | first / repeat | 379 / 605 | 17.9 s / 9.1 s | 3, 7 / none |
| 120,000 firing alerts, five searches | first / repeat | 169 / 294 | 40.3 s / 20.8 s | 5, 1 / 4, 5 |

The code stays as it is. The coordinator decided on 2026-12-31 that the guide and the release note name no limit for this.

This is not a guarantee for heavy load. With 120,000 firing alerts, reads fail even without a search. There an ordinary list waited more than 30 seconds in one run, and the slowest first answer of a search took 28.7 and 16.6 seconds.

## Setup

The runs used the built server of this branch, its generated clients and an embedded PostgreSQL 16.13 on 6 CPUs, with made-up data. There were 25,000 incidents, 20,000 people, 1,000 teams, 100,045 grants, 100,000 activities and 120,000 or 1,019,804 alerts with 100,196 or 1,000,000 placements. The viewer is in 50 teams. The database locale was `C.utf8`, and `lower('KÖLN')` gave `köln`.

Each round took one minute with 30 consoles, two wake-up subscriptions per console and one committed incident change every second. Every wake-up and every busy answer drew its own wait from 0 to 1,000 ms, as the console does. Alerts lists read at once. No other heavy job ran, and nobody was playing a game. Both histories of the first run took about 36 minutes, and the repeat took 21.

The test program was a disposable copy outside the repository. Its server differed from the branch in one file, which could write down query plans. That was switched off while the consoles ran. Each run dropped its database afterwards.

## Single calls

Milliseconds from sending the request until the client has decoded the answer, ten calls per case after one warm-up. No call failed or was refused. "None" is a list without text, "Bounds" are both opening times.

| History | Scope | Text | Bounds | Matches | Snapshot median / 95th / max | Feed median / 95th / max | Snapshot bytes |
|---|---|---|---|---:|---|---|---:|
| Short | viewer | none | no | 1,349 | 94 / 104 / 110 | 89 / 117 / 118 | 265,094 |
| Short | viewer | none | yes | 697 | 83 / 100 / 104 | 77 / 85 / 87 | 265,312 |
| Short | viewer | `disk full` | no | 481 | 141 / 159 / 164 | 146 / 170 / 174 | 260,534 |
| Short | viewer | `disk full` | yes | 249 | 151 / 172 / 178 | 140 / 150 / 152 | 135,145 |
| Short | viewer | `rare-9973` | no | 0 | 110 / 121 / 123 | 100 / 105 / 106 | 261 |
| Short | viewer | `rare-9973` | yes | 0 | 67 / 74 / 76 | 69 / 70 / 70 | 261 |
| Short | viewer | `db` | no | 953 | 104 / 107 / 108 | 106 / 113 / 115 | 271,148 |
| Short | viewer | `db` | yes | 480 | 98 / 104 / 107 | 99 / 101 / 101 | 260,128 |
| Short | admin | none | no | 22,728 | 37 / 42 / 42 | 38 / 53 / 55 | 266,144 |
| Short | admin | none | yes | 11,364 | 36 / 39 / 40 | 38 / 41 / 43 | 266,144 |
| Short | admin | `disk full` | no | 8,262 | 143 / 155 / 162 | 144 / 154 / 155 | 272,497 |
| Short | admin | `disk full` | yes | 4,139 | 115 / 120 / 120 | 133 / 146 / 148 | 272,497 |
| Short | admin | `rare-9973` | no | 10 | 127 / 154 / 157 | 129 / 141 / 141 | 5,715 |
| Short | admin | `rare-9973` | yes | 4 | 106 / 108 / 108 | 112 / 130 / 131 | 2,447 |
| Short | admin | `db` | no | 15,837 | 172 / 178 / 178 | 168 / 176 / 176 | 272,156 |
| Short | admin | `db` | yes | 7,727 | 136 / 146 / 148 | 144 / 166 / 174 | 272,155 |
| Long, first run | viewer | none | no | 1,349 | 85 / 115 / 127 | 89 / 105 / 108 | 265,595 |
| Long, first run | viewer | none | yes | 697 | 82 / 86 / 88 | 78 / 83 / 84 | 265,813 |
| Long, first run | viewer | `disk full` | no | 1,349 | 367 / 386 / 395 | 343 / 409 / 429 | 272,229 |
| Long, first run | viewer | `disk full` | yes | 697 | 331 / 369 / 385 | 341 / 388 / 389 | 272,214 |
| Long, first run | viewer | `rare-9973` | no | 6 | 277 / 287 / 288 | 253 / 272 / 274 | 3,460 |
| Long, first run | viewer | `rare-9973` | yes | 3 | 236 / 243 / 245 | 250 / 261 / 263 | 1,855 |
| Long, first run | viewer | `db` | no | 1,349 | 437 / 465 / 484 | 462 / 507 / 510 | 272,021 |
| Long, first run | viewer | `db` | yes | 697 | 420 / 435 / 435 | 381 / 420 / 424 | 272,006 |
| Long, first run | admin | none | no | 22,728 | 54 / 60 / 60 | 48 / 51 / 52 | 266,645 |
| Long, first run | admin | none | yes | 11,364 | 47 / 50 / 51 | 50 / 57 / 60 | 266,645 |
| Long, first run | admin | `disk full` | no | 22,728 | 310 / 333 / 341 | 307 / 327 / 331 | 272,833 |
| Long, first run | admin | `disk full` | yes | 11,364 | 272 / 278 / 278 | 278 / 292 / 301 | 272,833 |
| Long, first run | admin | `rare-9973` | no | 87 | 231 / 236 / 236 | 240 / 276 / 297 | 47,466 |
| Long, first run | admin | `rare-9973` | yes | 45 | 225 / 235 / 239 | 239 / 272 / 279 | 24,696 |
| Long, first run | admin | `db` | no | 22,728 | 612 / 779 / 831 | 533 / 582 / 586 | 272,623 |
| Long, first run | admin | `db` | yes | 11,364 | 482 / 520 / 529 | 502 / 528 / 540 | 272,623 |
| Long, repeat | viewer | none | no | 1,349 | 76 / 99 / 105 | 78 / 87 / 88 | 265,595 |
| Long, repeat | viewer | none | yes | 697 | 67 / 80 / 81 | 66 / 71 / 71 | 265,813 |
| Long, repeat | viewer | `disk full` | no | 1,349 | 345 / 402 / 406 | 286 / 322 / 335 | 272,229 |
| Long, repeat | viewer | `disk full` | yes | 697 | 285 / 347 / 362 | 297 / 312 / 315 | 272,214 |
| Long, repeat | viewer | `rare-9973` | no | 6 | 241 / 264 / 266 | 272 / 294 / 299 | 3,460 |
| Long, repeat | viewer | `rare-9973` | yes | 3 | 289 / 322 / 323 | 253 / 303 / 307 | 1,855 |
| Long, repeat | viewer | `db` | no | 1,349 | 420 / 504 / 528 | 410 / 426 / 432 | 272,021 |
| Long, repeat | viewer | `db` | yes | 697 | 368 / 390 / 393 | 387 / 431 / 435 | 272,006 |
| Long, repeat | admin | none | no | 22,728 | 63 / 69 / 72 | 61 / 66 / 67 | 266,645 |
| Long, repeat | admin | none | yes | 11,364 | 57 / 63 / 63 | 73 / 80 / 81 | 266,645 |
| Long, repeat | admin | `disk full` | no | 22,728 | 376 / 401 / 410 | 408 / 434 / 434 | 272,833 |
| Long, repeat | admin | `disk full` | yes | 11,364 | 391 / 459 / 462 | 377 / 400 / 402 | 272,833 |
| Long, repeat | admin | `rare-9973` | no | 87 | 276 / 289 / 295 | 233 / 255 / 256 | 47,466 |
| Long, repeat | admin | `rare-9973` | yes | 45 | 206 / 212 / 213 | 204 / 206 / 206 | 24,696 |
| Long, repeat | admin | `db` | no | 22,728 | 356 / 370 / 371 | 356 / 377 / 381 | 272,623 |
| Long, repeat | admin | `db` | yes | 11,364 | 316 / 329 / 331 | 335 / 382 / 388 | 272,623 |

With the long history, a call with text takes about 3 to 11 times as long as the same call without text. No answer is larger than 273 kB.

## Query plans

I recorded the executed plans with `EXPLAIN (ANALYZE, BUFFERS)`. JIT was not used. The statement that finds the matches takes most of the time of a search.

| History | Reader | `disk full` | `rare-9973` | `db` |
|---|---|---:|---:|---:|
| Short | viewer | 97 ms | 90 ms | 102 ms |
| Short | admin | 152 ms | 128 ms | 182 ms |
| Long, first / repeat | viewer | 211 / 250 ms | 172 / 226 ms | 276 / 369 ms |
| Long, first / repeat | admin | 285 / 468 ms | 220 / 257 ms | 387 / 438 ms |

The rights are applied first. The viewer's statement keeps 1,349 incidents, the admin's 22,728, and only those can match. PostgreSQL still reads all alerts and all placements once, with two extra workers in the long history. A search by a viewer with few incidents therefore also takes longer when the history is long. The searches of the admin write up to 14 MB to temporary files.

## Many searches at once

Searches for `disk full` by an admin. The server runs two list reads at a time and refuses the rest with `console_read_busy`, as before. No search failed for another reason.

| History | Searches | Start | Answered | Refused | Median / 95th / max, ms |
|---|---:|---|---:|---:|---|
| Short | 25 | over ten seconds | 25 | 0 | 146 / 161 / 163 |
| Short | 25 | together | 2 | 23 | 259 / 262 / 262 |
| Short | 100 | over ten seconds | 100 | 0 | 147 / 158 / 200 |
| Short | 100 | together | 2 | 98 | 244 / 247 / 248 |
| Long, first run | 25 | over ten seconds | 25 | 0 | 430 / 476 / 516 |
| Long, first run | 25 | together | 2 | 23 | 642 / 648 / 648 |
| Long, first run | 100 | over ten seconds | 40 | 60 | 448 / 483 / 494 |
| Long, first run | 100 | together | 2 | 98 | 586 / 603 / 605 |
| Long, repeat | 25 | over ten seconds | 25 | 0 | 371 / 493 / 653 |
| Long, repeat | 25 | together | 2 | 23 | 517 / 534 / 536 |
| Long, repeat | 100 | over ten seconds | 45 | 55 | 410 / 464 / 520 |
| Long, repeat | 100 | together | 2 | 98 | 553 / 570 / 572 |

## All rounds

"Other" are the five lists that search in the search case. Gaps and first answers are the longest of all lists in the row.

| History | Scope | Level | Searches | Round | Lists | Wake-ups | Reads after a wake-up | Attempts | Busy | Answers | Slowest first answer, ms | Longest gap, ms | Failed |
|---|---|---|---:|---:|---|---:|---:|---:|---|---:|---:|---:|---:|
| Short | viewer | usual | 0 | 1 | ordinary × 25 | 1,491 | 1,184 | 1,699 | 400 (23.5%) | 1,297 | 1,322 | 4,017 | 0 |
| Short | viewer | usual | 0 | 1 | alerts × 30 | 1,789 | 0 | 1,969 | 0 (0.0%) | 1,969 | 176 | 1,084 | 0 |
| Short | viewer | usual | 0 | 1 | other × 5 | 298 | 239 | 338 | 75 (22.2%) | 263 | 1,675 | 2,911 | 0 |
| Short | viewer | usual | 5 | 1 | ordinary × 25 | 1,491 | 1,089 | 1,842 | 636 (34.5%) | 1,206 | 2,217 | 4,571 | 0 |
| Short | viewer | usual | 5 | 1 | alerts × 30 | 1,787 | 0 | 1,967 | 0 (0.0%) | 1,967 | 39 | 1,114 | 0 |
| Short | viewer | usual | 5 | 1 | search × 5 | 296 | 224 | 345 | 101 (29.3%) | 243 | 753 | 4,598 | 0 |
| Short | viewer | usual | 0 | 2 | ordinary × 25 | 1,492 | 1,199 | 1,705 | 384 (22.5%) | 1,321 | 1,008 | 5,170 | 0 |
| Short | viewer | usual | 0 | 2 | alerts × 30 | 1,790 | 0 | 1,970 | 0 (0.0%) | 1,970 | 41 | 1,157 | 0 |
| Short | viewer | usual | 0 | 2 | other × 5 | 298 | 236 | 343 | 85 (24.8%) | 258 | 912 | 2,779 | 0 |
| Short | viewer | usual | 5 | 2 | ordinary × 25 | 1,492 | 1,085 | 1,828 | 637 (34.8%) | 1,191 | 1,197 | 5,327 | 0 |
| Short | viewer | usual | 5 | 2 | alerts × 30 | 1,790 | 0 | 1,970 | 0 (0.0%) | 1,970 | 39 | 1,108 | 0 |
| Short | viewer | usual | 5 | 2 | search × 5 | 298 | 230 | 355 | 98 (27.6%) | 256 | 2,182 | 3,399 | 0 |
| Short | viewer | usual | 0 | 3 | ordinary × 25 | 1,478 | 1,190 | 1,698 | 389 (22.9%) | 1,308 | 1,873 | 4,267 | 0 |
| Short | viewer | usual | 0 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 56 | 1,084 | 0 |
| Short | viewer | usual | 0 | 3 | other × 5 | 295 | 245 | 335 | 68 (20.3%) | 266 | 1,580 | 2,842 | 0 |
| Short | viewer | usual | 5 | 3 | ordinary × 25 | 1,478 | 1,002 | 1,862 | 760 (40.8%) | 1,102 | 1,243 | 4,389 | 0 |
| Short | viewer | usual | 5 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 48 | 1,327 | 0 |
| Short | viewer | usual | 5 | 3 | search × 5 | 295 | 200 | 376 | 156 (41.5%) | 218 | 729 | 3,867 | 0 |
| Short | admin | usual | 0 | 1 | ordinary × 25 | 1,491 | 1,108 | 1,776 | 551 (31.0%) | 1,225 | 1,291 | 4,483 | 0 |
| Short | admin | usual | 0 | 1 | alerts × 30 | 1,788 | 0 | 1,968 | 0 (0.0%) | 1,968 | 112 | 1,221 | 0 |
| Short | admin | usual | 0 | 1 | other × 5 | 297 | 220 | 352 | 114 (32.4%) | 238 | 1,623 | 3,768 | 0 |
| Short | admin | usual | 5 | 1 | ordinary × 25 | 1,491 | 856 | 2,023 | 1,083 (53.5%) | 940 | 2,196 | 8,031 | 0 |
| Short | admin | usual | 5 | 1 | alerts × 30 | 1,787 | 0 | 1,967 | 0 (0.0%) | 1,967 | 63 | 1,168 | 0 |
| Short | admin | usual | 5 | 1 | search × 5 | 297 | 166 | 399 | 210 (52.6%) | 187 | 878 | 4,994 | 0 |
| Short | admin | usual | 0 | 2 | ordinary × 25 | 1,490 | 1,055 | 1,808 | 646 (35.7%) | 1,160 | 3,063 | 4,787 | 0 |
| Short | admin | usual | 0 | 2 | alerts × 30 | 1,788 | 0 | 1,968 | 0 (0.0%) | 1,968 | 88 | 1,163 | 0 |
| Short | admin | usual | 0 | 2 | other × 5 | 298 | 206 | 366 | 135 (36.9%) | 231 | 1,399 | 4,759 | 0 |
| Short | admin | usual | 5 | 2 | ordinary × 25 | 1,492 | 899 | 1,977 | 993 (50.2%) | 983 | 2,585 | 7,342 | 0 |
| Short | admin | usual | 5 | 2 | alerts × 30 | 1,790 | 0 | 1,970 | 0 (0.0%) | 1,970 | 60 | 1,132 | 0 |
| Short | admin | usual | 5 | 2 | search × 5 | 298 | 166 | 382 | 199 (52.1%) | 183 | 2,678 | 6,437 | 0 |
| Short | admin | usual | 0 | 3 | ordinary × 25 | 1,478 | 1,074 | 1,811 | 627 (34.6%) | 1,182 | 2,183 | 4,046 | 0 |
| Short | admin | usual | 0 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 78 | 1,136 | 0 |
| Short | admin | usual | 0 | 3 | other × 5 | 295 | 218 | 343 | 107 (31.2%) | 236 | 2,010 | 3,424 | 0 |
| Short | admin | usual | 5 | 3 | ordinary × 25 | 1,478 | 862 | 2,012 | 1,069 (53.1%) | 943 | 2,391 | 7,293 | 0 |
| Short | admin | usual | 5 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 92 | 1,128 | 0 |
| Short | admin | usual | 5 | 3 | search × 5 | 295 | 181 | 390 | 192 (49.2%) | 196 | 3,816 | 5,867 | 0 |
| Long, first run | viewer | usual | 0 | 1 | ordinary × 25 | 1,493 | 904 | 2,012 | 1,021 (50.7%) | 990 | 2,536 | 6,695 | 0 |
| Long, first run | viewer | usual | 0 | 1 | alerts × 30 | 1,790 | 0 | 1,970 | 0 (0.0%) | 1,970 | 305 | 1,199 | 0 |
| Long, first run | viewer | usual | 0 | 1 | other × 5 | 299 | 162 | 399 | 220 (55.1%) | 179 | 1,940 | 5,950 | 0 |
| Long, first run | viewer | usual | 5 | 1 | ordinary × 25 | 1,491 | 615 | 2,256 | 1,579 (70.0%) | 675 | 2,011 | 10,510 | 0 |
| Long, first run | viewer | usual | 5 | 1 | alerts × 30 | 1,787 | 0 | 1,967 | 0 (0.0%) | 1,967 | 79 | 1,273 | 0 |
| Long, first run | viewer | usual | 5 | 1 | search × 5 | 296 | 128 | 442 | 303 (68.6%) | 139 | 2,796 | 6,156 | 0 |
| Long, first run | viewer | usual | 0 | 2 | ordinary × 25 | 1,493 | 924 | 1,975 | 956 (48.4%) | 1,019 | 4,003 | 5,887 | 0 |
| Long, first run | viewer | usual | 0 | 2 | alerts × 30 | 1,791 | 0 | 1,971 | 0 (0.0%) | 1,971 | 132 | 1,208 | 0 |
| Long, first run | viewer | usual | 0 | 2 | other × 5 | 298 | 191 | 386 | 175 (45.3%) | 210 | 2,581 | 3,949 | 0 |
| Long, first run | viewer | usual | 5 | 2 | ordinary × 25 | 1,492 | 595 | 2,247 | 1,600 (71.2%) | 646 | 5,356 | 11,561 | 0 |
| Long, first run | viewer | usual | 5 | 2 | alerts × 30 | 1,790 | 0 | 1,970 | 0 (0.0%) | 1,970 | 77 | 1,284 | 0 |
| Long, first run | viewer | usual | 5 | 2 | search × 5 | 298 | 124 | 432 | 298 (69.0%) | 134 | 3,817 | 8,569 | 0 |
| Long, first run | viewer | usual | 0 | 3 | ordinary × 25 | 1,478 | 965 | 1,909 | 842 (44.1%) | 1,066 | 3,094 | 5,825 | 0 |
| Long, first run | viewer | usual | 0 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 381 | 1,152 | 0 |
| Long, first run | viewer | usual | 0 | 3 | other × 5 | 295 | 188 | 384 | 181 (47.1%) | 203 | 2,248 | 4,456 | 0 |
| Long, first run | viewer | usual | 5 | 3 | ordinary × 25 | 1,478 | 508 | 2,289 | 1,729 (75.5%) | 558 | 5,539 | 14,607 | 0 |
| Long, first run | viewer | usual | 5 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 116 | 1,316 | 0 |
| Long, first run | viewer | usual | 5 | 3 | search × 5 | 295 | 118 | 448 | 323 (72.1%) | 125 | 3,822 | 11,497 | 0 |
| Long, first run | admin | usual | 0 | 1 | ordinary × 25 | 1,491 | 944 | 1,922 | 883 (45.9%) | 1,038 | 2,493 | 9,654 | 0 |
| Long, first run | admin | usual | 0 | 1 | alerts × 30 | 1,788 | 0 | 1,968 | 0 (0.0%) | 1,968 | 164 | 1,235 | 0 |
| Long, first run | admin | usual | 0 | 1 | other × 5 | 297 | 196 | 371 | 150 (40.4%) | 220 | 1,037 | 3,827 | 0 |
| Long, first run | admin | usual | 5 | 1 | ordinary × 25 | 1,491 | 494 | 2,332 | 1,791 (76.8%) | 541 | 14,802 | 15,636 | 0 |
| Long, first run | admin | usual | 5 | 1 | alerts × 30 | 1,788 | 0 | 1,968 | 0 (0.0%) | 1,968 | 208 | 1,433 | 0 |
| Long, first run | admin | usual | 5 | 1 | search × 5 | 298 | 92 | 444 | 341 (76.8%) | 102 | 11,808 | 11,808 | 0 |
| Long, first run | admin | usual | 0 | 2 | ordinary × 25 | 1,493 | 933 | 1,965 | 949 (48.3%) | 1,016 | 2,524 | 7,433 | 0 |
| Long, first run | admin | usual | 0 | 2 | alerts × 30 | 1,791 | 0 | 1,971 | 0 (0.0%) | 1,971 | 93 | 1,130 | 0 |
| Long, first run | admin | usual | 0 | 2 | other × 5 | 298 | 178 | 392 | 193 (49.2%) | 199 | 1,883 | 4,635 | 0 |
| Long, first run | admin | usual | 5 | 2 | ordinary × 25 | 1,492 | 566 | 2,252 | 1,627 (72.2%) | 625 | 9,196 | 10,330 | 0 |
| Long, first run | admin | usual | 5 | 2 | alerts × 30 | 1,790 | 0 | 1,970 | 0 (0.0%) | 1,970 | 304 | 1,399 | 0 |
| Long, first run | admin | usual | 5 | 2 | search × 5 | 298 | 122 | 426 | 291 (68.3%) | 133 | 3,250 | 8,394 | 0 |
| Long, first run | admin | usual | 0 | 3 | ordinary × 25 | 1,478 | 983 | 1,900 | 816 (42.9%) | 1,084 | 2,892 | 5,373 | 0 |
| Long, first run | admin | usual | 0 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 91 | 1,159 | 0 |
| Long, first run | admin | usual | 0 | 3 | other × 5 | 295 | 195 | 359 | 144 (40.1%) | 215 | 1,751 | 4,519 | 0 |
| Long, first run | admin | usual | 5 | 3 | ordinary × 25 | 1,478 | 540 | 2,296 | 1,704 (74.2%) | 591 | 7,667 | 10,001 | 0 |
| Long, first run | admin | usual | 5 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 109 | 1,218 | 0 |
| Long, first run | admin | usual | 5 | 3 | search × 5 | 295 | 128 | 422 | 282 (66.8%) | 140 | 2,512 | 11,435 | 0 |
| Long, first run | admin | usual | 0 | 4 | ordinary × 25 | 1,498 | 980 | 1,868 | 784 (42.0%) | 1,084 | 1,960 | 5,002 | 0 |
| Long, first run | admin | usual | 0 | 4 | alerts × 30 | 1,797 | 0 | 1,977 | 0 (0.0%) | 1,977 | 38 | 1,192 | 0 |
| Long, first run | admin | usual | 0 | 4 | other × 5 | 299 | 198 | 375 | 160 (42.7%) | 214 | 1,047 | 4,781 | 0 |
| Long, first run | admin | usual | 1 | 4 | ordinary × 25 | 1,497 | 853 | 2,018 | 1,086 (53.8%) | 930 | 4,434 | 7,448 | 0 |
| Long, first run | admin | usual | 1 | 4 | alerts × 30 | 1,796 | 0 | 1,976 | 0 (0.0%) | 1,976 | 156 | 1,189 | 0 |
| Long, first run | admin | usual | 1 | 4 | other × 4 | 239 | 136 | 315 | 165 (52.4%) | 150 | 2,509 | 5,500 | 0 |
| Long, first run | admin | usual | 1 | 4 | search × 1 | 60 | 35 | 76 | 38 (50.0%) | 38 | 1,638 | 3,363 | 0 |
| Long, first run | admin | usual | 10 | 4 | search × 10 | 598 | 147 | 956 | 796 (83.3%) | 158 | 15,144 | 24,481 | 0 |
| Long, first run | admin | usual | 10 | 4 | alerts × 30 | 1,797 | 0 | 1,977 | 0 (0.0%) | 1,977 | 223 | 1,365 | 0 |
| Long, first run | admin | usual | 10 | 4 | ordinary × 20 | 1,199 | 258 | 1,976 | 1,689 (85.5%) | 287 | 19,711 | 19,711 | 0 |
| Long, first run | admin | heavy | 0 | 5 | ordinary × 25 | 1,125 | 629 | 938 | 556 (59.3%) | 379 | 7,015 | 17,911 | 3 |
| Long, first run | admin | heavy | 0 | 5 | alerts × 30 | 1,335 | 0 | 1,086 | 0 (0.0%) | 1,086 | 4,544 | 8,096 | 0 |
| Long, first run | admin | heavy | 0 | 5 | other × 5 | 225 | 134 | 204 | 112 (54.9%) | 91 | 6,924 | 10,891 | 0 |
| Long, first run | admin | heavy | 5 | 5 | ordinary × 25 | 921 | 432 | 876 | 701 (80.0%) | 169 | 28,843 | 40,270 | 5 |
| Long, first run | admin | heavy | 5 | 5 | alerts × 30 | 1,097 | 0 | 893 | 0 (0.0%) | 893 | 7,074 | 8,310 | 0 |
| Long, first run | admin | heavy | 5 | 5 | search × 5 | 185 | 99 | 158 | 117 (74.1%) | 36 | 28,695 | 28,695 | 4 |
| Long, repeat | viewer | usual | 0 | 1 | ordinary × 25 | 1,491 | 850 | 2,028 | 1,095 (54.0%) | 932 | 6,419 | 7,444 | 0 |
| Long, repeat | viewer | usual | 0 | 1 | alerts × 30 | 1,789 | 0 | 1,969 | 0 (0.0%) | 1,969 | 334 | 1,263 | 0 |
| Long, repeat | viewer | usual | 0 | 1 | other × 5 | 298 | 167 | 394 | 212 (53.8%) | 182 | 1,937 | 7,014 | 0 |
| Long, repeat | viewer | usual | 5 | 1 | ordinary × 25 | 1,491 | 536 | 2,274 | 1,688 (74.2%) | 584 | 10,348 | 14,930 | 0 |
| Long, repeat | viewer | usual | 5 | 1 | alerts × 30 | 1,788 | 0 | 1,968 | 0 (0.0%) | 1,968 | 430 | 1,355 | 0 |
| Long, repeat | viewer | usual | 5 | 1 | search × 5 | 297 | 130 | 420 | 283 (67.4%) | 137 | 3,297 | 5,811 | 0 |
| Long, repeat | viewer | usual | 0 | 2 | ordinary × 25 | 1,493 | 923 | 1,985 | 961 (48.4%) | 1,022 | 4,242 | 5,103 | 0 |
| Long, repeat | viewer | usual | 0 | 2 | alerts × 30 | 1,791 | 0 | 1,971 | 0 (0.0%) | 1,971 | 82 | 1,183 | 0 |
| Long, repeat | viewer | usual | 0 | 2 | other × 5 | 298 | 180 | 387 | 190 (49.1%) | 197 | 1,821 | 6,762 | 0 |
| Long, repeat | viewer | usual | 5 | 2 | ordinary × 25 | 1,493 | 566 | 2,286 | 1,656 (72.4%) | 629 | 6,592 | 12,026 | 0 |
| Long, repeat | viewer | usual | 5 | 2 | alerts × 30 | 1,791 | 0 | 1,971 | 0 (0.0%) | 1,971 | 83 | 1,262 | 0 |
| Long, repeat | viewer | usual | 5 | 2 | search × 5 | 298 | 135 | 423 | 278 (65.7%) | 144 | 2,033 | 10,450 | 0 |
| Long, repeat | viewer | usual | 0 | 3 | ordinary × 25 | 1,478 | 782 | 2,095 | 1,235 (58.9%) | 859 | 1,796 | 9,935 | 0 |
| Long, repeat | viewer | usual | 0 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 67 | 1,536 | 0 |
| Long, repeat | viewer | usual | 0 | 3 | other × 5 | 295 | 164 | 391 | 212 (54.2%) | 178 | 1,682 | 7,856 | 0 |
| Long, repeat | viewer | usual | 5 | 3 | ordinary × 25 | 1,478 | 570 | 2,192 | 1,583 (72.2%) | 608 | 3,769 | 12,133 | 0 |
| Long, repeat | viewer | usual | 5 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 102 | 2,079 | 0 |
| Long, repeat | viewer | usual | 5 | 3 | search × 5 | 295 | 121 | 422 | 293 (69.4%) | 128 | 5,051 | 11,408 | 0 |
| Long, repeat | admin | usual | 0 | 1 | ordinary × 25 | 1,491 | 825 | 2,039 | 1,135 (55.7%) | 902 | 2,903 | 8,225 | 0 |
| Long, repeat | admin | usual | 0 | 1 | alerts × 30 | 1,788 | 0 | 1,968 | 0 (0.0%) | 1,968 | 137 | 1,363 | 0 |
| Long, repeat | admin | usual | 0 | 1 | other × 5 | 297 | 172 | 383 | 197 (51.4%) | 186 | 1,845 | 5,356 | 0 |
| Long, repeat | admin | usual | 5 | 1 | ordinary × 25 | 1,491 | 480 | 2,313 | 1,798 (77.7%) | 515 | 4,724 | 16,878 | 0 |
| Long, repeat | admin | usual | 5 | 1 | alerts × 30 | 1,788 | 0 | 1,968 | 0 (0.0%) | 1,968 | 302 | 1,442 | 0 |
| Long, repeat | admin | usual | 5 | 1 | search × 5 | 298 | 110 | 429 | 313 (73.0%) | 113 | 7,832 | 9,501 | 1 |
| Long, repeat | admin | usual | 0 | 2 | ordinary × 25 | 1,490 | 902 | 1,994 | 1,017 (51.0%) | 975 | 3,137 | 6,771 | 0 |
| Long, repeat | admin | usual | 0 | 2 | alerts × 30 | 1,788 | 0 | 1,968 | 0 (0.0%) | 1,968 | 128 | 1,268 | 0 |
| Long, repeat | admin | usual | 0 | 2 | other × 5 | 298 | 176 | 398 | 205 (51.5%) | 193 | 4,269 | 5,436 | 0 |
| Long, repeat | admin | usual | 5 | 2 | ordinary × 25 | 1,493 | 513 | 2,278 | 1,718 (75.4%) | 559 | 6,674 | 15,253 | 0 |
| Long, repeat | admin | usual | 5 | 2 | alerts × 30 | 1,790 | 0 | 1,970 | 0 (0.0%) | 1,970 | 183 | 1,397 | 0 |
| Long, repeat | admin | usual | 5 | 2 | search × 5 | 298 | 114 | 435 | 310 (71.3%) | 124 | 4,755 | 11,386 | 0 |
| Long, repeat | admin | usual | 0 | 3 | ordinary × 25 | 1,478 | 1,050 | 1,821 | 655 (36.0%) | 1,164 | 5,011 | 5,011 | 0 |
| Long, repeat | admin | usual | 0 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 152 | 1,106 | 0 |
| Long, repeat | admin | usual | 0 | 3 | other × 5 | 295 | 204 | 355 | 130 (36.6%) | 225 | 3,740 | 3,740 | 0 |
| Long, repeat | admin | usual | 5 | 3 | ordinary × 25 | 1,478 | 572 | 2,269 | 1,651 (72.8%) | 618 | 6,518 | 10,099 | 0 |
| Long, repeat | admin | usual | 5 | 3 | alerts × 30 | 1,773 | 0 | 1,953 | 0 (0.0%) | 1,953 | 118 | 1,305 | 0 |
| Long, repeat | admin | usual | 5 | 3 | search × 5 | 295 | 116 | 423 | 294 (69.5%) | 127 | 4,588 | 7,391 | 0 |
| Long, repeat | admin | usual | 0 | 4 | ordinary × 25 | 1,498 | 1,000 | 1,844 | 751 (40.7%) | 1,092 | 2,163 | 6,448 | 0 |
| Long, repeat | admin | usual | 0 | 4 | alerts × 30 | 1,797 | 0 | 1,977 | 0 (0.0%) | 1,977 | 63 | 1,281 | 0 |
| Long, repeat | admin | usual | 0 | 4 | other × 5 | 299 | 204 | 353 | 136 (38.5%) | 217 | 1,773 | 4,706 | 0 |
| Long, repeat | admin | usual | 1 | 4 | ordinary × 25 | 1,497 | 771 | 2,094 | 1,245 (59.5%) | 847 | 3,206 | 10,350 | 0 |
| Long, repeat | admin | usual | 1 | 4 | alerts × 30 | 1,796 | 0 | 1,976 | 0 (0.0%) | 1,976 | 80 | 1,372 | 0 |
| Long, repeat | admin | usual | 1 | 4 | other × 4 | 239 | 125 | 319 | 182 (57.1%) | 137 | 564 | 5,326 | 0 |
| Long, repeat | admin | usual | 1 | 4 | search × 1 | 60 | 35 | 71 | 31 (43.7%) | 40 | 2,315 | 3,143 | 0 |
| Long, repeat | admin | usual | 10 | 4 | search × 10 | 598 | 153 | 951 | 789 (83.0%) | 160 | 13,156 | 18,848 | 0 |
| Long, repeat | admin | usual | 10 | 4 | alerts × 30 | 1,796 | 0 | 1,976 | 0 (0.0%) | 1,976 | 138 | 1,280 | 0 |
| Long, repeat | admin | usual | 10 | 4 | ordinary × 20 | 1,199 | 258 | 1,941 | 1,670 (86.0%) | 271 | 10,930 | 22,248 | 0 |
| Long, repeat | admin | heavy | 0 | 5 | ordinary × 25 | 1,118 | 674 | 1,110 | 497 (44.8%) | 605 | 6,562 | 9,077 | 7 |
| Long, repeat | admin | heavy | 0 | 5 | alerts × 30 | 1,338 | 0 | 1,278 | 0 (0.0%) | 1,278 | 4,924 | 6,827 | 0 |
| Long, repeat | admin | heavy | 0 | 5 | other × 5 | 224 | 135 | 224 | 101 (45.1%) | 122 | 6,108 | 7,967 | 0 |
| Long, repeat | admin | heavy | 5 | 5 | ordinary × 25 | 1,118 | 521 | 1,192 | 897 (75.3%) | 294 | 15,163 | 20,805 | 1 |
| Long, repeat | admin | heavy | 5 | 5 | alerts × 30 | 1,339 | 0 | 1,089 | 0 (0.0%) | 1,089 | 6,139 | 7,598 | 0 |
| Long, repeat | admin | heavy | 5 | 5 | search × 5 | 225 | 114 | 216 | 153 (70.8%) | 56 | 16,637 | 19,035 | 5 |

## Size

The owner was asked on 2026-12-31: "Correlia: may search and opening times grow to 5,000 lines, with everything you approved kept?" The answer was: "Yes, up to 5,000". The plan expected 3,485 lines and had a limit of 4,000.

The change has 2,265 hand-written lines of code and 2,586 of tests and scripts, 4,851 in total. This counts added and removed lines against `main` at `f7c1fceb`. Another 647 lines are generated. The time and text fields took most of the extra lines.
