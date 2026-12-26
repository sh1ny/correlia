# Hosted proof

[Run 51925860952](https://github.com/sh1ny/correlia/actions/runs/51925860952) on commit `813cb58d`, 2026-12-26, `ubuntu-24.04`. First attempt, no reruns. All four jobs are green, which for an old job means that it saw exactly the expected failures.

| Job | Engine and Compose | Tests | Passed | Failed |
|---|---|---|---|---|
| [160543567004](https://github.com/sh1ny/correlia/actions/runs/51925860952/job/160543567004) | 29.6.0 and 5.1.4 | old, from `a3e81e36` | 2 | 7 |
| [160543566785](https://github.com/sh1ny/correlia/actions/runs/51925860952/job/160543566785) | 29.10.2 and 5.8.1 | old, from `a3e81e36` | 2 | 7 |
| [160543567094](https://github.com/sh1ny/correlia/actions/runs/51925860952/job/160543567094) | 29.6.0 and 5.1.4 | new | 10 | 0 |
| [160543567121](https://github.com/sh1ny/correlia/actions/runs/51925860952/job/160543567121) | 29.10.2 and 5.8.1 | new | 10 | 0 |

## The listener

Each job showed the planted listener before and after the tests, with the same process ID both times. This is job 160543567121:

```
LISTEN 0      128    127.0.0.2:443 0.0.0.0:* users:(("python3",pid=4618,fd=3))
bind 0.0.0.0:443 -> Address already in use
```

None of the four machines had GitHub's own listener.

## Each test

The results were the same on both Engines.

| Test | Old | New |
|---|---|---|
| `host site reaches only loopback with real SMTP selected` | passes | passes |
| `built console claims signs in reloads receives a live alert and signs out` | passes | passes |
| `missing origin site or key never opens a fallback` | fails at its two-minute limit: `The fixture did not produce the expected observation` | passes |
| `only nginx publishes 443 and follows app replacement` | fails: `address already in use` | passes |
| `site checks host and peer before pages config RPC stream and hooks` | fails: `address already in use` | passes |
| `two_sender_burst` | fails: `address already in use` | passes |
| `bearer and signed bytes reach intake once` | fails: `address already in use` | passes |
| `refusals preserve retry advice and hide secrets` | fails: `address already in use` | passes |
| `remote_https_only` | fails: `address already in use` | passes |
| `separate_peer_cannot_dial_any_listener` | not run | passes |

## Assumptions

- A1 holds. `remote_https_only` and `separate_peer_cannot_dial_any_listener` ran and passed in both new jobs. While the site was open, the peer reached none of 107 closed targets, port 443 of the host's own addresses included.
- A2 holds. `only nginx publishes 443 and follows app replacement` passed with Compose 5.8.1, so `!override` replaces the port list there too.
