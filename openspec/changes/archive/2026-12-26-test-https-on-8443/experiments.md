# Experiments

2026-12-26, on the planning machine: WSL2 Ubuntu 24.04, Engine 29.6.0, Compose 5.1.4. The bundle is the `correlia-evaluation` artifact of [run 51861216540](https://github.com/sh1ny/correlia/actions/runs/51861216540). All edits were throwaway and are not in the commit.

Another program on this machine listens on port 443 of one address. That conflicts with `0.0.0.0:443` in the same way as GitHub's listener on `127.0.0.2:443`, so the old tests fail here too. The Docker Engine was not changed.

## Runs

| Test | Tests used | Forced condition | Result |
|---|---|---|---|
| `only nginx publishes 443 and follows app replacement` | main | Another program on 443 | Fails: `failed to bind host port 0.0.0.0:443/tcp: address already in use` |
| `missing origin site or key never opens a fallback` | nginx on 8443, no wait | none | Passes |
| same | nginx on 8443, no wait | Correlia starts 15 s late | Fails: `HttpException: Connection closed before full header was received, uri = http://127.0.0.1:18082/incidents` |
| same | full draft with the wait | Correlia starts 15 s late | Passes |
| `host site...`, `missing origin...`, `only nginx publishes 443...`, `site checks...`, `two_sender_burst`, `bearer and signed bytes...`, `refusals...` | full draft | Another program on 443 | All seven pass |
| `built console claims signs in reloads receives a live alert and signs out` | full draft | none | Fails at its first browser step: `spawn google-chrome ENOENT`. Chrome is not installed on this machine. nginx had started on `127.0.0.1:443` by then. |

The seven passes come from two runs. In the first, `site checks...` and `two_sender_burst` failed with `Bind for 127.0.0.1:18080 failed: port is already allocated`. Another workspace was running its own evaluation tests at that moment, and they use the same fixed ports. Both tests passed once that run had ended.

The draft was written before the design review. Its check of the shipped files compared port numbers but not the protocol, and its probe did not yet leave 8443 out for `inspect`. The build follows design.md. Compose 5.1.4 prints the shipped mapping with `"protocol": "tcp"` and without `host_ip`. It prints `udp` for `443:443/udp`, and a `host_ip` for `127.0.0.1:443:443`.

## The second failure

The delay went into the test's own `compose.clients.yaml`, on the service `correlia`:

```yaml
entrypoint: [sh, -c, 'sleep 15; exec /opt/correlia/bin/main --apply-migrations --process-role=all "$$0" "$$@"']
```

The error has the same text and the same address as [job 160490089885](https://github.com/sh1ny/correlia/actions/runs/51909130466/job/160490089885). nginx depends only on Correlia having started (`tool/evaluation/bundle/compose.https.yaml:12-14`). Without its key it exits at once, and `up --wait` returns while Correlia is still starting. Docker already accepts connections on 18082 then and closes them, because nothing listens in the container.

This shows that a slow start causes the failure. The job's own log does not show how long Correlia took on that machine.

## Not shown here

- `remote_https_only` and `separate_peer_cannot_dial_any_listener`. They need `sudo`, which asks for a password on this machine. The hosted proof runs both.
- `built console claims signs in reloads receives a live alert and signs out`. It needs `google-chrome`. GitHub's machines have it, and the hosted proof runs it.
- Engine 29.10.2 with Compose 5.8.1. The hosted proof covers it.
