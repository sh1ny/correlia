# Measurements

Measured on 2027-01-01 on the server code of group 2 (`f50ede77`) with an embedded PostgreSQL 16 and made-up data. The only later change on the server drops a removal ID with a NUL character before the query. There was no load run and no disk comparison, as the plan says.

## Upgrade to step 31

The test "PV8 Fresh and restored databases" ran on fresh databases and on a restored one at step 30 that already held people and incidents.

| Case | Outcome |
|---|---|
| Fresh database | Step 31 adds the empty table `incident_view` |
| Restored database at step 30 | Step 31 applies, and all earlier rows are unchanged |
| Another session holds a write on `person` | Step 31 waits for its lock. With a lock limit of 50 ms it fails with `lockTimeout`, leaves no table, and the version stays 30 |
| The other session lets go | The same step succeeds |
| Restart | A saved view is still there |

The normal lock limit stays 30 seconds. Only the blocked case used the short one. Every upgrade locks `person` against writes while it adds the reference. The table is empty, so nothing is copied.

## Statements per answer

The server reads `incident_view` once per list answer. With no views and with ten views, an answer searches the same tables the same number of times.

## Bytes per answer

The encoded window of one person, for the three queries of the existing fixture:

| Query | No views | Ten short views | Ten full views |
|---|---:|---:|---:|
| 1 | 809 | 2,148 | 45,378 |
| 2 | 272 | 1,611 | 44,841 |
| 3 | 291 | 1,630 | 44,860 |

A full view has a description of 4,096 bytes and a name of 64 characters that take four bytes each. Ten of them add about 44.6 KB to each answer, and ten short ones about 1.3 KB.

## Size

Hand-written lines before the code review, additions plus deletions, without `openspec/`: 1,828 code, 1,920 test and 79 docs, together 3,827. The plan was 1,170, 1,325 and 90, together 2,585. The limit for stopping is 4,000.

The fixes of the code review add 96 lines, together 3,923. The owner was asked on 2027-01-02: "Correlia personal views: may review fixes take it past 4,000 lines?" The answer was: "Yes, up to 4,500".

## Cleanup

All names, searches and addresses were made up, and no log holds one. The measuring code is not in the repository. The private databases are stopped and removed. The shared test database keeps running, as `AGENTS.md` says.
