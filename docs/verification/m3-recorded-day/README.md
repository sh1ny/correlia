# M3 recorded day

This folder holds the check of Milestone 3 against a whole day of alerts: the recording, the incidents it should produce, the scripts that replay and compare it, and the results.

**Result of the trial on 2026-12-17.** Correlia stored the 29 incidents that `expected.json` describes, 17 in the console list and 12 below their rule's threshold. The comparison found 0 differences. The trial ran the day in 72 minutes with rule windows 20 times shorter. The trial is the final recording. The replay at the real speed, 24 hours with the normal windows, was not run. That was the owner's choice after seeing the trial's result.

**The owner's verdict on 2026-12-17.** The owner checked the console against [the checklist](owner-checklist.md) and answered: "Yes, the grouping is right". They judged the 72-minute trial, not a replay at real speed. They gave one answer for the whole list, so the checklist's entries are not ticked. This verdict meets the last exit criterion of M3.

## What is here

| File | Content |
|---|---|
| `lab/` | The plan of the day (`day.py`) and the stack that recorded it: Prometheus, Alertmanager and Icinga 2 in Docker |
| `recording/` | The original recording, 192 webhook requests. Never edited |
| `rules.yaml` | The operator's rules, each with a one-sentence explanation |
| `expected.py`, `expected.json` | The expected incidents, committed before the first replay |
| `configure.py` | Adds the sources and rules to an install, as the shipped README describes |
| `send.py`, `check_times.py` | The replay, and a check that it changes only time fields |
| `compare.py` | Lists every difference between the database and `expected.json` |
| `measure.py` | Samples CPU and memory |
| `full-day` | Starts a 24-hour replay in a fresh install. Not used. Tested except for the sending |
| `results/` | The trial's comparison, sending log, resource use and a console screenshot |

`full-day` requires the old `correlia-eval` bundle and does not start production Compose.

The scripts need Python 3.12 with PyYAML. `expected.json` has not changed since its first commit. After that commit, `rules.yaml` changed once, before any replay, because Correlia refused two fields and an anchored pattern. The rules kept their meaning.

## How the day was recorded

Real Prometheus, Alertmanager 0.35.0 and Icinga 2.16.6 watched a simulated company. Icinga sent through Correlia's own `correlia-icinga2-notify`. A small receiver stored each request as it arrived, without the bearer token. All names are invented.

The lab ran 20 times faster than the day it simulates, so 24 hours took 72 minutes. Check intervals, waiting times and repeat intervals were 20 times shorter too.

## What the replay changes

`send.py` moves every time with one formula: `start + (recorded time - origin) * stretch`. It applies the formula to the moment of sending and to these body fields:

- Alertmanager: `alerts[].startsAt` and `alerts[].endsAt`. The empty value `0001-01-01T00:00:00Z` stays.
- Icinga: `last_state_change` and `notification_time`.

No other byte changes. `check_times.py` confirmed this for all 192 requests with both stretch values.

| Run | Stretch | Length | Reopen window |
|---|---|---|---|
| Trial | 1 (only an offset) | 72 minutes | 90 seconds |
| Full day, not run | 20 | 24 hours | 1800 seconds |

Correlia decides about reopening and about age limits by the time it receives an alert, not by the times inside it. A fast replay with normal windows would reopen incidents that a real day keeps apart. `configure.py --divide 20` therefore divides the windows in `rules.yaml` by 20 and changes nothing else in the rules.

### What the trial cannot show

- The owner's own traffic. The alerts come from a simulated company.
- The normal 30-minute reopen window. The trial used 90 seconds.
- Work that runs once a day, and the change to a new database partition at midnight UTC.
- Whether memory use levels off. The `correlia` container used about 50 MiB when idle before the trial and 83 MiB after it, and 72 minutes is too short to tell whether it keeps growing.
- Delays at their real weight. One second of the trial is 20 seconds of the day.
- Alerts at their real distance. They arrive closer together than on a real day.
- Requests that overlap. The sender waits for each answer before the next request, so requests that overlapped in the lab arrive one after another.

## Trial result

- 192 of 192 requests were accepted. None was answered with 429 or 503. The longest delay was 2.02 seconds.
- Correlia processed all 192 without a retry, stored 84 alerts, and delivered all 394 messages to NATS.
- The Chrome list shows 2 open and 15 resolved incidents and "12 more groups resolved below their rule's threshold". The rows, their order and their alert counts match the database.
- The comparison covers rule, group, visibility, state, members, members still firing, reopening, links, severities, and opening and resolving times to within 10 minutes of the day. A copy of `expected.json` with nine deliberate errors made it report nine differences.

### CPU and memory

CPU is the share of one core. This WSL has six. Memory leaves out file cache that Linux can take back.

| | Idle, normal windows, 34 min | 40 alerts firing, 10 s | Whole trial, 72 min | Highest memory |
|---|---|---|---|---|
| correlia | 2.6 %, 50 MiB | 13.8 %, 61 MiB | 3.2 %, 72 MiB | 109 MiB |
| postgres | 4.9 %, 92 MiB | 13.4 %, 98 MiB | 6.1 %, 112 MiB | 135 MiB |
| nats | 0.8 %, 7 MiB | 1.1 %, 8 MiB | 0.9 %, 10 MiB | 15 MiB |
| inside-relay | 0.8 %, 5 MiB | 1.1 %, 6 MiB | 0.8 %, 6 MiB | 11 MiB |
| host-relay | 0.8 %, 4 MiB | 0.9 %, 5 MiB | 0.8 %, 5 MiB | 9 MiB |
| sender | not running | 0.3 %, 21 MiB | 0.0 %, 21 MiB | 21 MiB |
| **Sum** | **9.9 %, 158 MiB** | **30.6 %, 199 MiB** | **11.8 %, 226 MiB** | |

