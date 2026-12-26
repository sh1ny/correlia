# Design

T = `tool/evaluation/test`, B = `tool/evaluation/bundle`. Line numbers refer to `a3e81e36`.

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | No | Two test files, no new part |
| T2 State | No | None |
| T3 Concurrency | Yes | nginx can exit while Correlia is still starting (`B/compose.https.yaml:12-14`, `T/https_access_test.dart:410-419`). |
| T4 Boundaries | Yes | The tests take a port on a machine they share with other programs (`B/compose.https.yaml:15`). |
| T5 Volume | No | A fixed list of ports and addresses |
| T6 Risk | No | No product code. The access checks stay (table below). |

TIER: FULL

## Context

[proposal.md](proposal.md) has the scope and [experiments.md](experiments.md) the forced runs.

- `_Site.place` writes `compose.clients.yaml` (`T/https_access_test.dart:101-115`), and `select` loads it last (`:93-98`). A single line there changes nginx's port for every test.
- Clients on the Compose network connect to `nginx:443` (`:164-170`, `T/network_probe.py:108-114`). That is the container's port, and it does not change.
- Tests with nginx in the host network listen on `127.0.0.1:443` (`T/https_access_test.dart:79-83,128-156`). GitHub's listener on `127.0.0.2` does not conflict with it.
- Only `remote` in the probe uses the published port from outside (`T/network_probe.py:214-228`). `peer` lists the ports that must stay closed (`:68-82`). `inspect` calls `peer` too, for `separate_peer_cannot_dial_any_listener` (`:231-255`, `T/network_test.dart:14-32`).

## Decisions

### D1: One override line, port 8443

- **Choice:** Add `nginx: {ports: !override ['8443:443']}` to the file that `_Site.place` writes. `!override` replaces the shipped list. Without it Compose would publish both ports.
- **Rejected:** Edit the installation's copy of `compose.https.yaml`. The tests would then run a changed shipped file.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user (stated in the task)

### D2: The probe gets the port as an argument

- **Choice:** Add `SITE = 8443` to `network_probe.py`. `dial`, `send` and `live` take a port. It defaults to 443 for `dial` and `send`, so the callers inside the network and on `127.0.0.1` stay as they are. `remote` passes `SITE` and expects it as the only extra binding. It always tells `peer` its phase, `closed` or `open`. With a phase, `peer` adds `SITE` to its closed ports. In the `open` phase it skips only `SITE`, and only on the host's own addresses. `inspect` gives no phase, so its list stays as it is today. `peer` checks 443 in every case.
- **Rejected:** Replace 443 everywhere. Container addresses would then no longer have to refuse 443, and clients inside the network would dial a port that nginx does not use. Add 8443 for `inspect` too: a program on 8443 would then break a test that never starts nginx.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D3: Check the shipped port through Compose

- **Choice:** At the start of `only nginx publishes 443 and follows app replacement`, run `docker compose config --format json` on the three shipped files, without the override. Require that the service `nginx` has exactly one port mapping: no host address, published port 443, container port 443, protocol TCP. No host address means every address, IPv4 and IPv6. The check of the running stack still covers the two loopback ports, which the override does not touch.
- **Rejected:** A check in `T/bundle_test.dart`. `signed-source-releases` rewrites that file. This test already has an installation with the settings that Compose requires, and its name states the claim.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D4: Check 8443 when nginx cannot start

- **Choice:** Give `_nothingOn443` a port. `missing origin site or key never opens a fallback` checks 8443, because that is where this installation would answer. A check of 443 would pass there even with a working site. `built console claims signs in reloads receives a live alert and signs out` keeps 443: it proves that the port is free before the test starts its own nginx on it.
- **Rejected:** Check both ports in the first test. Nothing in that installation can open 443, so the check could only fail because of another program.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** agent

### D5: Wait for Correlia's own health

