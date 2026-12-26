# Local runs

2026-12-26, WSL2 Ubuntu 24.04, Engine 29.6.0, Compose 5.1.4. The bundle is the `correlia-evaluation` artifact of [run 51908294497](https://github.com/sh1ny/correlia/actions/runs/51908294497). Another program on this machine listened on port 443 of one address during every run. No other workspace ran a test suite when a run started.

Each run used this command from `tool/`, with `CORRELIA_EVAL_TEST_BUNDLE` set to the bundle:

```sh
mise exec -- dart test --concurrency=1 --reporter expanded -n '<name>' evaluation/test/<file>
```

The forced conditions were edits in temporary copies of the test file, which are deleted.

| Task | Test | Condition | Result |
|---|---|---|---|
| 1.1 | `only nginx publishes 443 and follows app replacement` | Test file of `a3e81e36` | Fails: `failed to bind host port 0.0.0.0:443/tcp: address already in use` |
| 1.2 | same | New test file | Passes |
| 1.3 | same | The installation's `compose.https.yaml` says `8443:443` | Fails: `'published': '8443'` where the test expects `443` |
| 1.3 | same | It says `443:443/udp` | Fails: `'protocol': 'udp'` where the test expects `tcp` |
| 1.5 | `missing origin site or key never opens a fallback` | Correlia starts 15 seconds late, without the wait of D5 | Fails: `HttpException: Connection closed before full header was received, uri = http://127.0.0.1:18082/incidents` |
| 1.6 | same | Correlia starts 15 seconds late, with the wait | Passes |
| 1.6 | same | No delay | Passes |

Task 1.4: `python3 -m py_compile evaluation/test/network_probe.py` passes. Every caller was read. `ask` in the Dart file calls `send` without a port and stays on 443. `remote` passes 8443 to `send` and `live` and its phase to `peer`. `inspect` gives `peer` no phase, so its port list is the same as before.

Task 1.7: the README command is the one that the same section already gives for a replaced `nginx.conf`.

## Task 1.8: the new test file

The name filter was `^(host site|missing origin|only nginx|site checks|two_sender|bearer and|refusals)`. The run took 6 minutes 51 seconds and all seven tests passed:

- `host site reaches only loopback with real SMTP selected`
- `missing origin site or key never opens a fallback`
- `only nginx publishes 443 and follows app replacement`
- `site checks host and peer before pages config RPC stream and hooks`
- `two_sender_burst`
- `bearer and signed bytes reach intake once`
- `refusals preserve retry advice and hide secrets`

Not run here: `remote_https_only`, because `sudo` asks for a password, and `built console claims signs in reloads receives a live alert and signs out`, because `google-chrome` is not installed. The hosted proof runs both.
