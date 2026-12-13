# Alertmanager retries after Correlia refuses new work

Date: 2026-12-13. Alertmanager `prom/alertmanager:v0.35.1`, pinned to `sha256:4e3d029e69c7f61dd53a2b31a3dc427a2b81736cffca185c0854075e07969e36`. `alertmanager --version` reported revision `cc2a702d3833dcdb115465827b2820cdef8a0a38`, Linux amd64. The Correlia checkout used the handler and tests from this change. See [the baseline](baseline.md) for all three failures at `1559861`.

## Configuration and checks

Each run created its own embedded PostgreSQL test database. Correlia ran a separate API and worker on free ports. Alertmanager ran in a uniquely named Docker container with `--network host`, a loopback web listener, clustering disabled, temporary `/alertmanager` storage and `--log.level=debug`. A loopback recorder forwarded the original Alertmanager JSON to the API and passed the status and `Retry-After` back to Alertmanager without changing them. The output receiver confirmed that the worker processed the firing alert.

```yaml
route:
  receiver: correlia
  group_by: [alertname]
  group_wait: 0s
  group_interval: 1m
  repeat_interval: 1h
receivers:
  - name: correlia
    webhook_configs:
      - url: http://127.0.0.1:<recorder-port>/hooks/alertmanager/11111111-1111-4111-8111-111111111111
        send_resolved: true
        http_config:
          authorization:
            type: Bearer
            credentials_file: /probe-token
```

The sustained-pressure run used `group_interval: 10s`. Correlia used an `alertmanager` source with bearer authentication and a test webhook output. The correlation rule grouped by the `alertname` label and opened an incident on the first distinct active alert. The seed alert and each probe had distinct names. Test credentials and ephemeral ports are omitted.

| Run | Inbox limits | Rate limit | Recovery trigger |
|---|---|---|---|
| `rate` | 100 rows, 3600 s | 1/s, burst 1 | The recorder admitted the seed immediately before the first Alertmanager attempt. The original API process refilled its bucket. |
| `count` | 1 row, 3600 s | Default 20/s, burst 40 | A row lock held the admitted seed pending until the first `503`. The worker then processed the seed. |
| `age` | 100 rows, 1 s | Default | The admitted seed aged past 1 s. The recorder released its row lock after the first `503` so the worker could drain it. |
| `many` | 1 row, 3600 s | Default | Four groups hit the full inbox. The recorder released the seed only after every group got its first `503`. |
| `sustained` | 1 row, 3600 s | Default | The row lock held the admitted seed through the notification deadline. |

For success, the sender logs had to show one `flushing` line before the successful delivery, plus a `Notify success` line naming that group. The check queried one raw firing row, one stored event and one incident membership per probe. Total incidents had to equal the number of probes plus the seed. For sustained pressure, the check waited for the sender's cancellation log and searched for raw rows and transport receipts by the refused request body digests.

## Evidence

Recorder lines show the HTTP response from the real API. API log excerpts distinguish refusals that share the same status. The times below are UTC on the run date. Output excerpts omit unrelated log fields.

### Rate limit

```text
05:46:51.740 Alertmanager flushing ProbeRate
05:46:51.861 Correlia seed -> 202
05:46:51.878 Correlia ProbeRate -> 503, Retry-After=1
05:46:51.881 Alertmanager Notify attempt failed, will retry later; attempts=1; unexpected status code 503
05:46:52.400 Correlia ProbeRate -> 503, Retry-After=1
05:46:53.032 Correlia ProbeRate -> 202
05:46:53.032 Alertmanager Notify success; attempts=3
05:46:53.605 Correlia output delivered ProbeRate; group flushes=1
05:46:53.632 Correlia raw=1, events=1, memberships=1, total incidents=2 including the seed
```

```text
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=503 reason=rate_limit
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=503 reason=rate_limit
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=202
```

### Inbox count

```text
05:48:48.253 Alertmanager flushing ProbeCount
05:48:48.308 Correlia ProbeCount -> 503, Retry-After=1
05:48:48.310 Alertmanager Notify attempt failed, will retry later; attempts=1; unexpected status code 503
05:48:48.987 Correlia ProbeCount -> 202
05:48:48.987 Alertmanager Notify success; attempts=2
05:48:49.593 Correlia output delivered ProbeCount; group flushes=1
05:48:49.624 Correlia raw=1, events=1, memberships=1, total incidents=2 including the seed
```

```text
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=503 reason=inbox reason_count=1
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=202
```