- **Choice:** Before the last request, wait with the existing `observe` until `docker compose ps` shows `running healthy` for `correlia`. That health check already requires a 200 from `/incidents` (`B/compose.yaml:93-100`). The test then sends its one request as before.
- **Rejected:** `up --wait --no-deps correlia`. It would start a Correlia that had stopped, and hide it. Repeating the request until it works would be a retry.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user (asked for a wait on Correlia's healthy state). The agent chose `ps`.

### D6: Plant the listener on GitHub

- **Choice:** A temporary workflow on the branch starts a listener on `127.0.0.2:443` and runs the old and the new tests on both Engines. See Proof.
- **Rejected:** Wait for a machine that has GitHub's listener. It was on 4 of 40 machines, so a green run would prove nothing.
- **Reversal cost:** low. The workflow is deleted before the code review.
- **Important:** no
- **Chosen by:** user (stated in the task)

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | What moves | The tests, to 8443 | Stop GitHub's process, raise the Engine version | low | no | user |
| S2 | Operator guide | Two sentences | Leave it out | low | yes | user |
| S3 | Second failure | Fix it here | File it separately | low | no | user |
| D1 | Port change | One `!override` line in the tests' file | Edit the shipped copy | low | no | user |
| D2 | Probe | Port argument, 443 stays closed | Replace 443 everywhere | low | no | agent |
| D3 | Shipped port | `compose config` in the existing test | `bundle_test.dart` | low | no | agent |
| D4 | Failed nginx | Check 8443 | Check both ports | low | no | agent |
| D5 | Readiness | Wait for `running healthy` | `up --wait` again, or a retry | low | no | user |
| D6 | Hosted proof | Planted listener, temporary workflow | Wait for an affected machine | low | no | user |

## What each test still proves

| Test | Change | Still proves |
|---|---|---|
| `missing origin site or key never opens a fallback` | 8443, wait for health | Without an origin or a site file `up` fails and nothing is published. Without a key nginx exits, nothing answers where the site would be, only the two loopback ports are published, and Correlia still serves its page. |
| `only nginx publishes 443 and follows app replacement` | Expects 8443, new check of the shipped files | The shipped files publish nginx on TCP 443 on every address. The running stack publishes nginx's port and those two. Replacement, restart and stop are unchanged. |
| `remote_https_only` | Probe dials 8443 | Another machine reaches only the site, and only while it is on. The listed address gets 200 and live updates, the unlisted one 403. Container addresses answer on neither 443 nor 8443. New: the host's addresses do not answer on 443 while the site is open. |
| `separate_peer_cannot_dial_any_listener` | None in what it checks. It uses the changed probe. | Unchanged |
| `built console claims signs in reloads receives a live alert and signs out` | Helper takes the port, still 443 | Unchanged |
| `site checks host and peer before pages config RPC stream and hooks`, `two_sender_burst`, `bearer and signed bytes reach intake once`, `refusals preserve retry advice and hide secrets` | Only the override | Unchanged. Their clients use `nginx:443` inside the network. |
| `host site reaches only loopback with real SMTP selected` | None. The packaged nginx is off. | Unchanged |

## Proof

The temporary workflow `.github/workflows/https-port-temp.yml` runs on a push to `bugfix/test-https-on-8443`. It has four jobs: Engine 29.6.0 with Compose 5.1.4 and Engine 29.10.2 with Compose 5.8.1, each with the old and the new tests. It copies the setup steps of `.github/workflows/evaluation-verify.yml:25-56`, with these differences:

- It takes the bundle `correlia-evaluation` from CI [run 51908294497](https://github.com/sh1ny/correlia/actions/runs/51908294497) on `a3e81e36`, with `actions: read`. This change does not touch what the tests copy from it. The artifact expires on 2027-01-02. After that, use the newest run on main that still has this bundle format.
- After the Engine is installed, a Python process under `sudo` listens on `127.0.0.2:443`. If the port is already taken there, GitHub's own listener does the job. The step prints `ss -ltnp` and requires a listener on that address and a bind on `0.0.0.0:443` that fails with `EADDRINUSE`. It checks both again after the tests.
- The checkout has no history, so the old jobs first fetch `a3e81e36`. They take the two test files from it and run `https_access_test.dart`. The new jobs run that file and `separate_peer_cannot_dial_any_listener`.
- The job compares the test names and results with a fixed list. It prints them and uploads nothing.

| Job | Expected |
|---|---|
| Old, each Engine | Exactly seven tests fail and two pass (`host site reaches only loopback...` and `built console claims...`). Six show `address already in use`. `missing origin...` ends in its two-minute limit instead, because it ignores the result of `up`. |
| New, each Engine | All ten pass |

An old job is green only when it sees exactly these failures.

## Assumptions

- **A1:** The probe works from another network namespace on 8443, on both Engines. Not checked because it needs `sudo`, which the planning machine does not allow. Depends on it: D2. The hosted proof settles it.
- **A2:** Compose 5.8.1 replaces the port list with `!override` as 5.1.4 does. Not checked because the planning machine has 5.1.4. Depends on it: D1. The hosted proof settles it.

## Carried constraints

- **C1:** The tests must not publish nginx on 443, because some GitHub machines hold that port. Kind: invariant. Destination: doc comment: `tool/evaluation/test/https_access_test.dart` `_Site.place`
- **C2:** 443 stays among the closed ports, because container addresses must refuse nginx's own port. Kind: invariant. Destination: doc comment: `tool/evaluation/test/network_probe.py` `peer`

## Diagrams (FULL)

```mermaid
flowchart LR
  outside[Client in another network namespace] -->|host 8443, was 443| nginx[nginx container :443]
  inside[Clients on the Compose network] -->|nginx:443| nginx
  nginx --> correlia[correlia :18080 and :18082]
  other[Other program on 443] -. no longer conflicts .- outside
```

```mermaid
sequenceDiagram
  participant T as Test
  participant C as Compose
  participant N as nginx
  participant A as Correlia
  T->>C: up --wait
  C->>A: start
  C->>N: start without the key
  N-->>C: exited 1
  C-->>T: up returns, Correlia still starting
  T->>C: ps until correlia is healthy (new)
  A-->>C: healthy
  T->>A: GET /incidents, once
```

## State & Ownership (FULL)

None. Each test owns its installation and removes it, as today.

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| nginx on 8443 | Another program holds 8443: the test fails with Docker's bind error | Stop that program | No retry | The CI log |
| Correlia never becomes healthy | `observe` throws after its existing two minutes | None | No retry | The CI log |
| Planted listener stops | The check after the tests fails the job | Run the job again | Yes | The builder |

## Resource Bounds (FULL)

For `remote`, the probe tries 11 ports on each address instead of 10, in parallel as today. The temporary workflow has four jobs with a limit of 30 minutes each.

## Flow & State Gaps (FULL)

Correlia can become healthy before nginx exits. The wait then ends at its first look.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Wait for Correlia's health | Yes | The failure was forced without it. It uses the existing `observe`. | None |
| Free-port helper | No | The owner excluded it. No known program holds 8443 on GitHub's machines. | A bind failure on 8443 |
| Retry, longer limit, skip | No | Excluded. They would hide the cause. | None |
| Test of the README | No | Tests do not read prose. | None |

## Risks / Trade-offs

- Another program can hold 8443. → The failure names the port. The issue is about 443, which GitHub's own software takes.
- A program on `0.0.0.0:443` or `127.0.0.1:443` still breaks the tests that run nginx in the host network. → Accepted. The task keeps them on `127.0.0.1:443`.
- The tests no longer bind host port 443. → D3 checks what the shipped files ask for, and Docker handles 443 and 8443 the same way.

## ADRs

- **In force, constraining this change:** 0052 (the packaged nginx may publish 443)
- **To record during apply:** none
