# Load check, 31 December 2026

With 100 open consoles and one change, the slowest incident update took 4.5 s with this change and 9.4 s on main. The server refused 266 reads instead of 629. No console missed a change in any run. Alerts still asks at once, and the ranges of its times overlap.

These are medians of three runs per side. At 100 consoles no run with this change was as slow as any run on main.

## Results

Times are in milliseconds, from the commit of the change to the first decoded answer with the new version. "Oldest list" is the longest time that one console went without a successful answer, including the wait at the end of a run. Each cell gives the median and the lowest to highest value of three runs.

### 100 consoles, one change

| | Incidents, main | Incidents, this change | Alerts, main | Alerts, this change |
|---|---|---|---|---|
| p50 | 4151 (3933–5301) | 2320 (2193–2756) | 492 (179–543) | 532 (481–569) |
| p95 | 8407 (8222–9577) | 3985 (3787–4572) | 604 (239–623) | 566 (492–580) |
| Slowest | 9438 (9241–18607) | 4461 (4101–4943) | 621 (241–629) | 569 (494–611) |
| Oldest list | 9539 (9343–18710) | 4563 (4202–5046) | 9341 (8802–9732) | 4094 (3824–4766) |
| Reads sent | 729 (662–1640) | 366 (354–458) | 100 (100–200) | 100 (100–100) |
| Refused as busy | 629 (562–1445) | 266 (254–358) | 0 | 0 |
| Refused, % | 86.3 (84.9–88.1) | 72.7 (71.8–78.2) | 0 | 0 |
| Combined signals | 0 | 0 | not counted | not counted |
| Missed answers | 0 of 100 | 0 of 100 | 0 of 100 | 0 of 100 |

One main run lasted 18.7 s, so its ten-second checks added reads. The other five runs ended before the first check. The oldest Alerts list grows with the length of the run, because Alerts has nothing more to read while Incidents catches up.

### 30 consoles, one change per second for 45 seconds

| | Incidents, main | Incidents, this change | Alerts, main | Alerts, this change |
|---|---|---|---|---|
| p50 | 13162 (11460–16370) | 1042 (990–1924) | 387 (383–400) | 390 (376–560) |
| p95 | 43180 (41148–44254) | 3472 (3099–7103) | 653 (646–736) | 643 (618–1141) |
| Slowest | 49501 (49185–49882) | 7431 (7062–15707) | 832 (747–872) | 720 (652–1657) |
| Oldest list | 49603 (49286–49984) | 7970 (7444–16486) | 5551 (4859–5972) | 2074 (1822–2646) |
| Reads sent | 1642 (1599–1912) | 1927 (1889–1936) | 1500 (1470–1500) | 1470 (1470–1470) |
| Refused as busy | 1424 (1390–1650) | 1092 (1081–1463) | 0 | 0 |
| Refused, % | 86.7 (86.3–86.9) | 57.2 (56.7–75.6) | 0 | 0 |
| Combined signals | 0 (0–32) | 539 (539–755) | not counted | not counted |
| Missed answers | 0 of 1350 | 0 of 1350 | 0 of 1350 | 0 of 1350 |

A newer answer also counts for every older change that the console had not seen yet. On main some consoles got no incident answer for almost the whole run. In the last run with this change every read was slower, and both lists show it. Its slowest Alerts update took 1.7 s, against 0.7 s in the other two. I did not find out why.

Two reads at a time is still the limit of the server. A list can therefore still be several seconds old when many consoles read together.

"Combined" counts incident signals and refusals that did not start a wait of their own, because one was already running or an earlier read took over.

## The archived measurement

The load check of teams and team scope (`openspec/changes/archive/2026-12-29-teams-and-team-scope/evidence/load.md`) had 100 consoles and 2,000 firing alerts. It started six ten-second checks at the same instant and sent no change, so its times are not comparable with the tables above.

| List | Answered | Skipped | Busy | p50 / p95, ms | Oldest list, s |
|---|---:|---:|---:|---:|---:|
| Alerts | 600 of 600 | 0 | 0 | 481.9 / 2,124 | 11.9 |
| Incidents | 595 of 600 | 5 | 3,540 | 4,430 / 8,352 | 23.1 |

## Method

- Main is `5815c190`. This change is `f31dcf2d`. Both sets of controllers ran in one process, against one server and one database. The order was main, change, change, main, main, change for each size.
- The server and the data come from `team_scope_load_test.dart` in its full size. That is 1,019,804 alerts, 2,000 of them firing, 25,000 incidents, 100,000 activity entries, 1,000 teams and 20,000 people. The database is the embedded PostgreSQL 16.13. The machine has 6 processors and 15 GB of memory. All consoles sign in as one viewer.
- The driver was a plain test in `correlia_flutter`. It used the real controllers and the generated client, with two live subscriptions per console. It only replaced the ten-second timer, counted calls and gave the random draw a seed. The seeds were 4831, 4932 and 5033 plus the number of the console.
- Consoles opened one after the other. Then all ten-second checks started together, and the first change followed 100 ms later. A run ended when every console had every change, with a limit of 60 s.
- After each run every controller held the last version of both rows. There were no errors other than busy.
- The check for a running game passed before each run. The largest process used 1.4 GB.

This is the scheduling part of the driver:

```dart
/// A ten-second check that does not start before all consoles are open.
Timer timer(Duration delay, void Function() callback) {
  if (delay != const Duration(seconds: 10) || open) return Timer(delay, callback);
  final timer = Parked(callback); // release() starts Timer(10 s, callback)
  parked.add(timer);
  return timer;
}

// main
AlertFeedController(api: alertApi, timerFactory: run.timer);
IncidentFeedController(api: incidentApi, timerFactory: run.timer);
// this change
AlertFeedController(api: alertApi, timerFactory: run.timer);
IncidentFeedController(
  api: incidentApi,
  timerFactory: run.timer,
  nextInt: Random(seed + console).nextInt,
);

run.start(); // resets the clock and releases every parked timer
for (var n = 0; n < changes; n++) {
  await Future<void>.delayed(
    Duration(milliseconds: 1000 * n + 100) - run.clock.elapsed,
  );
  await pg.execute(change);
  run.commits.add(run.clock.elapsedMilliseconds);
}
```

This is the change. It is one statement, so one transaction raises both versions and adds both activity rows:

```sql
WITH ci AS (UPDATE incidents SET version=version+1,updated_at=now()
  WHERE id=$incident RETURNING id,version),
ca AS (UPDATE alerts SET version=version+1,summary='update '||version
  WHERE id=$alert RETURNING id,version)
INSERT INTO activity(occurred_at,entity_kind,entity_id,entity_version,change_kind,actor_kind)
SELECT now(),'incident',id,version,'opened','pipeline' FROM ci
UNION ALL
SELECT now(),'alert',id,version,'firing','pipeline' FROM ca
RETURNING entity_version
```

## Differences from the comparison in the design

- The design used 120,000 alerts and a copy of the schedule. This run used the full fixture and the real controllers.
- The design's table with main retried after 500 ms plus a draw. Its later paired runs and this change use the draw alone.
- Main was slower here than in the design, at both sizes. Compare the two sides within one session, not across sessions.

Not measured: painting in a browser, user actions, network faults and consoles on several machines. No speed limit was added to CI.

## Cleanup

The driver, the host test and the copies of main's controllers are deleted and were never committed. The test dropped its own database when it ended. The shared test cluster of this workspace stays, as `AGENTS.md` asks. No other database was used.
