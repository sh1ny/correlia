# Site evidence (tasks 3.1 to 3.3)

Measured on 2026-12-25 on Linux x86-64 with Docker Engine 29.6.0 and Compose 5.1.4, using the bundle that `mise run package:build` made and nginx 1.30.9 at the pinned digest. The cases are in `tool/evaluation/test/https_access_test.dart`. All secrets were made up for the run.

## Without the site

With `compose.https.yaml` and `nginx.conf.example` removed from the bundle, all nine site cases fail and so does the bundle inventory (46). With both files they pass.

## Sign-in limit per sender (52)

`nginx -T` in the running container shows `rate=10r/m` and `burst=5 nodelay`.

| Calls through the site | Result |
|---|---|
| 20 sign-in calls from one address, released together. Both endpoints, called by path, body and query, each with a different `X-Forwarded-For` | 14 got 429, 6 reached Correlia |
| The first of those calls from a second admitted address | 200 |
| The first address right after its burst: a protected read, a page, an alert | 401 (no session), 200, 202 |

The test requires at least six admitted calls and at least one 429. It sets no speed limit.

## Webhooks (54 and 55)

| Request | Result |
|---|---|
| Bearer header, path token, signed body with spaces, a newline and non-ASCII text | 202 each, all three alerts visible in the console feed |
| The signed request again with the same `Idempotency-Key` | 202, still three stored receipts |
| Valid person cookie alone, wrong bearer, wrong path token, body changed after signing | 401 each, nothing stored |
| Fixture upstream that answers 503 with `Retry-After: 7` | 503 and `Retry-After: 7` reach the sender |
| Correlia stopped | 502 or 504 |

The access log holds the client address, the method, the path without the token, both statuses and the duration for the 202, 401, 503 and upstream failure. The nginx and Correlia logs contain none of these: bearer, wrong bearer, signing key, session cookie, emailed code, email address, query value, alert body, signature.

## Not measured here

Port 443 on every host address, the second Docker pair and arm64 run in CI. On the machine above another program holds port 443 on one address, so the packaged nginx was published on `127.0.0.1:443` there. See [network.md](network.md).
