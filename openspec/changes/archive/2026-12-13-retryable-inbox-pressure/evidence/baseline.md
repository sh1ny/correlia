# HTTP 429 baseline

Correlia revision `1559861d02a988bab0ef327fc61aec04f0dcda8a` on 2026-12-13. Docker image `prom/alertmanager:v0.35.1` (`sha256:4e3d029e69c7f61dd53a2b31a3dc427a2b81736cffca185c0854075e07969e36`), binary revision `cc2a702d3833dcdb115465827b2820cdef8a0a38`, Linux amd64. The stack used a private PostgreSQL database and separate API and worker processes. Alertmanager used host networking with a loopback listener, clustering disabled, temporary storage and `--log.level=debug`. A loopback recorder forwarded the original body and Correlia's response to the real sender.

The Alertmanager route grouped by `alertname`, with `group_wait: 0s`, `group_interval: 15s`, `repeat_interval: 1h`, `send_resolved: true` and bearer authorization from a private file. The webhook URL ended in `/hooks/alertmanager/11111111-1111-4111-8111-111111111111`. The experiments changed one Correlia limit at a time:

| Probe | Inbox rows / age | Source budget | How capacity returned |
|---|---|---|---|
| `ProbeCount` | 1 row / 3600 s | Default 20/s, burst 40 | Worker started and delivered the admitted seed. |
| `ProbeAge` | 100 rows / 1 s | Default | The admitted seed aged past 1 s, then the worker delivered it. |
| `ProbeRate` | 100 rows / 3600 s | 1/s, burst 1 | Recorder sent an authenticated seed immediately before the real webhook. The same API ran as the bucket refilled. |

## Request and result logs

Excerpts preserve timestamps, outcomes and labels. The recorder measured `Retry-After` on Correlia's response, not on a simulated server.

```text
03:12:36.193Z Alertmanager flushing ProbeCount
03:12:36.210Z Correlia POST ProbeCount firing -> 429, Retry-After=1
03:12:36.210Z Alertmanager notify retry canceled due to unrecoverable error after 1 attempts: unexpected status code 429
03:12:36.212Z Alertmanager API resolve ProbeCount -> 200
03:12:44.169Z Correlia output delivered PressureSeed
03:12:51.205Z Alertmanager flushing ProbeCount again
03:12:51.214Z Correlia firing rows for ProbeCount: 0, attempts=[(firing, 429)]

03:17:17.164Z Alertmanager flushing ProbeRate
03:17:17.196Z Correlia fixture PressureSeed -> 202
03:17:17.199Z Correlia POST ProbeRate firing -> 429, Retry-After=1
03:17:17.199Z Alertmanager notify retry canceled due to unrecoverable error after 1 attempts: unexpected status code 429
03:17:17.201Z Alertmanager API resolve ProbeRate -> 200
03:17:32.169Z Alertmanager flushing ProbeRate again
03:17:32.180Z Correlia firing rows for ProbeRate: 0, attempts=[(firing, 429)]

03:17:53.934Z Alertmanager flushing ProbeAge
03:17:53.948Z Correlia POST ProbeAge firing -> 429, Retry-After=1
03:17:53.948Z Alertmanager notify retry canceled due to unrecoverable error after 1 attempts: unexpected status code 429
03:17:53.950Z Alertmanager API resolve ProbeAge -> 200
03:18:01.943Z Correlia output delivered PressureSeed
03:18:08.937Z Alertmanager flushing ProbeAge again
03:18:08.943Z Correlia firing rows for ProbeAge: 0, attempts=[(firing, 429)]
```

Each firing notification was refused once, without an in-flush retry. Correlia stored no firing state for any probe after the alert resolved and the next group flush ran.
