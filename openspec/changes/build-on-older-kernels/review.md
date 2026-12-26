# Review

## Metadata

- **Round:** 1 of 2
- **Prior round:** none
- **Reviewer:** Opus 5.6, commissioned by the coordinator
- **Reviewed:** plan `2e906058b4` against `065f0e7b`. Report: `correlia-older-kernels-plan-review-1.md`.

## Findings

### Critical (blocking)

The moved job runs `remote_https_only` on Python 3.10.12. Both WebSocket length conversions in `network_probe.py` raise `TypeError` without a byte order. D2 and task 1.3 now require `'big'` for both.

### Suggestions

The reviewer built both outputs on Debian 12, Linux 6.1.0-59. Both failed with errno 95 before D1 and passed with D1 alone. Cite the failures, capture the implementation proof once and omit unchanged CI cases. The revised plan also covers the runner's retirement, recurring release checks, header comparisons, overlap and guest tools.

## Verdict

VERDICT: REVISE

CHANGES_APPLIED: n/a

The coordinator runs round two on the corrections and what they affect. Send remaining blockers to the owner. Implementation still needs separate approval.
