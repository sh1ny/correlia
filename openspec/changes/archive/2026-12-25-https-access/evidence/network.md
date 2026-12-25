# Network evidence (tasks 3.2, 4.2 and 4.3)

Measured on 2026-12-25 in [CI run 51814985853](https://github.com/sh1ny/correlia/actions/runs/51814985853) on commit `2eeabd09ff`. Every job passed. The bundle suite ran on two disposable Ubuntu 24.04 x86-64 runners, one with Engine 29.6.0 and Compose 5.1.4, the other with Engine 29.10.2 and Compose 5.8.1. Both gave the same results, 39 tests each.

## Ports seen from another machine (58)

The other machine is a network namespace joined to the runner by its own link, with routes to the runner and to every container. It has one listed address, 192.0.2.2, and one unlisted, 192.0.2.3. It tried ports 443, 18080 to 18082, 5432, 4222, 8222, 1025, 8025 and 19093 on the runner's IPv4 and IPv6 addresses, on Docker's gateway and on each container address. Control listeners on both runner addresses answered before and after, so silence was not a broken link.

| State | Tried | Refused | Silent | Open |
|---|---:|---:|---:|---|
| Your mail server, no HTTPS profile | 90 | 30 | 60 | none |
| Packaged nginx running | 97 | 27 | 70 | none besides host port 443, which is left out of this count |
| nginx removed, HTTPS profile cleared | 90 | 30 | 60 | none |

Docker's own list agrees. The packaged nginx publishes port 443 on `0.0.0.0` and `::`, and Correlia publishes only `127.0.0.1` ports 18080 and 18082.

## Calls from another machine (58)

| Caller | Result |
|---|---|
| 192.0.2.2, a page and a protected read with a session | 200 and 200, with the certificate checked |
| 192.0.2.3, the same calls | 403 and 403 |
| 192.0.2.2, a live stream and two alerts | 202 for each alert, and a live update after each |

With a site for webhooks alone, a page, `config.json`, the live stream and an RPC call get 404, and an alert with a valid bearer gets 202.

## Restarts (49, assumption A1)

On both Docker pairs, `docker compose up -d --wait` with a changed app address replaced Correlia and restarted nginx, and the next read through the site returned 200. Replacing Correlia alone left nginx on the old address with 502 or 504 until `docker compose restart nginx`. A plain stop and start also worked.

## Processor types

The native image passed on x86-64 and arm64 in the same run. The site cases ran on x86-64 only.

## Limits of this measurement

- The other machine was a namespace on the same runner, not separate hardware.
- It tried the listed ports, not all 65,535. Docker's list of published ports covers the rest of the stack.
- Chrome used the operator's own kind of nginx on the test machine (56). The other machine used a script.
