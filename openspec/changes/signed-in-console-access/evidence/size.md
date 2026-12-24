# Size against the plan

The build passed the plan's size limit of about 4,000 lines. The owner was asked on 2026-12-24 whether to split the change and answered "Keep it whole". It stays one pull request. The answer does not allow anything beyond the plan.

The numbers are lines added plus lines deleted against `1d9e9130`, as in `coverage.md`. They leave out documents, planning files and generated code. The last column ignores lines that only changed their indentation.

| Work | Estimate | Built | Built / estimate | Without re-indentation |
|---|---:|---:|---:|---:|
| Dispatch and endpoint admission, code | 190 | 268 | 1.4 | 248 |
| Dispatch and endpoint admission, tests | 430 | 1,028 | 2.4 | 1,028 |
| Live authority and races, code | 160 | 195 | 1.2 | 195 |
| Live authority and races, tests | 320 | 424 | 1.3 | 404 |
| Flutter identity, recovery and lists, code | 270 | 806 | 3.0 | 518 |
| Flutter identity, recovery and lists, tests | 500 | 551 | 1.1 | 525 |
| Native tools and demo, code | 235 | 346 | 1.5 | 296 |
| Native tools and demo, tests | 315 | 531 | 1.7 | 507 |
| Other DB and child readers, tests | 635 | 332 | 0.5 | 270 |
| Evaluation and real browsers, tests | 490 | 245 | 0.5 | 231 |
| All code | 855 | 1,615 | 1.9 | 1,257 |
| All tests | 2,690 | 3,111 | 1.2 | 2,965 |
| Total | 3,545 | 4,726 | 1.3 | 4,222 |

Lines added alone are 3,682. The tasks and groups did not grow: 19 tasks in 6 groups. The change adds no table, migration, background job, lock, process or setting.

The total passed 4,000 with group 5. It was 3,616 after group 4 and 4,479 after group 5. Three areas had passed half again their estimate by then, the first in group 2. The builder noticed at the final recount and stopped there, which was later than the plan asks.

The largest overrun in tests is `call_access_e2e_test.dart` with 577 lines. It asks every registered call as nobody, viewer, operator and admin. The largest overrun in code is `correlia_flutter/lib/main.dart`, where much of the difference is existing code that moved one level in.

The fixes after code review round 1 add 145 lines, about three quarters of them tests. The total is then 4,871.
