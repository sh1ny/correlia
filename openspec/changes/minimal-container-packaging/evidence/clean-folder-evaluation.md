# Clean-folder evaluation

On 2026-12-17, [run 50044958531](https://github.com/sh1ny/correlia/actions/runs/50044958531) built the bundle from `d496e00aad` and loaded the same saved image on two disposable Linux runners. They reported these Docker Engine and Compose versions:

| Docker Engine | Docker Compose | Clean-folder exercise |
|---|---|---|
| 29.6.0 | 5.1.4 | Passed |
| 29.10.2 | 5.8.1 | Passed |

Each exercise ran `./setup` and `docker compose up --wait` from a new install folder containing only the shipped files. `./send-example` started a real Alertmanager in Docker and submitted the synthetic `CorreliaEvaluation` alert. Chrome opened the incident list at `http://127.0.0.1:18082/incidents`, received the snapshot, opened the wake-up WebSocket and rendered the incident. The test read the incident members and checked that JetStream retained the output.

The exercise stopped the sender and the Compose services, then verified that Correlia exited with code 0. It recreated the containers without deleting the data volumes. The same incident, member and JetStream message were present after restart, without sending the alert again.

On both runners, the separate Docker peer and a separate Linux network namespace reached their positive controls over IPv4 and IPv6. TCP connections to ports 4222, 5432, 18080, 18081 and 18082 on their respective host addresses were refused. The private service namespace had only `lo`, with listeners on 4222, 5432, 18080 and 18082. It had no route to external IPv4, IPv6 or DNS.

The build checks and these acceptance tests passed. The same run failed separate dead-letter upgrade tests; it is not evidence that the full build passed. No credential values or real alert payloads are recorded here.
