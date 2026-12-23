# Proposal

## Why

Six server tests can fail when nothing is wrong with the change being tested. Four stopped at a time limit on a busy PC, one reads the live feed too early, and one asks PostgreSQL about a lock wait at the wrong moment. A red run then says nothing about the change, and people learn to rerun it. This work supports every M4 change and does not advance an M4 exit criterion itself.

[experiments.md](experiments.md) records how each failure was forced and what is still not proven.

## What Changes

- Tests 1 to 4 (`delayed_notifications_in_any_order`, the two demo server tests and the health test) stop using the speed of the machine as evidence. The real-time limits around them become hang guards of several minutes.
- Test 5 (`stream_dropped_and_resumed`) reads the feed until the server says that nothing is held back. The other tests with the same exposure get the same treatment.
- Test 6 (`two_apis_and_pull_contend_for_last_slot`) keeps its lock-order check. The shared helper stops requiring one PostgreSQL column that is briefly empty during a real wait.
- The evaluation bundle's README says that Correlia needs its own PostgreSQL server, and why.
- `AGENTS.md` says that an end-to-end test must not depend on an earlier test in its file.

Not in this change: other unreliable tests, a faster suite, CI job changes, the feed's rule, and support for a shared PostgreSQL server.

We defend against two things. The first is a red run that has nothing to do with the change being tested. The second is a "fix" that makes a test pass without checking its behaviour.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. No requirement changes, so `.openspec.yaml` sets `skip_specs: true`. The existing requirement "Child server tests budget their own deadlines" in `workspace-tooling` still holds, because the health test keeps a readiness deadline that ends before its test timeout.

## Impact

Test files and test helpers in `correlia_server/test`, one README and `AGENTS.md`. No production code, setting, migration or dependency changes.

Tests 2 and 3 also need one optional, test-only parameter in `correlia_server/tool/demo/private_server.dart`, the code behind `mise run demo:enrichment`. The owner approved that edit on 2026-12-23 (design D2). The demo command keeps its 60-second limit.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: One separate pull request for the six tests

- **Choice:** Fix the six tests in their own pull request, alongside sign-in pull request 3.
- **Rejected:** Add the fixes to a feature pull request. A reviewer could not tell a test fix from a feature change.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user ("Fix the six tests that can fail by chance in their own PR? → Yes, alongside PR 3", 2026-12-23)

### S2: The install guide names the PostgreSQL requirement

- **Choice:** Add one or two sentences near the top of `tool/evaluation/bundle/README.md`, the guide an installer follows.
- **Rejected:** Support a server shared with other software. That needs a different feed rule.
- **Reversal cost:** low
- **Important:** yes, it tells users what they must set up
- **Chosen by:** user ("Should the install guide say that Correlia needs its own Postgres server? → Yes, add it to the guide", 2026-12-23). The agent chose the file.

### S3: Which other tests are in scope

- **Choice:** Fix every test that another file's open transaction can make fail or make check nothing. The list is in experiments.md.
- **Rejected:** Fix only the one failing line. The next red run would come from its neighbour, `server_restart`, which reads the feed the same way.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user (stated in the task)