All of WSL, with everything else that runs in it, used 5.1 GiB on average and 5.5 GiB at most. Windows showed 5.0 GiB for it.

## Run it

The trial's install is in `~/correlia-m3-day`. This command starts it again, with the data still loaded:

```sh
cd ~/correlia-m3-day && docker compose down && docker compose up --wait
```

The console is at `http://127.0.0.1:18082/incidents`. The trial's release opens it without a sign-in. If the install has a newer release, stop and start it with the mailbox and [sign in](../../../tool/evaluation/bundle/README.md#sign-in) first. Replaying and comparing need no sign-in, because `send.py` uses the sources' own credentials and `compare.py` reads the database. The seven-day limit applies when Correlia receives an alert (`classifyEvidence` in `pipeline.dart`). It matters only for a new replay. Loaded incidents stay as they are.

Compare again with `python3 compare.py <run folder>`. The run folder is the one given to `send.py start`, and the trial's is `~/correlia-m3-day-trial`.

### The 24-hour replay, not run

`full-day` is kept for a later run. Its install part was tested. Its sending part was not.

```sh
./full-day <bundle folder> ["YYYY-MM-DD 00:00"]
```

With a release that needs a sign-in, start the mailbox after `full-day` finishes and become the first admin. The replay keeps running meanwhile.

This deletes the trial's data and moves its folder aside, makes a fresh install with the normal windows, and starts the sender. The tested install part took 39 seconds. A start time must be at least 10 minutes away, and the script checks it before it deletes anything. Without a time, the day begins at once. If it begins at midnight, the console shows the day's own times.

The sender runs in its own session, so closing the terminal does not stop it. `python3 send.py status ~/correlia-m3-day-replay` shows its progress.

If WSL or the computer restarts, both the stack and the sender stop, because the package does not restart by itself. Start the stack with the command above, then run `python3 send.py resume ~/correlia-m3-day-replay`. The sender logs each accepted request, continues after the last one, sends the overdue requests at once in their order, and then keeps to the original schedule. A request that was accepted but not yet logged goes out again with the same bytes, and Correlia counts it once. Stopping and resuming was tested against a stand-in receiver, not against Correlia.

Late requests make some opening and resolving times late, and `compare.py` reports those. The grouping itself stays valid unless the outage is one of these:

- It begins between 07:43 and 07:57 and lasts past 08:13. The helpdesk's second failure then arrives after the 30-minute window and opens a new incident.
- It lasts more than three hours and covers the end of one failure and the last 30 minutes before the next one in the same group. The second failure then joins the first incident. The shortest such case begins before 12:55 and ends after 16:01.

After such an outage, start again from the beginning. The same applies when the computer sleeps.

## Other exit criteria

All of this is for merge commit `7ee53b5c`, whose tree is identical to that of the pull request's last commit `a38ee63e` (`86e6280b7497ddd0eaf47a03b03a31fb05cd3660`).

- **CI.** Pull request run [50080317827](https://github.com/sh1ny/correlia/actions/runs/50080317827) and `main` run [50092145639](https://github.com/sh1ny/correlia/actions/runs/50092145639) passed in every job. Both include the image and Compose checks on Engine 29.6.0 with Compose 5.1.4 and on Engine 29.10.2 with Compose 5.8.1.
- **Correlation tests.** The tests below passed in run 50080317827.

| Criterion | Test |
|---|---|
| ID-1 | `test/unit/correlation/rules_test.dart`, `test/db/incident_selection_test.dart` |
| COR-1, COR-2 | `test/db/incident_pipeline_race_test.dart` |
| COR-3, COR-4, COR-5 | `test/db/incident_pipeline_test.dart` |
| COR-7 | `test/db/incident_pipeline_test.dart`, `test/e2e/incident_operator_delivery_e2e_test.dart` |
| COR-9 | `test/db/incident_pipeline_race_test.dart`, `test/e2e/incident_operator_membership_races_e2e_test.dart` |

- **COR-6, load test.** CI does not run the load tier. `mise run test -- test/load/incident_hot_group_test.dart --tags load` passed locally on 2026-12-17. It offered 10,000 alerts to one group in 59.8 seconds (167 per second). Correlia accepted all of them into 1 incident with 10,000 members and 1 threshold crossing, sent 10,001 verified messages, and emptied the queue 66 ms after the last offer. There were no deadlocks and no serialization retries.

## Notes on the shipped README

Every installation command worked as written. These points cost time or could mislead a user:

1. It explains how to replay a recorded day but does not say that a fast replay changes reopen and age-limit decisions.
2. It does not show how to add an Icinga source, and it does not mention `namespaces`. Without a shared namespace, the host rule cannot put Icinga and Alertmanager alerts in one incident. The bundle contains no other documentation.
3. It does not say where to look when Correlia refuses `ingest.yaml`. `docker compose up --wait` reports only that the container exited. `docker compose logs correlia` names the field and a code, such as `matcher.rules[0].when: condition_field`.
4. It gives no reference for rules. A condition cannot read `identity_fields`, although `group_by` can, and patterns have no anchors. Rules that separate Icinga hosts from services have to read the summary.
5. After a restart, the log warns that "The database does not match the target database" although the stack is healthy and the data is intact.
