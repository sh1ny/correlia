# Load measurements

Run on 28 and 29 December 2026 with real API calls. Two single calls miss their goal in both full runs: each feed while 100,000 hidden entries are held back by an older transaction. Three more incident pages landed on both sides of the 150 ms goal. Everything else with a goal met it. When 100 consoles ask at the same instant, incident lists arrive 8.4 seconds late at p95. At 120,000 firing alerts, 100 consoles overload one server. On 29 December 2026 the owner was asked whether this part can go ahead with these results and answered "Yes, fix the two later". The index for the incident feed is [issue 191](https://github.com/sh1ny/correlia/issues/191) and the random delay in the console is [issue 190](https://github.com/sh1ny/correlia/issues/190).

## Machine and method

- Intel Core i7-13700K, WSL2 with 6 processors and 15.6 GiB of memory, Linux 6.18.33.2. PostgreSQL 16.13, embedded, with Serverpod's settings. One API process, one database, one test process, all on this machine.
- `correlia_server/test/load/team_scope_load_test.dart` ran with `CORRELIA_TEAM_LOAD=full`. No test checks a time.
- Each single call was warmed once, then timed 30 times one after another, through the generated client with a signed-in session. The times include admission, the commit and decoding. They exclude the fixture and drawing. The two write cases gave each call a new request ID, and their effects were checked afterwards.
- 1,000 teams, 20,000 people with 100,045 roles, 25,000 incidents, a million placements over 1,019,804 alerts and 100,000 activity entries for each feed case. The reader is an installation viewer with 50 teams and operates 25 of them. The complete reader list at 2,000 firing alerts holds 403 alerts. At 120,000 firing the reader may read 24,073, so their list is partial. A separate Dart calculation of the readable IDs gave the same two sets.
- The fixture has no correlation rules. The cost of decoding rules in the incident snapshot is therefore not in these numbers.
- The fixture does not refresh planner statistics after each bulk insert. The section on the missed goals shows what that changes.
- The whole measurement ran twice. The tables show the first run, on a quiet machine. During the second, a program on Windows used part of the processor: 24% to 96% of it was busy, this test included. The second run's p95 is given wherever it changes a verdict.

## Single calls against their goals

Milliseconds, 30 calls each, no error and no timeout in any case.

| Case | Who | p50 | p95 | Goal, p95 | KiB |
|---|---|---:|---:|---:|---:|
| Alerts snapshot, 2,000 firing | Reader | 21.7 | 47.6 | 250 | 112 |
| | Admin | 21.3 | 23.5 | 250 | 139 |
| First 500 incidents with totals | Reader | 51.0 | 56.4 | 100 | 180 |
| | Admin | 42.4 | 46.5 | 100 | 181 |
| First 50 of 200 members | Reader | 13.6 | 19.3 | 50 | 15 |
| 200 incident entries | Reader | 105.5 | 124.2 | 150 | 309 |
| | Admin | 122.6 | 133.9 | 150 | 309 |
| 200 alert entries | Reader | 20.4 | 54.1 | 300 | 58 |
| | Admin | 10.3 | 11.2 | 300 | 57 |
| Acknowledge | Team operator | 14.2 | 18.7 | 100 | 0.1 |
| Merge with 200 members | Team operator | 43.1 | 49.8 | 250 | 0.1 |

The second run agreed with every verdict in this table except one: 200 incident entries for an admin took 119.2 / 159.8 ms, with one call at 301 ms. The other p95 values were between 18 and 79 ms, and 129.4 ms for the same page as the reader.

Reported without a goal: a later member page 12.8 / 14.3, a refresh of incident details 18.8 / 22.8 and a page of private notes 4.3 / 5.1.

## Hidden and held entries

| Case, 100,000 entries | Incidents p50 / p95 | Alerts p50 / p95 |
|---|---:|---:|
| Hidden entries before ten readable ones | 135.5 / 149.6 | 307.8 / 349.6 |
| The next poll, after that jump | 84.8 / 114.1 | 9.7 / 14.0 |
| Hidden entries held back by an older transaction, on **every** poll | 152.3 / **165.2** | 358.4 / **396.1** |

- The first row is report only, as agreed. The incident feed stayed far below its two-second limit. No `console_read_failed` appeared, so there was no real recovery to time. A fresh incident snapshot after the gap took 56.8 / 71.8 ms. The database tests cover that branch with an injected deadline.
- With only hidden entries held back, both feeds said nothing is held back. After ten readable ones were added, both said so. After the older transaction ended, both feeds delivered exactly the readable ones.

The same 100,000 entries on a readable team, once as `opened` and once as `note_added`:

| Feed | Who | `opened` p50 / p95 | `note_added` p50 / p95 |
|---|---|---:|---:|
| Incidents | Viewer | 61.2 / 81.8 | 114.2 / 137.8 |
| | Team operator | 65.5 / 80.3 | 113.4 / 129.2 |
| | Admin | 57.7 / 66.0 | 120.4 / **150.3** |
| Alerts | Viewer | 10.5 / 12.4 | 106.6 / 122.9 |
| | Team operator | 14.0 / 16.7 | 9.3 / 10.7 |
| | Admin | 11.5 / 16.1 | 12.5 / 16.3 |

The incident feed never lists notes, so it walks past all of them for everyone. The alert feed lists them for people who may read them. A viewer may not, so the feed walks past them.

## The missed goals

| Case | Run 1 p95 | Run 2 p95 | Goal |
|---|---:|---:|---:|
| Alert feed, held range | 396.1 | 348.3 | 300 |
| Incident feed, held range | 165.2 | 152.5 | 150 |
| Incident feed, `note_added`, admin | 150.3 | 108.4 | 150 |
| Incident feed, `note_added`, viewer | 137.8 | 162.7 | 150 |
| Incident feed, ordinary page, admin | 133.9 | 159.8 | 150 |

The last three pass in one run and miss in the other. They are close to the goal, not clearly above it.

**Held range.** Every poll asks whether any held entry is readable. When all of them are hidden, the answer needs all 100,000. A range this long needs one transaction to stay open while others store 100,000 entries. At about 900 events per second, the rate measured below, and two entries for each event, that is close to a minute. The plans found every page in memory, so no time went to the disk.

A temporary copy of the test timed the parts with 500,000 older entries in the table. It is not in the repository.

| Part | p50 / p95, ms | What it shows |
|---|---:|---|
| Alert feed with nothing to walk past | 9.7 / 14.0 | Admission, commit and reply are a small part |
| Held check of the alert feed, SQL alone | 314.6 / 375.9 | Almost all of the time. About 6 microseconds for each of 50,000 alerts, 968,628 page reads |
| The same, each alert and incident once | 308.1 / 351.3 | No gain. The alerts are all different |
| The same, without the aggregate over incidents | 339.7 / 417.7 | No gain |
| The same, as one join over the whole range | 627.0 / 831.3 | Slower |
| Held check of the incident feed, SQL alone | 102.7 / 111.9 | 57 ms of it reads entries that this list never shows |
| The same, with one partial index | 26.3 / 30.2 | Enough for the goal |

Fresh planner statistics changed none of this by more than the spread between runs.

- Incidents: the smallest fix is one partial index on `activity(txid,id)` for the entries that the incident list shows. With it the feed took 83.2 / 146.7 ms, against 199.5 / 244.8 without it in the same run on the busier machine. It also shortened the `note_added` page, from 118.1 / 141.2 to 83.9 / 125.5. It needs a schema step, which this change does not have. Its cost for writes is not measured. Issue 191 tracks it.
- Alerts: no query I tried is faster. The time grows with the number of held entries, so the goal holds up to about 75,000 of them. Going further needs stored state or a different promise about held entries.

## Open consoles for one minute

Each run had the server to itself. A console reads each list six times a minute, as the browser console does. It asks again half a second after a "busy" answer and keeps two live subscriptions, which carried only their opening signal. At 2,000 firing every third alert read replaces the whole list. At 120,000 the reader's list is partial, so every read does. Numbers are from the second run, whose test repeats busy reads like the console. The first run did not repeat them.

| Consoles | Firing | List | Answered | Skipped | Busy answers | p50 / p95, ms | Oldest list, s |
|---|---:|---|---:|---:|---:|---:|---:|
| 25, spread over ten seconds | 2,000 | Alerts | 150 of 150 | 0 | 0 | 11.8 / 60.2 | 10.0 |
| | | Incidents | 150 of 150 | 0 | 0 | 63.0 / 129.0 | 10.1 |
| 100, spread | 2,000 | Alerts | 600 of 600 | 0 | 0 | 11.5 / 49.8 | 10.1 |
| | | Incidents | 600 of 600 | 0 | 7 | 64.9 / 131.0 | 10.2 |
| 100, all at the same instant | 2,000 | Alerts | 600 of 600 | 0 | 0 | 481.9 / 2,124 | 11.9 |
| | | Incidents | 595 of 600 | 5 | 3,540 | 4,430 / 8,352 | 23.1 |
| 25, spread | 120,000 | Alerts | 150 of 150 | 0 | 0 | 367.0 / 483.9 | 10.3 |
| | | Incidents | 150 of 150 | 0 | 0 | 106.3 / 150.2 | 10.1 |
| 100, spread | 120,000 | Alerts | 407 of 600 | 193 | 0 | 10,677 / 15,798 | 17.8 |
| | | Incidents | 180 of 600 | 417 | 792 | 25,303 / 60,620 | 69.6 |

A read counts as skipped when the one before it has not finished. Times include the waits after busy answers. In the last run three incident reads ended with `console_read_failed`. In the first run nine did, and three alert reads lost their connection. Right after every run one incident snapshot took 47 to 56 ms, so the server recovers at once.

| Run | Database busy, s | Transactions | Pages from memory / disk, million | Temporary files, MB |
|---|---:|---:|---:|---:|
| 25 at 2,000 | 12.9 | 2,302 | 5.8 / 1.1 | 0 |
| 100 at 2,000 | 34.8 | 6,087 | 22.3 / 2.7 | 0 |
| 100 at once | 37.7 | 20,064 | 24.4 / 0.4 | 0 |
| 25 at 120,000 | 69.2 | 2,457 | 29.5 / 16.8 | 495 |
| 100 at 120,000 | 574.0 | 9,067 | 93.8 / 24.5 | 1,749 |

- **All at once.** The server admits two incident reads at a time and answers the others "busy". The lists stay on the screen and arrive late. Real consoles can fall into step, because each stored change wakes all of them. The smallest fix is a random delay of up to a few seconds before a woken console reads. That is console code, outside this change. Issue 190 tracks it.
- **120,000 firing.** One whole alert snapshot took 280.9 / 531.7 ms for the reader and 279.7 / 313.0 for an admin in the first run, 407.4 / 581.2 and 417.1 / 490.7 in the second. This is report only. It uses the database fully with 100 consoles. The smallest fix is to refill a partial list every 30 seconds instead of every ten, which changes what the console promises.

## Writes beside team edits

`incident_subscribed_test.dart`, on its own. Two workers took 60 batches of 128 alerts each time: competing new alerts, status flips, updates and new incidents with a team. Every run stored 7,680 events, 30,720 deliveries and 10,240 incidents, all with their team. No event ran out of attempts.

| Run | Team edits | Seconds | Events per second | Lock waits in samples | Retries |
|---|---|---:|---:|---:|---|
| 1 | None | 9.03 | 850 | 7,352 of 9,323 | None |
| 2 | 6,722 renames, 1,863 grant edits | 9.95 | 772 | 9,286 of 11,520 | One `plan_changed` |
| 3 | None | 8.14 | 943 | 7,602 of 9,578 | None |
| 4 | 6,663 renames, 1,783 grant edits | 8.22 | 934 | 8,229 of 10,302 | None |

The runs with edits took 1% and 10% longer than the run before them. The share of samples with a lock wait stayed at 79 to 81%. A rename took 0.8 to 1.0 ms at p50 and at most 38.8 ms, a grant edit 3.0 to 3.6 ms and at most 45.0 ms. The existing case of one batch with 512 events took 2.54 s, with 158 statements and 16,384 deliveries.