### Inbox age

```text
05:50:19.848 Alertmanager flushing ProbeAge
05:50:19.952 Correlia ProbeAge -> 503, Retry-After=1
05:50:19.963 Alertmanager Notify attempt failed, will retry later; attempts=1; unexpected status code 503
05:50:20.443 Correlia ProbeAge -> 503, Retry-After=1
05:50:21.293 Correlia ProbeAge -> 202
05:50:21.293 Alertmanager Notify success; attempts=3
05:50:21.644 Correlia output delivered ProbeAge; group flushes=1
05:50:21.659 Correlia raw=1, events=1, memberships=1, total incidents=2 including the seed
```

```text
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=503 reason=inbox reason_count=1
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=503 reason=inbox reason_count=2
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=202
```

### Four groups sharing a one-row inbox

Alertmanager logged four first flushes at `05:51:46.199`. All four requests got
`503` with `Retry-After=1` before the seed lock was released. Its next log for
each group was `Notify attempt failed, will retry later` with
`unexpected status code 503`. No second flush preceded any of these results.

| Group | Recorder: `503` times | Recorder: `202` time | Alertmanager `Notify success` attempts | Correlia raw / events / memberships |
|---|---|---|---:|---|
| `ProbeMany1` | 05:51:46.337 | 05:51:46.972 | 2 | 1 / 1 / 1 |
| `ProbeMany2` | 05:51:46.310, 05:51:46.709, 05:51:47.276 | 05:51:47.920 | 4 | 1 / 1 / 1 |
| `ProbeMany3` | 05:51:46.353, 05:51:47.130 | 05:51:47.548 | 3 | 1 / 1 / 1 |
| `ProbeMany4` | 05:51:46.319, 05:51:46.995, 05:51:47.958 | 05:51:49.341 | 4 | 1 / 1 / 1 |

```text
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=503 reason=inbox reason_count=8
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=202
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=202
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=503 reason=inbox reason_count=9
[correlia] ingress source=11111111-1111-4111-8111-111111111111 outcome=202
```

The API logged nine inbox refusals and accepted one delivery per group. It
kept refusing some retries after the first group was admitted. All four
groups eventually got through. The database had five incidents, one for the
seed and one per group. This proves contention and recovery for four groups,
not a bound on recovery time under a larger load.

### Inbox pressure through the notification deadline

```text
05:52:47.729 Alertmanager flushing ProbeSustained
05:52:47.755 Correlia ProbeSustained -> 503, Retry-After=1
05:52:47.755 Alertmanager Notify attempt failed, will retry later; attempts=1; unexpected status code 503
05:52:48.031 Correlia ProbeSustained -> 503, Retry-After=1
05:52:49.027 Correlia ProbeSustained -> 503, Retry-After=1
05:52:50.142 Correlia ProbeSustained -> 503, Retry-After=1
05:52:51.222 Correlia ProbeSustained -> 503, Retry-After=1
05:52:54.353 Correlia ProbeSustained -> 503, Retry-After=1
05:52:56.507 Correlia ProbeSustained -> 503, Retry-After=1
05:52:57.730 Alertmanager notify retry canceled after 7 attempts: unexpected status code 503
05:52:57.741 Correlia query: zero raw rows and zero transport receipts for the refused request digests
```

The API logs identified every refusal in the first flush as inbox pressure.
They counted each one, from `reason_count=1` through `reason_count=7`.
The next flush began at `05:52:57.730` and got another `503` before teardown.
The test did not release the seed while Alertmanager could still send.

## Retry behavior and cleanup

Alertmanager sent its first retry in the sustained case about 0.28 seconds
after a response with `Retry-After: 1`. Its [webhook notifier's return value](https://github.com/prometheus/alertmanager/blob/v0.35.1/notify/webhook/webhook.go#L139-L155)
does not pass the header to the [retry stage](https://github.com/prometheus/alertmanager/blob/v0.35.1/notify/retry_stage.go#L117-L169).
The [backoff starts at 500 ms with 50% jitter](https://github.com/cenkalti/backoff/blob/v5.0.3/exponential.go#L56-L70),
multiplies the nominal interval by 1.5 and caps the nominal interval at 60 seconds.
The retry stage stops when the notification context ends. Concurrent groups
have independent timers and can prolong contention. Neither Correlia's ingress
slots nor the capacity checks guarantee that a retry succeeds before its deadline.

The probe stopped its Docker container and server children and dropped the private
test database after each run. No custom Docker network or persistent volume was created.
